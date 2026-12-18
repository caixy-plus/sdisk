<div align="center">

<img src="assets/branding/sdisk-app-icon.png" width="110" alt="SDisk" />

<h1>SDisk</h1>

<p><strong>Cross-Platform Personal Multi-Source Storage &amp; File Transfer Client</strong></p>

<p>Unify local folders, Aliyun OSS buckets, LAN sharing, and BLE channels under a single Disk abstraction to browse and stream files across devices with zero self-hosted backend.</p>

<p>
  <img src="https://img.shields.io/badge/Platforms-Android%20%7C%20iOS%20%7C%20macOS%20%7C%20Windows-555555?style=flat-square" alt="Platforms" />
  <img src="https://img.shields.io/badge/Stack-Flutter_%2B_Dart-02569B?style=flat-square" alt="Flutter + Dart" />
  <img src="https://img.shields.io/badge/Sources-Local_%7C_OSS_%7C_LAN_%7C_BLE-7c3aed?style=flat-square" alt="Local | OSS | LAN | BLE" />
  <a href="LICENSE"><img src="https://img.shields.io/github/license/caixy-plus/sdisk?style=flat-square&label=License" alt="MIT License" /></a>
</p>

<p>
  <strong>English</strong> ·
  <a href="README.zh-CN.md">简体中文</a>
</p>

<p>
  <a href="#highlights">Highlights</a> ·
  <a href="#quick-start">Quick Start</a> ·
  <a href="#safety--privacy">Safety &amp; Privacy</a> ·
  <a href="#for-developers">For Developers</a>
</p>

</div>

---

## Highlights

- **Unified Multi-Source `Disk` Abstraction** — Access local folders, Aliyun OSS buckets, LAN shares, and BLE transfer channels through one consistent interface without running a centralized server.
- **Direct Aliyun OSS Integration** — Connects directly to OSS buckets via V1 request signing with prefix-simulated directory browsing.
- **Zero-Server LAN & BLE Transfers** — Shares folders over local Wi-Fi using discovery + pairing-code authenticated HTTP endpoints, plus chunked ACK-verified BLE transfers (dual-device BLE validation in progress).
- **Streaming Transfer Pipeline** — Streams copies and moves without buffering entire files in memory; defaults to copy and requires confirmation for moves.
- **Responsive Multi-Form-Factor UI** — Adapts seamlessly between mobile drawer navigation, tablet navigation rails, and desktop dual-pane drag-and-drop transfers.

---

## Quick Start

### Run from Source (`Flutter 3.41+`, `Dart ^3.11.5`)

```bash
# 1. Clone the repository and install dependencies
git clone https://github.com/caixy-plus/sdisk.git
cd sdisk
flutter pub get

# 2. Run on a target platform (Android / iOS / macOS / Windows)
flutter run -d macos    # or android | ios | windows

# 3. Verify static analysis and unit tests
flutter analyze
flutter test
```

| Platform | Status | Notes |
| :--- | :--- | :--- |
| **Android** | Supported | Full local, OSS, LAN, and BLE support |
| **iOS** | Supported | Full local, OSS, LAN, and BLE support |
| **macOS** | Supported | App Sandbox disabled during development |
| **Windows** | Supported | Desktop x64 build via CI (`wix`) |
| **Web** | Not available | Project scaffold present; data layer relies on `dart:io` |

---

## Safety & Privacy

- **Least-Privilege Cloud Credentials** — Always provision a **RAM sub-account with minimal Bucket permissions** when adding Aliyun OSS; never commit AccessKeys to source files or documentation.
- **OS-Backed Credential Storage** — OSS AccessKeys and LAN pairing codes are stored strictly inside `CredentialStore` (`flutter_secure_storage` backed by Keychain / Keystore), never in `Disk.config` or logs.
- **Non-Destructive Unlinking & Safe Delete** — Removing a configured disk only deletes local settings and credentials; remote deletions require explicit confirmation warning that the action is permanent.

---

## For Developers

Read [docs/DESIGN.md](docs/DESIGN.md), [docs/PROGRESS.md](docs/PROGRESS.md), [AGENTS.md](AGENTS.md), and the [compact UI mockup](docs/mockups/sdisk-compact.html) for architecture and milestone details.

<details>
<summary><b>Architecture &amp; Project Structure</b></summary>

```text
lib/
├── core/            # Shared utilities, secure CredentialStore & platform helpers
├── domain/          # Unified Disk entity, transfer models & repository contracts
├── data/            # Local, Aliyun OSS (V1 signer), LAN (shelf HTTP), and BLE adapters
└── presentation/    # BLoC state management & adaptive mobile/tablet/desktop views
```

</details>

<details>
<summary><b>GitHub Actions Release Builds &amp; Android Signing</b></summary>

Pushing a `v*` tag triggers [`.github/workflows/release.yml`](.github/workflows/release.yml) to build and publish `sdisk-android.apk`, `sdisk-macos.dmg`, and `sdisk-windows.msi` (manual `workflow_dispatch` uploads artifacts only).

```bash
git tag v1.0.0
git push origin v1.0.0
```

Optional Android release signing secrets under **Settings → Secrets and variables → Actions**:

| Secret | Description |
| :--- | :--- |
| `KEYSTORE_FILE` | Base64-encoded keystore (`base64 < release.jks \| tr -d '\n'`) |
| `KEYSTORE_PASSWORD` | Keystore store password |
| `KEY_PASSWORD` | Key password (defaults to store password if empty) |
| `KEY_ALIAS` | Signing key alias |

If signing secrets are absent or fail to unlock, CI falls back cleanly to debug signing so artifacts still build.

</details>

---

## Community & License

- Feedback, bug reports, and ideas: [GitHub Issues](https://github.com/caixy-plus/sdisk/issues) · [Releases](https://github.com/caixy-plus/sdisk/releases)
- Pull requests are welcome! Please run `flutter analyze` and `flutter test` before submitting.

Licensed under the [MIT License](LICENSE).
