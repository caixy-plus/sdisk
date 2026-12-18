<div align="center">

<img src="assets/branding/sdisk-app-icon.png" width="110" alt="闪传 SDisk" />

<h1>闪传 SDisk</h1>

<p><strong>跨平台个人多源存储与高速文件传输客户端</strong></p>

<p>将本地文件夹、阿里云 OSS、局域网共享与蓝牙通道统一抽象为同一个 Disk 模型，无需自建后端即可在多设备间流式浏览与互传文件。</p>

<p>
  <img src="https://img.shields.io/badge/Platforms-Android%20%7C%20iOS%20%7C%20macOS%20%7C%20Windows-555555?style=flat-square" alt="Platforms" />
  <img src="https://img.shields.io/badge/Stack-Flutter_%2B_Dart-02569B?style=flat-square" alt="Flutter + Dart" />
  <img src="https://img.shields.io/badge/Sources-Local_%7C_OSS_%7C_LAN_%7C_BLE-7c3aed?style=flat-square" alt="Local | OSS | LAN | BLE" />
  <a href="LICENSE"><img src="https://img.shields.io/github/license/caixy-plus/sdisk?style=flat-square&label=License" alt="MIT License" /></a>
</p>

<p>
  <a href="README.md">English</a> ·
  <strong>简体中文</strong>
</p>

<p>
  <a href="#核心亮点">核心亮点</a> ·
  <a href="#快速上手">快速上手</a> ·
  <a href="#安全与隐私">安全与隐私</a> ·
  <a href="#开发者参考">开发者参考</a>
</p>

</div>

---

## 核心亮点

- **统一多源 `Disk` 抽象** — 将本地磁盘、阿里云 OSS、局域网共享与蓝牙传输统一在同一文件模型之下，完全不依赖中心化服务端。
- **阿里云 OSS 签名直连** — 采用 V1 请求签名直连 Bucket，通过前缀模拟实现多级目录浏览与传输。
- **零后端局域网与蓝牙传输** — 局域网支持同网段发现与连接码鉴权 HTTP 文件服务；蓝牙（BLE）支持分片 + ACK 通道（双机真机验证持续完善中）。
- **流式传输管道** — 传输引擎采用流式读写而非全量内存缓冲，默认执行复制、移动操作需二次确认。
- **全形态响应式界面** — 自动适配手机抽屉菜单、平板窄栏导航以及桌面端双栏拖拽互传交互。

---

## 快速上手

### 从源码运行与测试（`Flutter 3.41+`、`Dart ^3.11.5`）

```bash
# 1. 克隆仓库并安装依赖
git clone https://github.com/caixy-plus/sdisk.git
cd sdisk
flutter pub get

# 2. 运行到目标平台（Android / iOS / macOS / Windows）
flutter run -d macos    # 或 android | ios | windows

# 3. 执行静态分析与单元测试
flutter analyze
flutter test
```

| 平台 | 支持状态 | 说明 |
| :--- | :--- | :--- |
| **Android** | 可用 | 完整支持本地、OSS、局域网与蓝牙 |
| **iOS** | 可用 | 完整支持本地、OSS、局域网与蓝牙 |
| **macOS** | 可用 | 开发期关闭 App Sandbox |
| **Windows** | 可用 | CI 支持构建 x64 MSI 安装包 |
| **Web** | 暂不可用 | 工程骨架存在，数据层依赖 `dart:io` |

---

## 安全与隐私

- **最小权限 RAM 子账号** — 添加阿里云 OSS 云盘时请务必使用最小权限 **RAM 子账号** AccessKey，切勿将主账号密钥写入配置或仓库。
- **系统安全存储托管** — OSS AccessKey 与局域网连接码仅保存在系统安全存储（`CredentialStore` / Keychain / Keystore），绝不写入 `Disk.config` 或日志。
- **安全解绑与永久删除提示** — 移除云盘仅删除本地配置与凭证，不会影响远端文件；远程删除操作强制弹出永久删除二次确认。

---

## 开发者参考

详细设计规格与开发约定请查阅 [docs/DESIGN.md](docs/DESIGN.md)、[docs/PROGRESS.md](docs/PROGRESS.md)、[AGENTS.md](AGENTS.md) 与[紧凑布局交互参考](docs/mockups/sdisk-compact.html)。

<details>
<summary><b>模块与目录结构</b></summary>

```text
lib/
├── core/            # 通用工具、CredentialStore 安全凭证存储与平台辅助模块
├── domain/          # Disk 抽象实体、传输任务模型与仓储接口
├── data/            # 本地存储、阿里云 OSS (V1 签名)、局域网 (shelf HTTP) 与 BLE 适配器
└── presentation/    # BLoC 状态管理与移动端 / 平板 / 桌面响应式界面
```

</details>

<details>
<summary><b>GitHub Actions 发布构建与 Android 签名</b></summary>

推送 `v*` 标签后，[`.github/workflows/release.yml`](.github/workflows/release.yml) 会自动构建并发布 `sdisk-android.apk`、`sdisk-macos.dmg` 与 `sdisk-windows.msi`（手动 `workflow_dispatch` 仅上传 Artifact）：

```bash
git tag v1.0.0
git push origin v1.0.0
```

如需开启 Android 正式包签名，请在仓库 **Settings → Secrets and variables → Actions** 配置以下 Secret：

| Secret | 说明 |
| :--- | :--- |
| `KEYSTORE_FILE` | keystore 的纯 Base64 字符串（`base64 < release.jks \| tr -d '\n'`） |
| `KEYSTORE_PASSWORD` | Keystore 存储密码 |
| `KEY_PASSWORD` | Key 密码（留空则默认同 store 密码） |
| `KEY_ALIAS` | Key Alias |

未配置或 keystore 无法解锁时，CI 会自动回退为 debug 签名并继续产出安装包，不会中断构建流程。

</details>

---

## 社区与开源协议

- 问题反馈与功能建议：[GitHub Issues](https://github.com/caixy-plus/sdisk/issues) · [Releases](https://github.com/caixy-plus/sdisk/releases)
- 欢迎提交 Issue 与 Pull Request；提交前请确认 `flutter analyze` 与 `flutter test` 通过。

基于 [MIT License](LICENSE) 开源。
