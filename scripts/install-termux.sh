#!/usr/bin/env bash
# Installs the latest Termux (universal GitHub build) on the running emulator,
# launches it, and records the result. Runs inside reactivecircus/android-emulator-runner.
set -uo pipefail

RESULT=termux-result.txt
: > "$RESULT"
log() { echo "$*" | tee -a "$RESULT"; }

adb wait-for-device
adb shell 'while [ "$(getprop sys.boot_completed | tr -d "\r")" != "1" ]; do sleep 2; done'
adb shell input keyevent 82 || true   # unlock / dismiss keyguard
log "Android version: $(adb shell getprop ro.build.version.release | tr -d '\r')"
log "ABI: $(adb shell getprop ro.product.cpu.abi | tr -d '\r')"

# Find the latest Termux universal APK (includes x86_64) from the official repo releases.
URL=$(curl -sL https://api.github.com/repos/termux/termux-app/releases/latest \
  | python3 -c "import json,sys; d=json.load(sys.stdin); print(next(a['browser_download_url'] for a in d['assets'] if a['name'].endswith('universal.apk')))" 2>/dev/null)

if [ -z "${URL:-}" ]; then
  log "FAIL: no universal APK found in termux/termux-app latest release"
  exit 1
fi
log "APK source: $URL"

curl -sL -o termux.apk "$URL"
if ! adb install -r termux.apk | tee -a "$RESULT" | grep -q "Success"; then
  log "FAIL: adb install did not report Success"
  exit 1
fi

adb shell monkey -p com.termux -c android.intent.category.LAUNCHER 1 2>&1 | tr -d '\r' | tee -a "$RESULT"
sleep 30

log "--- pm list packages (termux / third-party) ---"
adb shell pm list packages -3 | tr -d '\r' | tee -a "$RESULT"
adb shell pm list packages | tr -d '\r' | grep -i termux | tee -a "$RESULT" || true
log "--- pm path com.termux ---"
adb shell pm path com.termux 2>&1 | tr -d '\r' | tee -a "$RESULT"
log "--- dumpsys package com.termux (head) ---"
adb shell dumpsys package com.termux 2>&1 | tr -d '\r' | head -20 | tee -a "$RESULT"

adb exec-out screencap -p > screenshot.png
log "Screenshot saved to screenshot.png"

if adb shell pm path com.termux 2>/dev/null | tr -d '\r' | grep -q "^package:"; then
  log "OK: com.termux is installed"
  exit 0
fi
log "FAIL: com.termux not installed"
exit 1
