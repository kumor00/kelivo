#!/usr/bin/env python3
"""上传 APK 与版本清单到 Cloudflare R2。"""

from __future__ import annotations

import argparse
import json
import os
import re
import sys
from datetime import datetime, timezone
from pathlib import Path

import boto3
from botocore.config import Config

REPO_ROOT = Path(__file__).resolve().parents[1]
BUCKET = "updates-telebotkit"
DEFAULT_CREDENTIALS_FILE = Path.home() / ".config" / "kelivo" / "r2-credentials.json"


def fail(message: str) -> None:
    print(f"错误：{message}", file=sys.stderr)
    raise SystemExit(1)


def load_credentials() -> tuple[str, str, str]:
    access_key = os.environ.get("R2_ACCESS_KEY_ID", "")
    secret_key = os.environ.get("R2_SECRET_ACCESS_KEY", "")
    endpoint = os.environ.get("R2_ENDPOINT", "")
    if not (access_key and secret_key and endpoint):
        path = Path(
            os.environ.get("KELIVO_R2_CREDENTIALS_FILE")
            or DEFAULT_CREDENTIALS_FILE
        )
        if not path.is_file():
            fail(f"缺少 R2 凭据，请设置 R2_ACCESS_KEY_ID/R2_SECRET_ACCESS_KEY/R2_ENDPOINT 或创建 {path}")
        data = json.loads(path.read_text(encoding="utf-8"))
        access_key = access_key or data.get("access_key_id", "")
        secret_key = secret_key or data.get("secret_access_key", "")
        endpoint = endpoint or data.get("endpoint", "")
    if not (access_key and secret_key and endpoint):
        fail("R2 凭据不完整")
    return access_key, secret_key, endpoint


def read_version() -> tuple[str, int]:
    pubspec = (REPO_ROOT / "pubspec.yaml").read_text(encoding="utf-8")
    match = re.search(
        r"^version:\s*(\d+(?:\.\d+){1,2})\+(\d+)\s*$", pubspec, re.MULTILINE
    )
    if not match:
        fail("无法从 pubspec.yaml 读取 version: X.Y.Z+build")
    return match.group(1), int(match.group(2))


def read_notes() -> list[dict[str, object]]:
    changelog = (REPO_ROOT / "CHANGELOG.md").read_text(encoding="utf-8")
    sections: list[dict[str, object]] = []
    started = False
    current: dict[str, object] | None = None
    for line in changelog.splitlines():
        if re.match(r"^## \[", line):
            if started:
                break
            started = True
            continue
        if not started:
            continue
        if re.match(r"^---\s*$", line):
            break
        heading = re.match(r"^###\s+(.+?)\s*$", line)
        if heading:
            title = heading.group(1)
            if title == "规划中":
                current = None
                continue
            current = {"title": title, "items": []}
            sections.append(current)
            continue
        item = re.match(r"^-\s+(.+?)\s*$", line)
        if current is not None and item and item.group(1):
            items = current["items"]
            assert isinstance(items, list)
            items.append(item.group(1))
    result = [section for section in sections if section["items"]]
    return result or [{"title": None, "items": ["更新内容见 CHANGELOG.md"]}]


def make_client():
    access_key, secret_key, endpoint = load_credentials()
    return boto3.client(
        "s3",
        endpoint_url=endpoint,
        aws_access_key_id=access_key,
        aws_secret_access_key=secret_key,
        region_name="auto",
        config=Config(
            signature_version="s3v4",
            s3={"addressing_style": "path"},
            request_checksum_calculation="when_required",
            response_checksum_validation="when_required",
        ),
    )


def put_file(client, key: str, path: Path, content_type: str, cache_control: str) -> None:
    with path.open("rb") as handle:
        client.put_object(
            Bucket=BUCKET,
            Key=key,
            Body=handle,
            ContentType=content_type,
            CacheControl=cache_control,
        )


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--apk", required=True)
    args = parser.parse_args()
    apk = Path(args.apk).resolve()
    if not apk.is_file():
        fail(f"找不到 APK：{apk}")
    version, build = read_version()
    filename = f"Kelivo_android_{version}+{build}_arm64-v8a.apk"
    apk_key = f"kelivo/dl/v{version}/{filename}"
    manual_apk_key = f"kelivo/dl/{filename}"
    manifest = {
        "version": version,
        "build": build,
        "date": datetime.now(timezone.utc).isoformat().replace("+00:00", "Z"),
        "notes": {"zh": read_notes(), "en": read_notes()},
    }
    client = make_client()
    print(f"上传更新 APK：{apk} -> {BUCKET}/{apk_key}")
    put_file(
        client,
        apk_key,
        apk,
        "application/vnd.android.package-archive",
        "public, max-age=31536000, immutable",
    )
    print(f"上传手动下载 APK：{BUCKET}/{manual_apk_key}")
    put_file(
        client,
        manual_apk_key,
        apk,
        "application/vnd.android.package-archive",
        "public, max-age=31536000, immutable",
    )
    print("上传版本清单：kelivo/release.json")
    client.put_object(
        Bucket=BUCKET,
        Key="kelivo/release.json",
        Body=json.dumps(manifest, ensure_ascii=False, indent=2).encode("utf-8") + b"\n",
        ContentType="application/json",
        CacheControl="no-cache",
    )
    print("发布完成：")
    print("  应用更新清单：https://updates.telebotkit.cc/kelivo/release.json")
    print(f"  应用更新安装包：https://updates.telebotkit.cc/kelivo/dl/v{version}/{filename}")
    print(f"  手动下载安装包：https://updates.open.telebotkit.cc/kelivo/dl/{filename}")


if __name__ == "__main__":
    main()
