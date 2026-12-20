#!/usr/bin/env bash
# One command to run before saying "done".
#
#   scripts/check.sh          Python script tests + xcodebuild test on the simulator
#   scripts/check.sh --fast   Python script tests + build-for-testing only (no simulator run)
#
# Simulator: iPhone 17 on iOS 26.5. Not 26.3.1: the XCTest host crashes there
# (tasks/lessons.md, 2026-07-16). Override with CHECK_DESTINATION, e.g.
#   CHECK_DESTINATION='platform=iOS Simulator,name=iPhone 17 Pro,OS=26.5' scripts/check.sh
#
# Needs the gitignored Secrets.xcconfig with real values (a fresh worktree has none).
set -euo pipefail

cd "$(dirname "$0")/.."

fast=0
for arg in "$@"; do
  case "$arg" in
    --fast) fast=1 ;;
    -h|--help) sed -n '2,12p' "$0"; exit 0 ;;
    *) echo "Unknown option: $arg" >&2; exit 2 ;;
  esac
done

PROJECT="ResumeBuilder IOS APP.xcodeproj"
SCHEME="ResumeBuilder IOS APP"
DESTINATION="${CHECK_DESTINATION:-platform=iOS Simulator,name=iPhone 17,OS=26.5}"
BUNDLE_ID="Resumebuilder-IOS.ResumeBuilder-IOS-APP"
LOG_DIR="${TMPDIR:-/tmp}/resumely-ios-check"
mkdir -p "$LOG_DIR"

if [ ! -f Secrets.xcconfig ]; then
  echo "Secrets.xcconfig is missing. Copy it from the main checkout (do not print it)," >&2
  echo "or from Secrets.xcconfig.template for a build-only run (some tests need real keys)." >&2
  exit 1
fi

step() { printf '\n==> %s\n' "$1"; }

# The tests assert English copy. A Hebrew simulator, or a language the app saved after a
# --smoke-he run, makes them fail with no code change (tasks/lessons.md, 2026-11-12).
# -testLanguage covers the device language; the saved app language beats it, so clear it.
clear_saved_language() {
  local name os udid
  name=$(printf '%s' "$DESTINATION" | sed -n 's/.*name=\([^,]*\).*/\1/p')
  os=$(printf '%s' "$DESTINATION" | sed -n 's/.*OS=\([^,]*\).*/\1/p')
  [ -n "$name" ] || return 0
  udid=$(xcrun simctl list devices available -j 2>/dev/null | python3 -c '
import json, sys
name, os_ = sys.argv[1], sys.argv[2]
matches = []
for runtime, devices in json.load(sys.stdin)["devices"].items():
    if "iOS-" not in runtime:
        continue
    version = runtime.rsplit("iOS-", 1)[-1].replace("-", ".")
    if os_ and version != os_:
        continue
    key = tuple(int(p) for p in version.split(".") if p.isdigit())
    matches += [(key, d["udid"]) for d in devices if d["name"] == name]
if matches:
    print(max(matches)[1])  # no OS= given: the newest runtime, as xcodebuild picks
' "$name" "$os" 2>/dev/null || true)
  [ -n "$udid" ] || return 0
  xcrun simctl boot "$udid" >/dev/null 2>&1 || true
  # The app keeps its language in its own container plist, not in the simulator user's
  # bundle-ID domain (tasks/lessons.md, 2026-10-19). Clear it with the app terminated.
  local container plist
  container=$(xcrun simctl get_app_container "$udid" "$BUNDLE_ID" data 2>/dev/null || true)
  [ -n "$container" ] || return 0   # app not installed: no saved language
  plist="$container/Library/Preferences/$BUNDLE_ID.plist"
  [ -f "$plist" ] || return 0
  xcrun simctl terminate "$udid" "$BUNDLE_ID" >/dev/null 2>&1 || true
  if xcrun simctl spawn "$udid" defaults delete "$plist" app_selected_language >/dev/null 2>&1; then
    echo "Cleared a saved app language on $name ($udid)."
  fi
}
start=$(date +%s)

step "Script tests (python3 -m unittest, scripts/test_*.py)"
python3 -m unittest discover -s scripts -p 'test_*.py'

if [ "$fast" -eq 1 ]; then
  step "Build app + tests, no simulator run (xcodebuild build-for-testing)"
  xcodebuild -project "$PROJECT" -scheme "$SCHEME" \
    -destination 'generic/platform=iOS Simulator' \
    -quiet build-for-testing
else
  step "Unit tests (xcodebuild test, English, $DESTINATION)"
  clear_saved_language
  log="$LOG_DIR/xcodebuild-test.log"
  if ! xcodebuild -project "$PROJECT" -scheme "$SCHEME" \
      -destination "$DESTINATION" -testLanguage en -testRegion US test >"$log" 2>&1; then
    grep -E "error:|Failing tests:|^\s+[A-Za-z]+Tests\.|Executed [0-9]+ tests|TEST FAILED|pointer being freed" "$log" | tail -40 || true
    if grep -q "pointer being freed was not allocated" "$log"; then
      echo "Note: the test host hit the known malloc teardown crash (tasks/lessons.md)." >&2
      echo "If 'Failing tests:' is empty and the count matches main, it is not your diff." >&2
    fi
    if grep -q "Unable to find a destination" "$log"; then
      echo "No simulator matches '$DESTINATION'. Set CHECK_DESTINATION to one you have (xcrun simctl list devices available)." >&2
    fi
    echo "xcodebuild test failed. Full log: $log" >&2
    exit 1
  fi
  grep -E "Executed [0-9]+ tests|TEST SUCCEEDED" "$log" | tail -3 || true
fi

printf '\ncheck.sh: all steps passed in %ss\n' "$(( $(date +%s) - start ))"
