#!/usr/bin/env bash
# Termux tutorial, recorded section by section.
# Each section is one screen recording (720x1280, 9:16) paired with one narration clip in audio-v2/.
# Set-up steps (Chrome first run, Termux first launch) happen off camera, before the sections.
set -uo pipefail

REC=rec
rm -rf "$REC"; mkdir -p "$REC"
LOG="$REC/log.txt"
log() { echo "[$(date +%T)] $*" | tee -a "$LOG"; }
dur() { python3 -c "import wave; w=wave.open('audio-v2/$1.wav'); print(round(w.getnframes()/w.getframerate(), 2))"; }

# ---- Termux APK: latest universal build from the official repository ------------------
APK_URL=$(curl -sL https://api.github.com/repos/termux/termux-app/releases/latest \
  | python3 -c "import json,sys; d=json.load(sys.stdin); print(next(a['browser_download_url'] for a in d['assets'] if a['name'].endswith('universal.apk')))")
curl -sL -o termux.apk "$APK_URL"
log "APK: $APK_URL ($(stat -c %s termux.apk) bytes)"

# ---- device setup -----------------------------------------------------------------------
adb wait-for-device
until [ "$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = "1" ]; do sleep 2; done
adb shell input keyevent 82 || true
adb shell settings put system accelerometer_rotation 0
adb shell settings put system user_rotation 0
adb shell wm size 1080x1920
adb shell wm density 420
for p in com.android.chrome com.google.android.documentsui com.android.documentsui; do
  adb shell appops set "$p" REQUEST_INSTALL_PACKAGES allow >/dev/null 2>&1 || true
done
adb shell input keyevent 3
log "device ready: $(adb shell wm size | tr -d '\r')"

# ---- helpers ----------------------------------------------------------------------------
tap() { python3 scripts/tap.py "$@" >> "$LOG" 2>&1; }
typ() { # type in small chunks: fast typing makes Chrome and Termux drop characters
  local s="$1" i chunk
  for ((i = 0; i < ${#s}; i += 4)); do
    chunk="${s:i:4}"
    adb shell "input text '$(printf '%s' "$chunk" | sed 's/ /%s/g')'"
    sleep 0.4
  done
  sleep 1
}
enter() { adb shell input keyevent 66; sleep 1; }
focus_is() { adb shell dumpsys window 2>/dev/null | tr -d '\r' | grep mCurrentFocus | grep -qi "$1"; }
urlbar() { # Chrome hides its address bar while the page is scrolled: scroll to the top first
  if ! tap 4 'url_bar' 'Rechercher ou saisir' 'Search or type'; then
    for _ in 1 2 3; do adb shell input swipe 540 500 540 1500 200; sleep 0.6; done
    tap 8 'url_bar' 'Rechercher ou saisir' 'Search or type' || log "  url bar not found"
  fi
}
open_chrome() {
  adb shell am start -n com.android.chrome/com.google.android.apps.chrome.Main >> "$LOG" 2>&1
  sleep 4
  focus_is com.android.chrome || log "  WARNING chrome not in focus"
}
open_termux() {
  adb shell monkey -p com.termux -c android.intent.category.LAUNCHER 1 >> "$LOG" 2>&1
  sleep 3
  focus_is com.termux || log "  WARNING termux not in focus"
}

# ---- off-camera set-up ------------------------------------------------------------------
prewarm_chrome() { # accept Chrome's first-run screens so they never reach the video
  open_chrome
  tap 8 'Accepter et continuer' 'Accept & continue' 'Accept and continue'
  tap 6 'Non merci' 'No thanks'
  sleep 2
  adb shell input keyevent 3; sleep 2
}
ensure_apk() { # if the browser did not download the APK, put the official file in Downloads
  if ! adb shell ls /sdcard/Download 2>/dev/null | tr -d '\r' | grep -q universal; then
    adb push termux.apk /sdcard/Download/termux-app_universal.apk >> "$LOG" 2>&1 \
      && log "  APK copied to Downloads by the script (no browser download)"
  fi
}
ensure_termux() {
  if ! adb shell pm path com.termux 2>/dev/null | tr -d '\r' | grep -q '^package:'; then
    adb install -r termux.apk >> "$LOG" 2>&1 && log "  Termux installed (fallback)"
  fi
}
prewarm_termux() { # first launch of Termux (environment set-up) happens off camera
  adb shell monkey -p com.termux -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
  sleep 75
  adb shell input keyevent 3; sleep 2
}

# ---- recording of one section -----------------------------------------------------------
SEC_PID=""
rec_start() {
  adb shell rm -f /sdcard/rec.mp4 >/dev/null 2>&1
  adb shell screenrecord --size 720x1280 --bit-rate 6000000 --time-limit 170 /sdcard/rec.mp4 &
  SEC_PID=$!
  sleep 2
}
rec_stop() { # $1 = section id
  adb shell 'kill -2 $(pidof screenrecord)' >/dev/null 2>&1
  wait "$SEC_PID"
  sleep 1
  adb pull /sdcard/rec.mp4 "$REC/$1.mp4" >/dev/null 2>&1 && log "  saved $1.mp4" || log "  no recording for $1"
}
section() { # $1 = section id, $2 = action function
  local id=$1 action=$2
  local t0; t0=$(date +%s.%N)
  log "section $id"
  rec_start
  "$action" || log "  warning: $action returned non-zero"
  # keep the screen until the voice-over of this section is finished
  local now; now=$(date +%s.%N)
  sleep "$(python3 -c "print(max(0.0, $(dur "$id") - ($now - $t0)))")"
  rec_stop "$id"
}

# ---- scenes -----------------------------------------------------------------------------
a01() { adb shell input keyevent 3; }

a02() { # Google search for Termux
  open_chrome
  urlbar
  typ "https://www.google.com/search?q=termux"
  enter
  sleep 5
}

a03() { # type the repository address once
  urlbar
  typ "https://github.com/termux/termux-app"
  enter
  sleep 6
}

a04() { # releases page: show the universal APK in the Assets list
  urlbar
  typ "https://github.com/termux/termux-app/releases/latest"
  enter
  sleep 8
  SCROLL=6 tap 20 '^Assets' 'Assets'
  sleep 1
  for _ in 1 2 3; do adb shell input swipe 540 1500 540 900 400; sleep 1.2; done
  SCROLL=6 tap 20 'universal\.apk'
}

a05() { # Downloads -> open the APK -> install
  adb shell am start -a android.intent.action.VIEW_DOWNLOADS >> "$LOG" 2>&1
  sleep 3
  SCROLL=2 tap 15 'universal' 'termux-app'
  tap 25 '^Installer$' '^Install$'
  sleep 4
  tap 10 '^Ouvrir$' '^Open$' '^Terminé$' '^Done$'
}

a06() { # Termux: pwd, ls
  open_termux
  sleep 2
  typ "pwd"; enter; sleep 3
  typ "ls"; enter; sleep 3
}

a07() { # Termux: storage permission
  typ "termux-setup-storage"; enter; sleep 3
  tap 12 '^ALLOW$' '^Autoriser$' '^Allow$'
  sleep 3
  typ "ls storage"; enter; sleep 3
}

a08() { sleep 1; } # end card: keep the Termux prompt on screen

# ---- run ---------------------------------------------------------------------------------
prewarm_chrome
section s01 a01
section s02 a02
section s03 a03
section s04 a04
ensure_apk
section s05 a05
ensure_termux
prewarm_termux
section s06 a06
section s07 a07
section s08 a08

touch "$REC/DONE"
log "done"
exit 0
