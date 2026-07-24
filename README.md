# 闪传 SDisk

个人多源存储客户端。把本地文件夹、阿里云 OSS、局域网共享和蓝牙通道统一成同一个 **Disk** 抽象，在设备之间浏览与传输文件，不依赖自建后端。

## 功能

- **本地盘**：浏览本机目录，流式读写
- **阿里云 OSS**：V1 签名直连 Bucket，前缀模拟目录
- **局域网共享**：同网发现 + 连接码鉴权的 HTTP 文件 API
- **蓝牙（BLE）**：分片 + ACK 通道（双机真机验证仍在进行中）
- **传输引擎**：复制默认、移动需确认；流式管道，不全量缓冲
- **响应式 UI**：手机抽屉 / 平板窄栏 / 桌面双栏拖拽互传

## 平台

| 平台 | 状态 |
|---|---|
| Android | 可用 |
| iOS | 可用 |
| macOS | 可用（开发期关闭 App Sandbox） |
| Web | 工程存在，但数据层依赖 `dart:io`，暂不可用 |

## 快速开始

```bash
flutter pub get
flutter run -d macos          # 或 android / ios
flutter analyze
flutter test
```

添加云盘时请使用 **RAM 子账号最小权限** AccessKey，勿把主账号密钥写进配置或提交到仓库。凭证只保存在系统安全存储（Keychain / Keystore）。

## 文档

| 文档 | 说明 |
|---|---|
| [docs/DESIGN.md](docs/DESIGN.md) | 产品与架构规格 |
| [docs/PROGRESS.md](docs/PROGRESS.md) | 实现进度与验证记录 |
| [AGENTS.md](AGENTS.md) | 贡献者 / Agent 工作约定 |
| [docs/mockups/sdisk-compact.html](docs/mockups/sdisk-compact.html) | 紧凑布局交互参考 |

## 安全提示

- OSS AccessKey、局域网连接码只存 `CredentialStore`，不要写进 `Disk.config`、日志或文档
- 移除云盘只删除本地配置与凭证，不会删除远端数据
- 删除远程文件会二次确认，并标明为永久删除

## 发布构建（GitHub Actions）

推送 `v*` 标签会构建并发布三端安装包；也可在 Actions 里手动 `workflow_dispatch`（只上传 Artifact，不发 Release）：

| 产物 | 说明 |
|---|---|
| `sdisk-android.apk` | Android Release APK |
| `sdisk-macos.dmg` | macOS DMG |
| `sdisk-windows.msi` | Windows x64 MSI |

```bash
git tag v1.0.0
git push origin v1.0.0
```

可选 Android 正式签名（仓库 Settings → Secrets and variables → Actions）：

| Secret | 说明 |
|---|---|
| `KEYSTORE_FILE` | keystore 的 **纯 base64**（`base64 < release.jks \| tr -d '\n' \| pbcopy`） |
| `KEYSTORE_PASSWORD` | store 密码 |
| `KEY_PASSWORD` | key 密码 |
| `KEY_ALIAS` | key alias |

未配置或 keystore 无法解锁时，CI 会回退为 debug 签名并继续产出 APK（流水线不中断）。正式上架前请确认 Secrets 正确。

## 许可证

[MIT](LICENSE)
