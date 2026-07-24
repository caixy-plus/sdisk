# AGENTS.md

This is the authoritative working agreement for every coding agent in this repository. Read it before making changes. `CLAUDE.md` only redirects here.

## Product

闪传 **SDisk** is a Flutter personal multi-source storage client. Alibaba Cloud OSS, local storage, LAN shares, and the Bluetooth channel are presented as one **Disk** abstraction so files can be browsed and transferred between sources without a required self-hosted backend.

The load-bearing product and architecture specification is [docs/DESIGN.md](docs/DESIGN.md). Read it before non-trivial changes; code comments cite its sections. Current implementation status, verification records, and follow-up work are maintained in [docs/PROGRESS.md](docs/PROGRESS.md).

## Current status

Implemented and verified:

- Local and Alibaba Cloud OSS repositories, persistence, secure credentials, transfer engine, responsive shell, split-pane drag transfer, and standard file operations.
- LAN server, authenticated file API, discovery logic, and LAN repository. The server/API path was verified on a Galaxy S23 from a Mac client.
- OSS signing, write, list, read, Range read, and delete were verified against a real bucket.
- File/folder creation, file rename, permanent delete confirmation, hidden-file toggle, and disk add/remove UI.
- Android requests the highest supported refresh rate; Galaxy S23 was verified at 120 Hz. iOS enables ProMotion through `CADisableMinimumFrameDurationOnPhone`.
- Android, iOS, macOS, and web projects exist. Web is not viable yet because the data layer uses `dart:io`.
- Bluetooth BLE channel (chunking/ACK, MTU-negotiated payload, access-code auth, Android 12+ runtime permissions) at protocol and code level; two-device real-hardware verification is still pending.
- Conflict-resolution UI (keep both / skip / confirmed overwrite), settings sheet, and two-phone LAN transfer verified over a phone-hotspot topology with the ADB E2E scripts.

Not complete:

- BLE two-device real-hardware verification; BLE resume-from-offset (`lastAckedChunk`).
- Android full-storage access through SAF or another `content://` adapter.
- True pause/resume persistence, recycle bin, preview, and broader automated test coverage.

## Commands and completion gates

```bash
flutter run -d macos
flutter analyze
flutter build macos --debug
flutter build apk --debug
dart format lib/
```

Release packaging (Android APK + macOS DMG + Windows MSI) is defined in `.github/workflows/release.yml`. Push a `v*` tag to build and publish a GitHub Release; use `workflow_dispatch` for artifact-only runs. Optional Android signing secrets: `KEYSTORE_FILE` (base64), `KEYSTORE_PASSWORD`, `KEY_PASSWORD`, `KEY_ALIAS`.

- Keep `flutter analyze` at `No issues found!` before declaring code work complete.
- For Android UI changes, rebuild and install the APK, then verify the actual flow on a device when available.
- For macOS changes, `flutter build macos --debug` is the full compile/link check.
- Use `flutter test`; run one test with `flutter test test/foo_test.dart --plain-name "name"`. The suite covers the transfer engine, OSS cache/config, LAN protocol/security, and BLE protocol/pipeline; keep it green and extend it with new behavior.
- `flutter create --platforms=...` may regenerate `test/widget_test.dart` referencing `MyApp`; remove or update it immediately.
- The local Xcode installation may lack the requested iOS platform SDK. Distinguish an unavailable SDK destination from a source/build failure.

## Android ADB run/debug automation

Use this workflow when verifying LAN discovery, multi-device transfer, or other Android-only networking behavior. Do not hardcode device serials, Wi‑Fi IPs, or access tokens in Markdown, scripts committed to the repo, or chat transcripts—resolve them at runtime.

### Prerequisites

- `adb` on `PATH` (typical macOS location: `~/Library/Android/sdk/platform-tools/adb`).
- At least one Android device with USB debugging enabled; a second device is optional but required for two-phone LAN E2E.
- Dev machine and phones on the **same L2 subnet**. A phone-hosted hotspot counts as a LAN: the hotspot phone is the gateway/AP, clients (second phone + Mac) join its Wi‑Fi and receive addresses in the same `/24` (or equivalent) range.

### 1. Identify devices and network

```bash
adb devices -l
```

Record each `<device-id>` (USB serial or `host:port` for wireless adb). Wireless adb often looks like `<phone-ip>:5555`; reconnect after IP changes:

```bash
adb connect <phone-ip>:5555
```

Confirm every participant is reachable and on one subnet before LAN tests:

```bash
# On each phone (substitute <device-id>)
adb -s <device-id> shell ip -4 addr
adb -s <device-id> shell ip route

# From the dev machine (substitute peer IPs discovered above)
ping -c 1 <hotspot-host-ip>
ping -c 1 <client-phone-ip>
```

Hotspot topology notes:

- The AP phone may show its address on an interface such as `wlan0` / `wlan1` / `wlan2`, not only on cellular `rmnet_*`.
- SDisk prefers `192.168.*` or `10.*` when displaying the share URL; re-check after toggling hotspot or airplane mode.
- `MainActivity` holds a Wi‑Fi `MulticastLock` while the app is in the foreground (`onStart`/`onStop`). Keep the discovering device’s app foreground during UDP scans.

### 2. Build, install, launch

```bash
flutter build apk --debug
adb -s <device-id> install -r build/app/outputs/flutter-apk/app-debug.apk
adb -s <device-id> shell am start -n com.sdisk.sdisk/.MainActivity
adb -s <device-id> shell am force-stop com.sdisk.sdisk   # clean restart
```

Install on **both** phones when testing discovery or cross-device transfer.

### 3. Inject test payloads (debug builds only)

Default local-disk roots live under the app sandbox. Use `run-as` for seed files without SAF:

```bash
PKG=com.sdisk.sdisk
adb -s <device-id> shell run-as $PKG sh -c \
  'mkdir -p files/share_test && echo "sdisk-lan-test" > files/share_test/payload.txt && ls -la files/share_test/'
```

Do not put real OSS secrets or LAN tokens in shell history; read tokens from the sharing phone’s UI when needed.

### 4. Protocol-level automation (dev machine)

Run these **after** the host phone taps **添加盘 → 共享本机… → 开始共享** and shows IP + 6-digit token. They validate the server/discovery stack without driving Flutter UI.

**UDP discovery** (same broadcast domain as the phones):

```bash
# <subnet-broadcast> = brd from `ip -4 addr` on any participant, e.g. x.y.z.255
dart run scripts/lan_probe.dart <subnet-broadcast>
```

Expect `SDISK_HELLO_V1:` replies naming the peer and port `49110`. If empty: sharing not started, wrong subnet, AP isolation, or app backgrounded.

**HTTP API** (constants in `lib/data/lan/lan_protocol.dart`):

```bash
curl -s "http://<hotspot-host-ip>:49110/ping"
curl -s -H "x-sdisk-token: <token>" \
  "http://<hotspot-host-ip>:49110/list?path=/"
# Upload / download bytes (adjust path)
curl -s -H "x-sdisk-token: <token>" \
  -T /path/to/local.bin \
  "http://<hotspot-host-ip>:49110/file?path=/share_test/uploaded.bin"
curl -s -H "x-sdisk-token: <token>" \
  "http://<hotspot-host-ip>:49110/file?path=/share_test/payload.txt" -o /tmp/payload.txt
```

Passing Mac-side protocol checks is necessary but not sufficient for App E2E; the client path also exercises `LanDiscovery`, `LanDiskRepository`, `DiskRegistry.addLanDisk`, and `TransferManager`.

### 5. Two-phone App E2E checklist

| Step | Device | Action |
|---|---|---|
| 1 | `<host-device-id>` | 添加盘 → **共享本机…** → **开始共享**; note IP, port `49110`, token |
| 2 | `<client-device-id>` | 添加盘 → **局域网共享**; wait for scan; peer should list host IP and a **distinct device name** (not a generic placeholder shared by every phone) |
| 3 | `<client-device-id>` | Tap discovered peer, enter token, confirm disk appears in sidebar |
| 4 | `<client-device-id>` | Browse LAN disk, multi-select file → **发送到…** → local disk (copy) |
| 5 | Both | Open transfer sheet; confirm completion; re-list destination directory |
| 6 | Reverse | Swap host/client roles and repeat |

Known UX gap to watch: `share_host_sheet.dart` historically advertised a fixed display name in discovery; verify the shown name matches the actual device before closing a LAN task.

### 6. ADB UI automation limits (Flutter)

Flutter renders to a canvas; `adb shell uiautomator dump` often returns an almost empty tree unless semantics/accessibility exposure is added for test IDs. Prefer this split:

1. **Automate** install, launch, `run-as` seed files, network probes, `lan_probe.dart`, and `curl` from the dev machine.
2. **Manually** tap **开始共享** on the host (or add `integration_test` / `Semantics(label: …)` before expecting reliable `uiautomator` taps).
3. **Optional coordinate taps** only after `adb shell wm size` on that exact device/resolution—fragile across DPI and layout changes; not a merge gate.

Semi-automated UI sketch (host), if coordinates are calibrated once per device model:

```bash
adb -s <host-device-id> shell wm size
adb -s <host-device-id> shell input tap <x> <y>   # 添加盘
adb -s <host-device-id> shell input tap <x> <y>   # 共享本机…
adb -s <host-device-id> shell input tap <x> <y>   # 开始共享
```

Parse token/IP from a screenshot or accessibility dump if automating the client add-disk form.

### 7. Logging and failure triage

```bash
adb -s <device-id> logcat -s flutter
adb -s <device-id> logcat | grep -iE 'sdisk|Multicast|49110|49111'
```

| Symptom | Likely cause |
|---|---|
| `lan_probe` finds nothing | Share not started, different subnet, MulticastLock released (app backgrounded), firewall/AP isolation |
| HTTP 403 | Wrong or missing `x-sdisk-token` |
| Peer shows wrong name | Stale or hardcoded `LanServer` display name; fix before declaring LAN UX done |
| Transfer stalls | `writeRequiresFullSize` on OSS leg; LAN HTTP write timeout; check transfer sheet error text |
| Wireless adb offline | Hotspot IP drift; `adb connect` again |

### 8. What to record in `docs/PROGRESS.md`

After a real run, append device **models**, Android versions, topology (e.g. “phone hotspot + one client”), and pass/fail per step—still without fixed IPs, tokens, or serials unless the user explicitly maintains a private runbook outside the repo.

## Markdown documentation governance

The repository root has exactly two Markdown instruction files:

- `AGENTS.md`: the single authoritative source for project rules, architecture constraints, development workflow, terminology, security rules, and documentation policy.
- `CLAUDE.md`: a short compatibility redirect to `AGENTS.md`; it must not duplicate project instructions.

All other project-authored Markdown belongs under `docs/` and has one clear responsibility. Generated/vendor documentation under locations such as `ios/Pods/` or asset catalogs is exempt and must not be reorganized manually.

- `docs/DESIGN.md`: product and architecture specification. Keep long-form requirements, section-numbered decisions, platform constraints, and design rationale here.
- `docs/PROGRESS.md`: current implementation status, verification evidence, known gaps, handoff information, and ordered follow-up work. Do not create a separate `HANDOFF.md`; merge handoff information into this file.
- Other reference or archived Markdown must use a descriptive filename under `docs/`. Do not add generic root-level notes such as `项目.md`, temporary summaries, session reports, or duplicate READMEs.

Rules for editing documentation:

1. Update `AGENTS.md` whenever a lasting engineering convention, architecture constraint, completion gate, terminology rule, or documentation rule changes.
2. Update `docs/PROGRESS.md` whenever a feature becomes implemented, receives real-device verification, changes status, exposes a known bug, or gains a concrete next step.
3. Update `docs/DESIGN.md` only when the intended product behavior or architecture decision changes; implementation progress alone does not belong there.
4. Keep facts in one canonical location. Link to that location instead of copying large sections between Markdown files.
5. Use repository-relative Markdown links and repair all inbound links whenever a document moves or is renamed.
6. Never store credentials, tokens, private test payloads, fixed device addresses, personal paths, or other sensitive/runtime-specific values in Markdown. Use placeholders and describe the secure injection mechanism.
7. Prefer concise current-state documentation over chronological session narration. Remove stale claims when implementation changes.
8. Before finishing a documentation reorganization, list root and `docs/` Markdown files and search for broken references to old filenames.

## Architecture

Clean Architecture is enforced by directory:

- `lib/domain/`: pure models and interfaces, with no Flutter or IO dependencies. Central types include `DiskRepository`, `DiskCapabilities`, `FileEntry`, `FilePage`, `TransferTask`, `TransferItem`, `TransferManager`, and `TransferPlanner`.
- `lib/data/`: repository implementations, `DiskRegistry`, persistence, credentials, OSS, and LAN services.
- `lib/presentation/`: Cubits and widgets. Cubits project state and coordinate UI; transfer business rules stay out of presentation.

`lib/core/di.dart` wires singleton `DiskRegistry` and `TransferManager` instances through `get_it`. `setupDi()` completes before `runApp()`.

### Disk contract

Every source implements `DiskRepository`: `list`, `stat`, `read`, `write`, `delete`, `rename`, `mkdir`, and `probe`. Upper layers must query `DiskCapabilities` and select legal strategies; never assume an operation is cheap, seekable, or atomic.

When adding a disk type:

1. Implement its repository and capability preset in `disk_capabilities.dart`.
2. Add the case to `DiskRegistry._createRepo` and `_rebuildRepo`.
3. Ensure presentation disables operations unsupported by its capabilities.

Disk-internal paths are `/`-rooted POSIX paths; directories have no trailing slash.

- Local maps paths under `config['rootPath']` and `_resolve` must reject `..` traversal.
- OSS has no real directories. It uses `prefix` plus `delimiter='/'`; `CommonPrefixes` become directories and `Contents` become files. `mkdir` writes a zero-byte `path/` placeholder object. OSS prefix directories cannot be renamed; file rename is non-atomic copy+delete. Directory delete recursively removes the prefix.
- OSS directory listings use a short shared in-memory TTL cache. Normal navigation may reuse it; explicit refresh and every write/mkdir/rename/delete must invalidate affected directory entries. Directory time comes from a bounded-concurrency HEAD request for an existing `path/` placeholder and is cached with the listing.
- Dotfiles (`name.startsWith('.')`) are hidden by default in the UI and can be revealed with the toolbar toggle.

### Transfer engine

`TransferManager` owns the global concurrency-capped queue. Transfers stream `src.read(...)` into `dst.write(...)` without buffering the whole file. `TransferPlanner` recursively expands directories while preserving relative paths.

Strict semantics from DESIGN §6.3:

- Copy is the default. Move requires explicit confirmation.
- Move writes and verifies the target before deleting the source. Failure keeps the source and marks the task partial; never trade correctness for cleanup.

`TransferCubit` only projects `TransferManager.stream`. Both `send_to.dart` and split-pane drag/drop must funnel through `showSendToDialog`.

### Responsive UI and visual system

`AppShell` uses three breakpoints:

- `<600`: drawer sidebar and one `FileBrowser`.
- `600–1024`: rail and one `FileBrowser`.
- `>1024`: fixed sidebar and `DualPane`.

Use Material 3 semantic colors through `Theme.of(context).colorScheme`; avoid hardcoded black/white surfaces. Reuse `GlassPanel` and `AuroraBackground`. The visual language is warm paper surfaces, ink hierarchy, bright-orange accent with restrained ambient glow, rounded cards, and subdued Liquid Glass blur (surface/card levels carry no highlight gradient) with an opaque accessibility fallback. The interactive HTML reference for layout, density, and both theme palettes is `docs/mockups/sdisk-compact.html`. Verify both light and dark modes for new pages.

## Codebase conventions

- User-facing terminology is **传输 / 发送 / 接收**, never 上传 / 下载. The app has no account system; say **移除全部云盘配置**, not 退出登录.
- OSS AccessKey secrets and LAN tokens belong only in `CredentialStore`; never put them in `Disk.config`, persisted JSON, documentation, logs, screenshots, or commits.
- Removing a disk removes only its local configuration and credential. It must not delete remote or local disk contents.
- Destructive file operations require explicit confirmation. OSS and remote deletes must be described as permanent.
- File timestamps are stored in UTC and displayed in local time. Sizes use 1024-based units from `core/format.dart`.
- Long-lived Cubit subscriptions must be canceled in `close()`.
- Preserve actionable OSS error classification in `OssException` and `_ensure2xx`; do not expose raw status codes as the only message.
- macOS App Sandbox is disabled in `macos/Runner/DebugProfile.entitlements` for development. Re-enabling it requires security-scoped bookmarks (DESIGN §10).

## Official references

- Alibaba Cloud OSS official documentation: https://help.aliyun.com/zh/oss/
- For OSS object semantics, prefix behavior, signing, authorization, transfer limits, and error codes, consult the current official documentation before relying on assumptions.
