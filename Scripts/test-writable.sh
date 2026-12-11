#!/bin/bash
# Safe first-write test for NitroEC on the AN515-56.
# Run with AC plugged in:  sudo ./Scripts/test-writable.sh
#
# Sequence: fans max -> auto -> manual 50% -> auto, then a short 4-zone LED
# test and a restore of the original white static lighting. Every exit path
# puts the fans back to Auto.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
NITRO="$ROOT/build/nitroctl"
OUT="$ROOT/probe/writable-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$OUT"

[[ $EUID -eq 0 ]] || { echo "Run with sudo"; exit 1; }
[[ -x "$NITRO" ]] || { echo "Build first: make"; exit 1; }
ioreg -c NitroEC -l -w0 >/dev/null 2>&1 || { echo "NitroEC.kext is not loaded"; exit 1; }

if ioreg -c NitroEC -l -w0 | grep -q '"NitroEC ReadOnly" = Yes'; then
    echo "This is still the read-only probe. Install build/NitroEC.kext first."
    exit 1
fi

BATT="$(pmset -g batt)"
if ! grep -q "AC Power" <<<"$BATT"; then
    echo "Plug the charger in before testing fan max."
    echo "$BATT"
    exit 1
fi

FAN_TESTED=0
LED_TESTED=0

status() {
    local label="$1"
    {
        echo
        echo "===== $label  $(date '+%H:%M:%S') ====="
        "$NITRO" status 2>&1 || true
    } | tee -a "$OUT/status.log"
}

restore() {
    if [[ $FAN_TESTED -eq 1 ]]; then
        echo
        echo "Restoring fans to Auto..."
        "$NITRO" fan all auto >/dev/null 2>&1 || true
        "$NITRO" psee off >/dev/null 2>&1 || true
    fi
    if [[ $LED_TESTED -eq 1 ]]; then
        "$NITRO" led zone all FFFFFF >/dev/null 2>&1 || true
        "$NITRO" led brightness 100 >/dev/null 2>&1 || true
    fi
}
trap restore EXIT INT TERM

{
    echo "date: $(date)"
    echo "pmset:"
    echo "$BATT"
    echo
    echo "ioreg:"
    ioreg -c NitroEC -l -w0 | grep -E '"NitroEC|"IONameMatched|"IOMatchedAtBoot' || true
} > "$OUT/initial.txt"

status "before"
echo

echo ">>> fan all max (10 s)"
FAN_TESTED=1
"$NITRO" fan all max || true
sleep 10
status "after 10 s at max"
"$NITRO" fan all auto || true
sleep 4
status "after auto"

echo
echo ">>> fan all manual 50 % (10 s)"
"$NITRO" fan all manual 50 || true
sleep 10
status "after 10 s at manual 50"
"$NITRO" fan all auto || true
sleep 4
status "after auto (second time)"

echo
echo ">>> LED test: all red, then one colour per zone, then white static"
LED_TESTED=1
"$NITRO" led zone all FF0000 || true
sleep 1
status "LED all red"
"$NITRO" led zone 1 00FF00 || true
"$NITRO" led zone 2 0000FF || true
"$NITRO" led zone 3 FF00FF || true
"$NITRO" led zone 4 FFFF00 || true
sleep 1
status "LED per zone"
"$NITRO" led zone all FFFFFF || true
"$NITRO" led brightness 100 || true
sleep 1
status "LED restored white"
LED_TESTED=0

echo
echo "Done. Results in $OUT/"
echo "Look for CPU/GPU RPM changes between the max/manual/auto status blocks."
