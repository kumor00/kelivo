# kelivo-cloud

Kelivo 自建更新与云端配置使用的 Cloudflare Worker。

## 职责

- 只负责 `updates.telebotkit.cc/kelivo/api/*` 路由下的云端配置接口：
  - `GET /kelivo/api/v1/config`：下载最新配置备份。
  - `PUT /kelivo/api/v1/config`：上传覆盖配置备份。
- 配置对象保存在私有 R2 桶 `kelivo-config` 的 `config/latest`，不会通过公开域名暴露。
- 更新清单和 APK 不经过本 Worker，直接放在 `updates-telebotkit` 桶的 `kelivo/` 前缀下：应用内更新使用 `updates.telebotkit.cc`，手动下载使用 `updates.open.telebotkit.cc`（复用已有 `*.open.telebotkit.cc` 放行规则，只提供扁平 APK 直链，不需要 `release.json`）。

## 鉴权

- `*.telebotkit.cc` 边缘要求请求携带固定的 `Authorization` 头（App 端已内置）。
- 配置接口由 Cloudflare Access 应用「Kelivo 云端配置（updates.telebotkit.cc /kelivo/api）」保护，采用服务令牌策略（`non_identity`）；App 构建时通过 `KELIVO_CF_ACCESS_CLIENT_ID` 和 `KELIVO_CF_ACCESS_CLIENT_SECRET` 注入 `CF-Access-Client-Id` / `CF-Access-Client-Secret`。
- Worker 内再校验 32 位应用访问令牌：请求头 `X-Kelivo-Token` 对应 Secret `KELIVO_APP_TOKEN`。`POST /kelivo/api/v1/auth` 用于 App 首次启动验证，配置接口同样校验该令牌。
- 生成新令牌：`openssl rand -hex 16`，写入 `npx wrangler secret put KELIVO_APP_TOKEN`，并保存到本地供 App 首次启动输入。

## 部署

```bash
npm install
npm run 部署到远程服务器
```

## 测试

```bash
npm run 测试
```

## 发布 App 更新

GitHub Actions 构建完 APK 后会自动执行 `tool/publish_update.py` 上传。本地手动发布需要安装 `boto3` 并配置 R2 凭据（环境变量 `R2_ACCESS_KEY_ID`、`R2_SECRET_ACCESS_KEY`、`R2_ENDPOINT`，或 `~/.config/kelivo/r2-credentials.json`）：

```bash
python tool/publish_update.py --apk <Kelivo_android_<版本>_arm64-v8a.apk>
```

脚本会读取 `pubspec.yaml` 的版本号和 `CHANGELOG.md` 当前版本块，生成 `release.json`（应用内更新使用），并上传版本化 APK（`kelivo/dl/v<版本>/<文件名>`，应用内更新使用）和扁平 APK（`kelivo/dl/<文件名>`，手动下载地址 `https://updates.open.telebotkit.cc/kelivo/dl/<文件名>`）。

## 云端配置接口返回码

- `401 unauthorized`：服务令牌错误。
- `404 not_found`：云端还没有上传配置。
- `411 content_length_required`：上传缺少 `Content-Length`。
- `413 config_too_large`：配置超过 90 MB 上限。
- `400 config_size_mismatch`：实际写入大小与 `Content-Length` 不一致。
