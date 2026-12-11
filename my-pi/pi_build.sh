#!/bin/bash
# 내 Pi에서 직접 빌드 (크로스 컴파일 없이): 커널 모듈 4개 + application
# 팀 build 스크립트를 SKIP_SCP=1로 그대로 부르고, 결과를 팀 Pi의 /home/pi 자리($PI_BASE)에 모음
#   ~/knu-emb/driver/buzzer.ko, button.ko, dot-matrix.ko, 7-segment.ko
#   ~/knu-emb/application/elevator
# 실행: Pi에서 bash my-pi/pi_build.sh  (Mac에서는 bash my-pi/run.sh build)
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
. "$HERE/config.sh"
if [ -f "$HERE/config.local.sh" ]; then
    . "$HERE/config.local.sh"
fi
BASE="${PI_BASE:-$HOME/knu-emb}"
KDIR_DEFAULT="/lib/modules/$(uname -r)/build"
KDIR="${KDIR:-$KDIR_DEFAULT}"
MODS=(buzzer button dot-matrix 7-segment)
MODINFO="$(command -v modinfo || echo /usr/sbin/modinfo)"

model="$(tr -d '\0' < /proc/device-tree/model 2>/dev/null || echo '모델 정보 없음')"
echo "== $model / $(uname -r) / $(uname -m)"
case "$model" in
    *"Raspberry Pi 4"*) ;;
    *) echo "참고: Pi 4B가 아니면 드라이버가 적재되지 않음 (brcm,bcm2711만 허용)" ;;
esac
if [ ! -e "$KDIR/Makefile" ]; then
    echo "!! 커널 빌드 폴더 없음: $KDIR" >&2
    echo "   직접 빌드한 커널이면 $KDIR_DEFAULT 가 커널 소스(예: ~/linux)를 가리켜야 함" >&2
    exit 1
fi
for c in gcc make; do
    if ! command -v "$c" >/dev/null; then
        echo "!! $c 없음 (sudo apt install build-essential)" >&2
        exit 1
    fi
done

# 팀 스크립트는 ~/linux/envsetup이 있으면 크로스 컴파일 설정을 읽음. Pi에서 직접 빌드하므로 읽지 않게 함
export ENVSETUP=/dev/null SKIP_SCP=1 KDIR
unset ARCH CROSS_COMPILE
echo "KDIR=$KDIR"
for m in "${MODS[@]}"; do
    echo
    echo "== $m"
    bash "$ROOT/$m/scripts/${m}_build.sh"
done
echo
echo "== application"
CC=gcc bash "$ROOT/application/scripts/application_build.sh"

mkdir -p "$BASE/driver" "$BASE/application"
for m in "${MODS[@]}"; do
    install -m 644 "$ROOT/$m/driver/$m.ko" "$BASE/driver/$m.ko"
done
install -m 755 "$ROOT/application/elevator" "$BASE/application/elevator"

echo
echo "== 결과: $BASE"
for m in "${MODS[@]}"; do
    vm="$("$MODINFO" -F vermagic "$BASE/driver/$m.ko" | awk '{print $1}')"
    note=""
    if [ "$KDIR" = "$KDIR_DEFAULT" ] && [ "$vm" != "$(uname -r)" ]; then
        note="  !! 지금 커널($(uname -r))과 다름, insmod 실패 가능"
    fi
    printf '  driver/%-14s %s%s\n' "$m.ko" "$vm" "$note"
done
echo "  application/elevator  $(file -b "$BASE/application/elevator" 2>/dev/null | cut -d, -f1-2)"
