#!/usr/bin/env bash
# Records the emulator screen in 9:16 (720x1280) while the Termux tutorial is performed for real:
# Chrome -> Google search -> official GitHub repo -> APK download -> install -> Termux commands.
# Each step starts with its voice-over (audio/nNN.wav) and lasts at least as long as that voice-over.
set -uo pipefail

REC=rec
rm -rf "$REC"; mkdir -p "$REC"
LOG="$REC/log.txt"
log() { echo "[$(date +%T)] $*" | tee -a "$LOG"; }
dur() { python3 -c "import wave; w=wave.open('audio/n$1.wav'); print(w.getnframes()/w.getframerate())"; }

# ---- device setup -------------------------------------------------------------------------
adb wait-for-device
until [ "$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = "1" ]; do sleep 2; done
adb shell input keyevent 82 || true
adb shell settings put system accelerometer_rotation 0
adb shell settings put system user_rotation 0
# Portrait 9:16 display (1080x1920) so the whole interface is visible at its natural format.
adb shell wm size 1080x1920
adb shell wm density 420
for p in com.android.chrome com.google.android.documentsui com.android.documentsui; do
  adb shell appops set "$p" REQUEST_INSTALL_PACKAGES allow >/dev/null 2>&1 || true
done
adb shell input keyevent 3
log "device ready: $(adb shell wm size | tr -d '\r') $(adb shell wm density | tr -d '\r')"
log "installed browsers/termux: $(adb shell pm list packages | tr -d '\r' | grep -E 'chrome|termux' | tr '\n' ' ')"
log "chrome launcher: $(adb shell cmd package resolve-activity --brief -c android.intent.category.LAUNCHER com.android.chrome 2>&1 | tr -d '\r' | tail -1)"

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

a04() { # releases page -> universal APK -> download
  focus_is com.android.chrome || open_chrome
  urlbar
  typ "https://github.com/termux/termux-app/releases/latest"
  enter
  sleep 8
  SCROLL=6 tap 20 '^Assets' 'Assets'
  sleep 2
  if ! SCROLL=8 tap 25 'universal\.apk'; then
    log "  APK link not tapped, opening the APK address directly"
    urlbar
    typ "https://github.com/termux/termux-app/releases/download/v0.118.3/termux-app_v0.118.3+github-debug_universal.apk"
    enter
  fi
  for _ in $(seq 1 60); do
    adb shell ls /sdcard/Download 2>/dev/null | tr -d '\r' | grep -q 'universal' && break
    sleep 3
  done
  log "  downloads: $(adb shell ls /sdcard/Download 2>/dev/null | tr -d '\r' | grep universal | tr '\n' ' ')"
  sleep 2
}

a05() { # install the downloaded APK from chrome://downloads
  focus_is com.android.chrome || open_chrome
  adb shell am start -a android.intent.action.VIEW_DOWNLOADS >> "$LOG" 2>&1
  sleep 4
  SCROLL=3 tap 15 'universal'
  tap 25 '^Installer$' '^Install$'
  sleep 6
  tap 8 '^Ouvrir$' '^Open$' '^Terminé$' '^Done$'
  if ! adb shell pm path com.termux 2>/dev/null | tr -d '\r' | grep -q '^package:'; then
    f=$(adb shell ls /sdcard/Download 2>/dev/null | tr -d '\r' | grep universal | head -1)
    log "  fallback: installing '/sdcard/Download/$f' with pm"
    [ -n "$f" ] && adb shell pm install -r "/sdcard/Download/$f" | tee -a "$LOG"
  fi
  sleep 2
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
