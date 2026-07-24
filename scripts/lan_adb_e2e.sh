#!/usr/bin/env bash
# 双机局域网互传 ADB 自动化测试（debug APK + sdisk_auto_share intent）
set -euo pipefail

PKG=com.sdisk.sdisk
ACTIVITY=$PKG/.MainActivity
HTTP_PORT=49110
PROBE_PORT=49111
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

HOST_DEV="${HOST_DEV:-}"   # 共享端，如 USB 热点机 serial
CLIENT_DEV="${CLIENT_DEV:-}" # 发现/接收端，如 wireless adb host:port

die() { echo "ERROR: $*" >&2; exit 1; }

pick_devices() {
  if [[ -z "$HOST_DEV" || -z "$CLIENT_DEV" ]]; then
    # macOS 自带 bash 3.2 无 mapfile，用 while read 收集。
    local devs=() line
    while IFS= read -r line; do
      devs+=("$line")
    done < <(adb devices | awk 'NR>1 && $2=="device" {print $1}')
    ((${#devs[@]} >= 2)) || die "需要两台 device；当前: ${devs[*]:-none}"
    HOST_DEV="${HOST_DEV:-${devs[0]}}"
    CLIENT_DEV="${CLIENT_DEV:-${devs[1]}}"
  fi
  echo "HOST=$HOST_DEV CLIENT=$CLIENT_DEV"
}

# 共享端局域网接口集合：热点/无线可能落在 wlan*/swlan*/ap* 上（两函数保持一致）。
host_ip() {
  adb -s "$HOST_DEV" shell ip -4 addr | awk '
    /inet / && !/127\.0\.0\.1/ && ($NF ~ /^(wlan|swlan|ap)/) {
      split($2,a,"/"); print a[1]; exit
    }
  ' | tr -d '\r'
}

subnet_broadcast() {
  # 直接读取 ip -4 addr 输出 inet 行的 brd 字段（AGENTS.md 要求），不按 /24 硬算。
  local brd
  brd=$(adb -s "$HOST_DEV" shell ip -4 addr | awk '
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

# 从设备 logcat 的「LAN debug share:」行解析 debug 令牌
# （该行由 lib/core/lan_debug.dart 的 debugPrint 输出，形如
#  「LAN debug share: <name> @ <ip>:<port> token=<token>」）。
parse_debug_token() {
  local dev=$1 token i
  for ((i = 0; i < 10; i++)); do
    token=$(adb -s "$dev" logcat -d 2>/dev/null | grep 'LAN debug share:' | tail -1 \
      | sed -n 's/.*token=\([^[:space:]]*\).*/\1/p' | tr -d '\r' || true)
    if [[ -n "$token" ]]; then
      echo "$token"
      return 0
    fi
    sleep 1
  done
  return 1
}

seed_payload() {
  local dev=$1 label=$2
  adb -s "$dev" shell run-as $PKG mkdir files/share_test 2>/dev/null || true
  adb -s "$dev" shell run-as $PKG sh -c "printf 'sdisk-lan-$label\n' >files/share_test/payload.txt" 2>/dev/null || true
  adb -s "$dev" shell run-as $PKG cat files/share_test/payload.txt 2>/dev/null | tr -d '\r' || true
}

start_host_share() {
  adb -s "$HOST_DEV" shell am force-stop $PKG
  sleep 1
  adb -s "$HOST_DEV" shell am start -n $ACTIVITY --ez sdisk_auto_share true
  sleep 3
}

main() {
  pick_devices
  echo "=== 1. 构建并安装 debug APK ==="
  if [[ "${SKIP_BUILD:-}" != "1" ]]; then
    (cd "$ROOT" && flutter build apk --debug >/dev/null)
  fi
  adb -s "$HOST_DEV" install -r "$ROOT/build/app/outputs/flutter-apk/app-debug.apk"
  adb -s "$CLIENT_DEV" install -r "$ROOT/build/app/outputs/flutter-apk/app-debug.apk"

  echo "=== 2. 注入测试文件（共享端） ==="
  PAYLOAD=$(seed_payload "$HOST_DEV" host)
  echo "payload: $PAYLOAD"

  echo "=== 3. 共享端自动起服务 ==="
  start_host_share
  DEBUG_TOKEN=$(parse_debug_token "$HOST_DEV") \
    || die "无法从 logcat 解析 LAN debug token；确认安装的是 debug 构建且共享已启动"
  echo "debug token: $DEBUG_TOKEN"
  HIP=$(host_ip)
  [[ -n "$HIP" ]] || die "无法解析共享端 WiFi IP"
  echo "host IP: $HIP"

  BROADCAST=$(subnet_broadcast)
  [[ -n "$BROADCAST" ]] || BROADCAST="255.255.255.255"
  echo "=== 4. UDP 发现 (broadcast=$BROADCAST) ==="
  (cd "$ROOT" && dart run scripts/lan_probe.dart "$BROADCAST")

  echo "=== 5. HTTP ping / list / upload / download ==="
  curl -sf "http://$HIP:$HTTP_PORT/ping" | tee /tmp/sdisk_ping.json
  echo ""
  # 先落盘再截断显示，避免 curl 被 head 提前关闭触发 SIGPIPE（pipefail 下中断脚本）。
  curl -sf -H "x-sdisk-token: $DEBUG_TOKEN" \
    "http://$HIP:$HTTP_PORT/list?path=/" -o /tmp/sdisk_list.json
  head -c 500 /tmp/sdisk_list.json
  echo ""
  echo "upload-from-mac-$(date +%s)" >/tmp/sdisk_upload.txt
  curl -sf -H "x-sdisk-token: $DEBUG_TOKEN" \
    -T /tmp/sdisk_upload.txt \
    "http://$HIP:$HTTP_PORT/file?path=/share_test/uploaded_from_mac.txt"
  curl -sf -H "x-sdisk-token: $DEBUG_TOKEN" \
    "http://$HIP:$HTTP_PORT/file?path=/share_test/uploaded_from_mac.txt"
  echo ""

  echo "=== 6. （跳过重复上传） ==="

  echo "=== 7. App 内互传（客户端自动加盘 + 复制） ==="
  adb -s "$CLIENT_DEV" shell am force-stop $PKG
  sleep 1
  adb -s "$CLIENT_DEV" shell am start -n $ACTIVITY \
    --es sdisk_auto_add_lan_host "$HIP" \
    --es sdisk_auto_copy_from_lan "/share_test/uploaded_from_mac.txt"
  sleep 8
  # 验证门禁：客户端日志必须出现自动加盘/复制记录，否则显式失败。
  if ! adb -s "$CLIENT_DEV" logcat -d | grep -iE 'LAN debug (add|copy)' | tail -5; then
    die "客户端日志未见 LAN debug add/copy：自动加盘或复制未成功（adb -s $CLIENT_DEV logcat -s flutter 排查）"
  fi
  echo ""
  echo "=== 全部自动化步骤完成 ==="
}

main "$@"
