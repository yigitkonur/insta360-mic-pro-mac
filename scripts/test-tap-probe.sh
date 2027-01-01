#!/bin/zsh
# Run explicitly on a logged-in Mac. A reader may need System Audio Recording permission.
set -euo pipefail
cd "${0:A:h}/.."
probe=build/MicProTapProbe.app/Contents/MacOS/MicProTapProbe
reader_app=build/MicProTapReader.app
reader="$reader_app/Contents/MacOS/MicProTapReader"
count=${1:-50}
if [[ $# -gt 1 || "$count" != <1-50> || "$count" == 0* ]]; then
  echo 'Usage: ./scripts/test-tap-probe.sh [1-50]' >&2
  exit 2
fi
if [[ ! -x "$probe" || ! -x "$reader" ]]; then
  echo 'Run ./scripts/build-tap-probe.sh first.' >&2
  exit 1
fi
"$reader" --absent
defaults_before=$("$reader" --routes)
report=$(mktemp -t micpro-reader)
probe_pid=''
launcher_pid=''
function check_routes() {
  local current
  current=$("$reader" --routes) || return 1
  if [[ "$current" != "$defaults_before" ]]; then
    echo 'Default audio routes changed during the test.' >&2
    return 1
  fi
}
function stop_probe() {
  if [[ -n "$launcher_pid" ]]; then
    kill -TERM "$launcher_pid" 2>/dev/null || true
    launcher_pid=''
  fi
  if [[ -n "$probe_pid" ]]; then
    kill -TERM "$probe_pid" 2>/dev/null || true
    local pid="$probe_pid"
    probe_pid=''
    for attempt in {1..50}; do
      if ! kill -0 "$pid" 2>/dev/null; then break; fi
      sleep 0.1
    done
    if kill -0 "$pid" 2>/dev/null; then
      echo 'Producer did not stop in five seconds.' >&2
      kill -KILL "$pid" 2>/dev/null || true
    fi
    wait "$pid"
  fi
}

trap 'stop_probe || true; rm -f "$report" "$report.err"' EXIT
trap 'exit 1' INT TERM HUP
inspection=0
result=0
function capture() {
  "$probe" --tone 150 &
  probe_pid=$!
  # Wait for registration and the 150 ms ring pre-roll before opening any reader.
  local presence=''
  for attempt in {1..50}; do
    kill -0 "$probe_pid" 2>/dev/null || return 1
    if ! presence=$("$reader" --absent); then
      [[ "$presence" == "FAIL present "* ]] || { echo "$presence" >&2; return 1; }
      break
    fi
    sleep 0.1
  done
  [[ "$presence" == "FAIL present "* ]] || { echo 'Input did not appear.' >&2; return 1; }
  sleep 1
  # Check default eligibility independently from opening the device by UID.
  "$reader" --inspect || inspection=$?
  if (( inspection != 0 && inspection != 3 )); then return "$inspection"; fi
  check_routes || return 1
  # Launch as an application. A binary launched directly may inherit the
  # terminal's capture permissions. open -W does not return the app's exit code.
  # Give the app up to 120 s, including the first permission prompt. Use the
  # script's PID so the reader can also quit if this script is interrupted.
  python3 -c 'import os, signal, sys; signal.alarm(130); os.execvp("open", ["open", *sys.argv[1:]])' \
    -g -n -W --stdout "$report" --stderr "$report.err" --env "MICPRO_TEST_PARENT_PID=$$" \
    "$reader_app" --args --tone "$count" &
  launcher_pid=$!
  local launch_result=0
  wait "$launcher_pid" || launch_result=$?
  launcher_pid=''
  if [[ -s "$report.err" ]]; then cat "$report.err" >&2; fi
  cat "$report" || return 1
  (( launch_result == 0 )) || return 1
  grep -Fxq "summary passed=$count failed=0 total=$count" "$report" || return 1
  check_routes
}
capture || result=$?
stop_probe || result=1
"$reader" --absent || result=1
check_routes || result=1
if (( result != 0 )); then exit "$result"; fi
echo 'The tap closed and default audio routes stayed unchanged.'
exit "$inspection"
