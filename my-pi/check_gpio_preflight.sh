#!/bin/bash
# Exercise pi_check.sh without touching real GPIO or invoking real sudo.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(mktemp -d)"
trap 'rm -rf "$ROOT"' EXIT
export PI_BASE="$ROOT/base" PROC_MODULES="$ROOT/modules" CALLS="$ROOT/sudo"
mkdir -p "$PI_BASE/driver" "$PI_BASE/application" "$ROOT/my-pi" "$ROOT/application/scripts"
cp "$HERE/pi_check.sh" "$HERE/config.sh" "$ROOT/my-pi/"
cp "$HERE/../application/scripts/application_integration_check.sh" "$ROOT/application/scripts/"
for m in buzzer button dot-matrix 7-segment; do
    touch "$PI_BASE/driver/$m.ko"
done
touch "$PROC_MODULES" "$PI_BASE/application/elevator"
chmod +x "$PI_BASE/application/elevator"

pinctrl() {
    case "$CASE" in
        modern-low) printf '  9: ip pd | lo // GPIO9\n 19: ip pd | lo\n 21: ip pd | lo\n' ;;
        modern-high) printf '  9: ip pu | hi // GPIO9\n' ;;
        partial) printf '  9: ip pd | lo\n 19: ip pd | lo\n' ;;
        *) return 1 ;;
    esac
}
raspi-gpio() {
    case "$CASE" in
        legacy-low) printf 'GPIO 9: level=0 fsel=0\nGPIO 19: level=0 fsel=0\nGPIO 21: level=0 fsel=0\n' ;;
        legacy-high) printf 'GPIO 9: level=1 fsel=0\n' ;;
        *) return 1 ;;
    esac
}
sudo() { printf 'mock sudo\n' >> "$CALLS"; }
export -f pinctrl raspi-gpio sudo

check() {
    local expected="$1" rc=0
    : > "$CALLS"
    CASE="$2" FORCE="${3:-0}" bash "$ROOT/my-pi/pi_check.sh" integration > "$ROOT/output" 2>&1 || rc=$?
    if [ "$expected" = run ]; then
        if [ "$rc" != 0 ] || [ "$(wc -l < "$CALLS" | tr -d ' ')" != 1 ]; then
            printf 'FAIL  %s: expected one mock sudo call\n' "$2"
            cat "$ROOT/output"
            return 1
        fi
    elif [ "$rc" != 1 ] || [ -s "$CALLS" ] || ! grep -q '보조 진단:' "$ROOT/output"; then
        printf 'FAIL  %s: expected a blocked run\n' "$2"
        cat "$ROOT/output"
        return 1
    fi
    printf 'OK    %s (FORCE=%s): %s\n' "$2" "${3:-0}" "$expected"
}

check run modern-low
check run legacy-low
check block modern-high
check block legacy-high
check block partial
check block unreadable
check run unreadable 1
