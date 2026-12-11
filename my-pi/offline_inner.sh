#!/bin/bash
# offline_check.sh가 Docker(arm64 Debian) 안에서 실행하는 부분. 저장소는 /src (읽기 전용)
set -uo pipefail

PASS=0
FAIL=0
WARN=0
pass() { echo "PASS  $*"; PASS=$((PASS + 1)); }
fail() { echo "FAIL  $*"; FAIL=$((FAIL + 1)); }
warn() { echo "WARN  $*"; WARN=$((WARN + 1)); }

MODS=(buzzer button dot-matrix 7-segment)
HDRS=(/usr/src/linux-headers-*-arm64)
fresh() { rm -rf /w && cp -r /src /w; }

echo "== 1. 커널 모듈 빌드 (팀 build 스크립트, SKIP_SCP=1) + W=1 경고"
for k in "${HDRS[@]}"; do
    kv="${k#/usr/src/linux-headers-}"
    fresh
    for m in "${MODS[@]}"; do
        if out="$(ENVSETUP=/dev/null SKIP_SCP=1 KDIR="$k" bash "/w/$m/scripts/${m}_build.sh" 2>&1)" \
            && [ -f "/w/$m/driver/$m.ko" ]; then
            pass "$kv $m.ko"
        else
            fail "$kv $m 빌드"
            echo "$out" | tail -n 15
            continue
        fi
        if ! w="$(make -s -C "/w/$m/driver" KDIR="$k" clean 2>&1 &&
                   make -s -C "/w/$m/driver" KDIR="$k" W=1 2>&1)"; then
            fail "$kv $m W=1 빌드"
            printf '%s\n' "$w"
        elif grep -E 'warning:|error:' <<< "$w"; then
            warn "$kv $m W=1 경고"
        fi
    done
done

echo
echo "== 2. my-pi/pi_build.sh (Pi에서 할 빌드 과정, 커널 헤더 ${HDRS[-1]#/usr/src/linux-headers-})"
fresh
if KDIR="${HDRS[-1]}" PI_BASE=/tmp/base bash /w/my-pi/pi_build.sh > /tmp/pi_build.log 2>&1; then
    ok=1
    for f in driver/buzzer.ko driver/button.ko driver/dot-matrix.ko driver/7-segment.ko application/elevator; do
        [ -f "/tmp/base/$f" ] || { ok=0; echo "  없음: $f"; }
    done
    if [ "$ok" = 1 ]; then
        pass "pi_build.sh: 모듈 4개 + elevator"
        sed -n '/== 결과/,$p' /tmp/pi_build.log
    else
        fail "pi_build.sh 결과물"
    fi
else
    fail "pi_build.sh"
    tail -n 20 /tmp/pi_build.log
fi

echo
echo "== 3. application 모의 운행 (--mock)"
app=/w/application/elevator
if [ ! -x "$app" ]; then
    fail "elevator 실행 파일 없음 (2단계 실패)"
else
    fast=(--mock --travel-ms 100 --door-ms 100 --hold-ms 100 --beep-ms 50)
    out="$(printf '25\n' | timeout 60 "$app" "${fast[@]}" 2>&1)"
    rc=$?
    floors="$(echo "$out" | grep -oE 'OUTPUT floor=[12]' | cut -d= -f2 | uniq | tr '\n' ' ')"
    beeps="$(echo "$out" | grep -c 'OUTPUT buzzer=ON')"
    if [ "$rc" = 0 ] && [ "$floors" = "1 2 1 " ] && [ "$beeps" -ge 2 ]; then
        pass "2층 요청 후 1층 호출: 층 표시 1 -> 2 -> 1, 도착 부저 ${beeps}번"
    else
        fail "2층 요청 후 1층 호출: exit=$rc, 층 표시 '${floors}', 부저 ${beeps}번 (기대: 1 2 1, 2번 이상)"
        echo "$out" | tail -n 15
    fi
    out="$(printf '6\n' | timeout 60 "$app" "${fast[@]}" 2>&1)"
    rc=$?
    floors="$(echo "$out" | grep -oE 'OUTPUT floor=[12]' | cut -d= -f2 | uniq | tr '\n' ' ')"
    if [ "$rc" = 0 ] && [ "$floors" = "1 2 " ]; then
        pass "2층 호출 (OUT2 ▼): 층 표시 1 -> 2"
    else
        fail "2층 호출: exit=$rc, 층 표시 '${floors}' (기대: 1 2)"
        echo "$out" | tail -n 10
    fi
    if printf 'q\n' | timeout 10 "$app" --mock >/dev/null 2>&1; then
        pass "q 입력으로 바로 종료"
    else
        fail "q 입력 종료"
    fi
    if "$app" --no-such-option >/dev/null 2>&1; then
        fail "없는 옵션을 받아들임"
    else
        pass "없는 옵션은 거절"
    fi
fi

echo
echo "== 4. 셸 스크립트 문법 (bash -n)"
n=0
while IFS= read -r f; do
    n=$((n + 1))
    if ! bash -n "$f" 2>/tmp/bashn.err; then
        fail "bash -n ${f#/src/}"
        cat /tmp/bashn.err
    fi
done < <(find /src -name '*.sh' -not -path '*/.git/*' | sort)
pass "셸 스크립트 ${n}개 문법 확인"

echo
echo "== 5. 과제 규칙: GPIO는 레지스터로 직접 제어 (gpiod, WiringPi, 커널 기존 드라이버 금지)"
if bash /src/my-pi/check_gpio_source.sh; then
    pass "네 드라이버가 BCM2711 MMIO 사용"
else
    fail "GPIO 직접 제어 방식 검사"
fi
if python3 /src/my-pi/check_gpio_mmio.py; then
    pass "BCM2711 가짜 레지스터 검사"
else
    fail "BCM2711 가짜 레지스터 검사"
fi

echo
echo "== 6. GPIO 보조 진단"
if bash /src/my-pi/check_gpio_preflight.sh; then
    pass "Pi 점검 스크립트의 GPIO 보조 진단"
else
    fail "Pi 점검 스크립트의 GPIO 보조 진단"
fi

echo
echo "== 결과: PASS $PASS, FAIL $FAIL, WARN $WARN"
[ "$FAIL" = 0 ]
