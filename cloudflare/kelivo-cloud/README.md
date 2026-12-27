# kelivo-cloud

Kelivo 自建更新与云端配置使用的 Cloudflare Worker。

## 职责

- 只负责 `updates.telebotkit.cc/kelivo/api/*` 路由下的云端配置接口：
  - `GET /kelivo/api/v1/config`：下载最新配置备份。
  - `PUT /kelivo/api/v1/config`：上传覆盖配置备份。
- 配置对象保存在私有 R2 桶 `kelivo-config` 的 `config/latest`，不会通过公开域名暴露。
- 更新清单和 APK 不经过本 Worker，直接放在 `updates-telebotkit` 桶的 `kelivo/` 前缀下由 R2 公开域名提供。

## 鉴权

- `*.telebotkit.cc` 边缘要求请求携带固定的 `Authorization` 头（App 端已内置）。
- 配置接口由 Cloudflare Access 应用「Kelivo 云端配置（updates.telebotkit.cc /kelivo/api）」保护，采用服务令牌策略（`non_identity`）；Worker 内部不再做应用层鉴权。
- 调用方需带 Cloudflare Access 服务令牌请求头 `CF-Access-Client-Id` 和 `CF-Access-Client-Secret`；App 在「备份与恢复 → 云端配置 → Cloudflare Access 服务令牌」中填写。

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

在仓库根目录执行：

```bash
node tool/publish_update.mjs --apk <Kelivo_android_<版本>_arm64-v8a.apk>
```

脚本会读取 `pubspec.yaml` 的版本号和 `CHANGELOG.md` 当前版本块，生成 `release.json` 并连同 APK 上传到 `updates-telebotkit/kelivo/`。

## 云端配置接口返回码

- `401 unauthorized`：服务令牌错误。
- `404 not_found`：云端还没有上传配置。
- `411 content_length_required`：上传缺少 `Content-Length`。
- `413 config_too_large`：配置超过 90 MB 上限。
- `400 config_size_mismatch`：实际写入大小与 `Content-Length` 不一致。
