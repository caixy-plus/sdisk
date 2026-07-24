#!/usr/bin/env bash
# Android（USB 热点机）共享 + iOS 模拟器发现/互传联调
set -euo pipefail

PKG=com.sdisk.sdisk
ACTIVITY=$PKG/.MainActivity
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

ANDROID_DEV="${ANDROID_DEV:-}"
IOS_SIM="${IOS_SIM:-}"   # flutter devices 里的 simulator id

die() { echo "ERROR: $*" >&2; exit 1; }

pick_devices() {
  if [[ -z "$ANDROID_DEV" ]]; then
    # macOS 自带 bash 3.2 无 mapfile，用 while read 收集。
    local usb=() line
    while IFS= read -r line; do
      usb+=("$line")
    done < <(adb devices | awk 'NR>1 && $2=="device" && $1 !~ /:/ {print $1}')
    ((${#usb[@]} >= 1)) || die "需要 USB 连接的 Android 设备"
    ANDROID_DEV="${usb[0]}"
  fi
  if [[ -z "$IOS_SIM" ]]; then
    IOS_SIM=$(xcrun simctl list devices booted 2>/dev/null | grep -oE '[A-F0-9-]{36}' | head -1)
  fi
  [[ -n "$IOS_SIM" ]] || die "需要已启动的 iOS 模拟器"
  echo "ANDROID=$ANDROID_DEV IOS_SIM=$IOS_SIM"
}

# 局域网接口集合与 subnet_broadcast 同 scripts/lan_adb_e2e.sh 保持一致。
host_ip() {
  adb -s "$ANDROID_DEV" shell ip -4 addr | awk '
    /inet / && !/127\.0\.0\.1/ && ($NF ~ /^(wlan|swlan|ap)/) {
      split($2,a,"/"); print a[1]; exit
    }
  ' | tr -d '\r'
}

subnet_broadcast() {
  # 直接读取 ip -4 addr 输出 inet 行的 brd 字段（AGENTS.md 要求），不按 /24 硬算。
  local brd
  brd=$(adb -s "$ANDROID_DEV" shell ip -4 addr | awk '
    /inet / && !/127\.0\.0\.1/ && ($NF ~ /^(wlan|swlan|ap)/) {
      for (i = 1; i < NF; i++) {
        if ($i == "brd") { print $(i+1); exit }
      }
    }
  ' | tr -d '\r')
  if [[ -z "$brd" ]]; then
    # 回退：个别 ROM 的 ip 输出不带 brd，按 /24 推导并告警。
    local ip
    ip=$(host_ip)
    if [[ -n "$ip" ]]; then
      echo "WARN: ip -4 addr 无 brd 字段，按 /24 推导广播地址" >&2
      brd=$(echo "$ip" | awk -F. '{print $1"."$2"."$3".255"}')
    fi
  fi
  echo "$brd"
}

# 从 Android 设备 logcat 的「LAN debug share:」行解析 debug 令牌
# （该行由 lib/core/lan_debug.dart 的 debugPrint 输出）。
parse_android_token() {
  local token i
  for ((i = 0; i < 10; i++)); do
    token=$(adb -s "$ANDROID_DEV" logcat -d 2>/dev/null | grep 'LAN debug share:' | tail -1 \
      | sed -n 's/.*token=\([^[:space:]]*\).*/\1/p' | tr -d '\r' || true)
    if [[ -n "$token" ]]; then
      echo "$token"
      return 0
    fi
    sleep 1
  done
  return 1
}

# 从 iOS 模拟器日志文件解析 debug 令牌（同一份 debugPrint 经 flutter run 输出）。
parse_ios_token() {
  local log=/tmp/sdisk_ios_lan.log token
  token=$(grep 'LAN debug share:' "$log" 2>/dev/null | tail -1 \
    | sed -n 's/.*token=\([^[:space:]]*\).*/\1/p' | tr -d '\r' || true)
  [[ -n "$token" ]] || return 1
  echo "$token"
}

start_android_share() {
  adb -s "$ANDROID_DEV" shell am force-stop $PKG
  sleep 1
  adb -s "$ANDROID_DEV" shell am start -n $ACTIVITY --ez sdisk_auto_share true
  sleep 5
}

wait_ios_log() {
  local pattern=$1 timeout=${2:-90}
  local log=/tmp/sdisk_ios_lan.log
  local i=0
  while (( i < timeout )); do
    if grep -q "$pattern" "$log" 2>/dev/null; then
      grep "$pattern" "$log" | tail -3
      return 0
    fi
    sleep 1
    # 不用 ((i++))：i=0 时返回状态 1，会被 set -e 终止。
    i=$((i+1))
  done
  echo "=== iOS log tail ===" >&2
  tail -30 "$log" >&2 || true
  die "超时：未在 iOS 日志中找到 $pattern"
}

main() {
  pick_devices
  cd "$ROOT"

  echo "=== 1. 安装 Android debug APK ==="
  flutter build apk --debug >/dev/null
  adb -s "$ANDROID_DEV" install -r build/app/outputs/flutter-apk/app-debug.apk

  echo "=== 2. Android 起共享 + 上传测试文件 ==="
  start_android_share
  ANDROID_TOKEN=$(parse_android_token) \
    || die "无法从 logcat 解析 LAN debug token；确认安装的是 debug 构建且共享已启动"
  echo "debug token: $ANDROID_TOKEN"
  HIP=$(host_ip)
  [[ -n "$HIP" ]] || die "无法解析 Android 热点 IP"
  echo "Android host: $HIP"

  echo "ios-android-test-$(date +%s)" >/tmp/sdisk_ios_test.txt
  curl -sf -H "x-sdisk-token: $ANDROID_TOKEN" \
    -T /tmp/sdisk_ios_test.txt \
    "http://$HIP:49110/file?path=/share_test/from_android.txt"
  curl -sf -H "x-sdisk-token: $ANDROID_TOKEN" \
    "http://$HIP:49110/file?path=/share_test/from_android.txt"
  echo ""

  echo "=== 3. UDP 发现（Mac，应看到 Android 且不含本机）==="
  BROADCAST=$(subnet_broadcast)
  [[ -n "$BROADCAST" ]] || BROADCAST="255.255.255.255"
  echo "broadcast: $BROADCAST"
  dart run scripts/lan_probe.dart "$BROADCAST" || true

  echo "=== 4. iOS 模拟器：自动加盘 + App 内复制 ==="
  : >/tmp/sdisk_ios_lan.log
  flutter run -d "$IOS_SIM" --debug \
    --dart-define=sdisk_auto_add_lan_host="$HIP" \
    --dart-define=sdisk_auto_copy_from_lan=/share_test/from_android.txt \
    2>&1 | tee /tmp/sdisk_ios_lan.log &
  FLUTTER_PID=$!
  trap 'kill $FLUTTER_PID 2>/dev/null || true' EXIT

  wait_ios_log "LAN debug copy: completed"

  echo "=== 5. 反向：iOS 共享 → Android 拉取（HTTP）==="
  kill $FLUTTER_PID 2>/dev/null || true
  trap - EXIT
  sleep 2

  adb -s "$ANDROID_DEV" shell am force-stop $PKG
  : >/tmp/sdisk_ios_lan.log
  flutter run -d "$IOS_SIM" --debug \
    --dart-define=sdisk_auto_share=true \
    2>&1 | tee /tmp/sdisk_ios_lan.log &
  FLUTTER_PID=$!
  trap 'kill $FLUTTER_PID 2>/dev/null || true' EXIT
  wait_ios_log "LAN debug share:"
  IOS_TOKEN=$(parse_ios_token) \
    || die "无法从 iOS 日志解析 LAN debug token"
  echo "iOS debug token: $IOS_TOKEN"
  sleep 2

  # 模拟器与 Mac 共享网络栈，从 Mac 发现 iOS
  dart run scripts/lan_probe.dart "$BROADCAST" || true
  SIM_IP=$(grep -oE 'LAN debug share: [^@]+ @ [0-9.]+' /tmp/sdisk_ios_lan.log | tail -1 | grep -oE '[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+' || true)
  if [[ -z "$SIM_IP" ]]; then
    SIM_IP=$(ifconfig en0 2>/dev/null | awk '/inet / && !/127/ {print $2; exit}')
  fi
  echo "iOS share IP (approx): $SIM_IP"
  echo "reverse-ios-$(date +%s)" >/tmp/sdisk_rev_ios.txt
  curl -sf -H "x-sdisk-token: $IOS_TOKEN" \
    -T /tmp/sdisk_rev_ios.txt \
    "http://$SIM_IP:49110/file?path=/share_test/from_ios.txt" || echo "WARN: upload to iOS failed (check local network permission)"
  curl -sf -H "x-sdisk-token: $IOS_TOKEN" \
    "http://$SIM_IP:49110/file?path=/share_test/from_ios.txt" || true
  echo ""

  adb -s "$ANDROID_DEV" shell am start -n $ACTIVITY \
    --es sdisk_auto_add_lan_host "$SIM_IP" \
    --es sdisk_auto_copy_from_lan /share_test/from_ios.txt
  sleep 8
  # 验证门禁：Android 端日志必须出现自动加盘/复制记录，否则显式失败。
  if ! adb -s "$ANDROID_DEV" logcat -d | grep -iE 'LAN debug (add|copy)' | tail -5; then
    die "Android 日志未见 LAN debug add/copy：自动加盘或复制未成功（adb -s $ANDROID_DEV logcat -s flutter 排查）"
  fi

  kill $FLUTTER_PID 2>/dev/null || true
  echo "=== iOS + Android 联调完成 ==="
}

main "$@"
