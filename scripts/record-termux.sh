#!/usr/bin/env bash
# Records the emulator screen in 9:16 (720x1280) while the Termux tutorial is performed:
# Chrome -> Google search -> official GitHub repo -> releases page (where the universal APK is)
# -> APK installed on the device -> Termux commands.
# Each step starts with its voice-over (audio/nNN.wav) and lasts at least as long as that voice-over.
set -uo pipefail

REC=rec
rm -rf "$REC"; mkdir -p "$REC"
LOG="$REC/log.txt"
log() { echo "[$(date +%T)] $*" | tee -a "$LOG"; }
dur() { python3 -c "import wave; w=wave.open('audio/n$1.wav'); print(w.getnframes()/w.getframerate())"; }

# ---- Termux APK: latest universal build from the official repository --------------------
APK_URL=$(curl -sL https://api.github.com/repos/termux/termux-app/releases/latest \
  | python3 -c "import json,sys; d=json.load(sys.stdin); print(next(a['browser_download_url'] for a in d['assets'] if a['name'].endswith('universal.apk')))")
curl -sL -o termux.apk "$APK_URL"
log "APK: $APK_URL ($(stat -c %s termux.apk 2>/dev/null) bytes)"

# ---- device setup -------------------------------------------------------------------------
adb wait-for-device
until [ "$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = "1" ]; do sleep 2; done
adb shell input keyevent 82 || true
adb shell settings put system accelerometer_rotation 0
adb shell settings put system user_rotation 0
# Portrait 9:16 display (1080x1920) so the whole interface is visible at its natural format.
adb shell wm size 1080x1920
adb shell wm density 420
adb shell input keyevent 3
log "device ready: $(adb shell wm size | tr -d '\r') $(adb shell wm density | tr -d '\r')"
log "chrome installed: $(adb shell pm list packages com.android.chrome | tr -d '\r')"

# ---- screen recording in 180 s segments (screenrecord's maximum) --------------------------
echo "$(date +%s.%N)" > "$REC/t0.txt"
(
  i=0
  while [ ! -f "$REC/STOP" ]; do
    echo "$(date +%s.%N) $i" >> "$REC/segments.txt"
    adb shell screenrecord --size 720x1280 --bit-rate 6000000 --time-limit 180 "/sdcard/seg$i.mp4"
    i=$((i + 1))
    sleep 1
  done
) &
sleep 3

# ---- helpers ------------------------------------------------------------------------------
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
urlbar() { # Chrome hides its address bar while the page is scrolled down: scroll to the top first
  if ! tap 4 'url_bar' 'Rechercher ou saisir' 'Search or type'; then
    for _ in 1 2 3; do adb shell input swipe 540 500 540 1500 200; sleep 0.6; done
    tap 8 'url_bar' 'Rechercher ou saisir' 'Search or type' || log "  url bar not found"
  fi
}

open_chrome() {
  adb shell input keyevent 3; sleep 2
  adb shell am start -n com.android.chrome/com.google.android.apps.chrome.Main >> "$LOG" 2>&1 || \
    adb shell monkey -p com.android.chrome -c android.intent.category.LAUNCHER 1 >> "$LOG" 2>&1
  sleep 6
  if ! focus_is com.android.chrome; then
    log "  chrome not in focus after launch, tapping its icon"
    tap 10 '^Chrome$' 'Chrome'
    sleep 6
  fi
  focus_is com.android.chrome && log "  chrome in focus" || log "  WARNING chrome not in focus: $(adb shell dumpsys window 2>/dev/null | tr -d '\r' | grep mCurrentFocus)"
}

open_termux() {
  adb shell monkey -p com.termux -c android.intent.category.LAUNCHER 1 >> "$LOG" 2>&1
  sleep 4
  focus_is com.termux && log "  termux in focus" || log "  WARNING termux not in focus: $(adb shell dumpsys window 2>/dev/null | tr -d '\r' | grep mCurrentFocus)"
}

STEP_LOG="$REC/steps.txt"
step() { # step NN label action_function
  local n=$1 label=$2 action=$3
  local start; start=$(date +%s.%N)
  echo "$start $n $label" >> "$STEP_LOG"
  log "step $n: $label"
  "$action" || log "  warning: $action returned non-zero"
  adb exec-out screencap -p > "$REC/step_$n.png" 2>/dev/null || true
  local now; now=$(date +%s.%N)
  local rem; rem=$(python3 -c "print(max(0.0, $(dur "$n") - ($now - $start)))")
  sleep "$rem"
}

# ---- scenes -------------------------------------------------------------------------------
a01() { sleep 2; }

a02() { # Chrome + Google search
  open_chrome
  tap 8 'Accepter et continuer' 'Accept & continue' 'Accept and continue'
  tap 6 'Non merci' 'No thanks'
  urlbar
  typ "https://www.google.com/search?q=termux"
  enter
  sleep 6
  tap 6 'Tout accepter' 'Accept all' "J'accepte" 'I agree'
  sleep 3
}

a03() { # open the official GitHub repository from the results
  if ! tap 25 'Termux - a terminal emulator' 'terminal emulator application' 'github\.com.*termux'; then
    log "  GitHub result not found, opening the repository address"
    urlbar; typ "https://github.com/termux/termux-app"; enter
  fi
  sleep 6
}

a04() { # releases page: show where the universal APK is listed
  focus_is com.android.chrome || open_chrome
  urlbar
  typ "https://github.com/termux/termux-app/releases/latest"
  enter
  sleep 8
  SCROLL=6 tap 20 '^Assets' 'Assets'
  sleep 2
  for _ in 1 2 3; do adb shell input swipe 540 1500 540 900 400; sleep 1.5; done
}

a05() { # install the universal APK on the device
  adb shell input keyevent 3; sleep 1
  if adb install -r termux.apk >> "$LOG" 2>&1; then log "  Termux installed"; else log "  adb install failed"; fi
  sleep 4
}

a06() { # open Termux and let it set up
  open_termux
  sleep 30
}

a07() { # pkg update, then pkg install git
  typ "pkg update -y"; enter; sleep 60
  typ "pkg install -y git"; enter; sleep 60
}

a08() { # pwd and ls
  typ "pwd"; enter; sleep 3
  typ "ls"; enter; sleep 4
}

a09() { # storage permission
  typ "termux-setup-storage"; enter; sleep 3
  tap 15 '^ALLOW$' '^Autoriser$' '^Allow$'
  sleep 3
  typ "ls storage"; enter; sleep 4
}

a10() { sleep 2; }

step 01 intro a01
step 02 chrome-google a02
step 03 github-repo a03
step 04 github-download a04
step 05 install a05
step 06 open-termux a06
step 07 pkg-commands a07
step 08 pwd-ls a08
step 09 storage a09
step 10 end a10

# ---- stop recording and collect segments -------------------------------------------------
touch "$REC/STOP"
adb shell 'kill -2 $(pidof screenrecord)' >/dev/null 2>&1 || true
wait
for f in $(adb shell ls /sdcard 2>/dev/null | tr -d '\r' | grep -E '^seg[0-9]+\.mp4$'); do
  adb pull "/sdcard/$f" "$REC/" >/dev/null 2>&1 && log "pulled $f"
done
cat "$REC/segments.txt" >> "$LOG"
log "done"
exit 0
