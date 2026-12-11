#!/bin/bash
# 내 Pi에서 점검: 팀 check 스크립트를 경로만 바꿔(/home/pi/ -> $PI_BASE/) 그대로 실행
#   bash my-pi/pi_check.sh integration   자동 검사 (네 모듈 함께, 버튼은 가상 입력)
#   bash my-pi/pi_check.sh buzzer        부품 하나씩: buzzer, 7-segment, dot-matrix, button
#   bash my-pi/pi_check.sh app [옵션]    엘리베이터 앱 (Ctrl+C로 끝, 옵션은 앱에 그대로)
#   bash my-pi/pi_check.sh all           integration, 부품 4개, app 순서로 하고 결과 표
#   bash my-pi/pi_check.sh pins          프로젝트 핀 상태
#   bash my-pi/pi_check.sh unload        남아 있는 팀 모듈 제거
# 부품 점검은 보여야 할 것을 먼저 출력하고, 끝나면 맞으면 Enter, 다르면 n을 받음
# 먼저 빌드가 필요함: bash my-pi/pi_build.sh  (Mac에서는 bash my-pi/run.sh가 둘 다 함)
set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
. "$HERE/config.sh"
if [ -f "$HERE/config.local.sh" ]; then
    . "$HERE/config.local.sh"
fi
BASE="${PI_BASE:-$HOME/knu-emb}"
PROC_MODULES="${PROC_MODULES:-/proc/modules}"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

NAMES=(buzzer button dot_matrix 7_segment)      # 커널 안 이름 (파일 이름의 - 가 _ 로)
BTN_PINS=5,6,12,16,13,26
OUT_PINS=17,27,18,23,24,25,22
SPARE_PINS=9,19,21                               # 프로젝트에서 안 쓰는 핀, 리본 케이블 방향 확인용
RESULTS=()

usage() {
    sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'
}

record() {      # record <항목> <PASS|FAIL|LOOK|SKIP> [설명]
    RESULTS+=("$(printf '%-5s %-12s %s' "$2" "$1" "${3:-}")")
    echo "   [$2] $1${3:+: $3}"
}

pins() {        # pins <쉼표 목록>
    if command -v pinctrl >/dev/null; then
        pinctrl get "$1"
    elif command -v raspi-gpio >/dev/null; then
        raspi-gpio get "$1"
    else
        echo "(pinctrl, raspi-gpio 없음)"
    fi
}

loaded() {      # 적재된 팀 모듈 이름 출력
    awk '{print $1}' "$PROC_MODULES" | grep -Ex 'buzzer|button|dot_matrix|7_segment' || true
}

translate() {   # translate <저장소 기준 경로>: /home/pi/ 를 $BASE/ 로 바꾼 사본의 경로를 출력
    local src="$ROOT/$1" dst
    dst="$WORK/$(basename "$1")"
    sed "s#/home/pi/#$BASE/#g" "$src" > "$dst"
    if grep -q '/home/pi' "$dst"; then
        echo "!! $1에 바꾸지 못한 /home/pi가 남음, 팀 스크립트가 바뀌었는지 확인" >&2
    fi
    echo "$dst"
}

preflight() {
    local m missing=0
    for m in buzzer button dot-matrix 7-segment; do
        if [ ! -f "$BASE/driver/$m.ko" ]; then
            echo "!! $BASE/driver/$m.ko 없음" >&2
            missing=1
        fi
    done
    if [ ! -x "$BASE/application/elevator" ]; then
        echo "!! $BASE/application/elevator 없음" >&2
        missing=1
    fi
    if [ "$missing" = 1 ]; then
        echo "   먼저 빌드: bash my-pi/pi_build.sh" >&2
        exit 1
    fi
    if pins "$SPARE_PINS" | grep -q '| hi'; then
        pins "$SPARE_PINS"
        echo "!! 안 쓰는 핀 9, 19, 21 중에 hi가 있음: 리본 케이블이 거꾸로면 GPIO에 5V가 들어감" >&2
        echo "   전원을 뽑고 케이블 방향(빨간 줄 = 1번 핀)을 확인. 괜찮은 걸 확인했으면 FORCE=1로 다시" >&2
        if [ "${FORCE:-0}" != 1 ]; then
            exit 1
        fi
    fi
    # 드라이버는 입력 모드가 아닌 핀을 거절함(-EBUSY). 팀 모듈이 없는데 출력이나 ALT로 남은 핀을 미리 알려 줌
    if command -v pinctrl >/dev/null && [ -z "$(loaded)" ]; then
        local p mode busy=""
        for p in ${OUT_PINS//,/ } ${BTN_PINS//,/ }; do
            mode="$(pinctrl get "$p" | awk '{print $2}')"
            if [ -n "$mode" ] && [ "$mode" != ip ]; then
                busy="$busy GPIO$p($mode)"
            fi
        done
        if [ -n "$busy" ]; then
            echo "!! 입력 모드가 아닌 프로젝트 핀:$busy" >&2
            echo "   이전 실습 드라이버나 다른 프로그램이 남긴 설정이라 insmod가 Device or resource busy로 실패함" >&2
            echo "   재부팅하거나, 다른 것이 안 쓰는 걸 확인한 뒤 pinctrl set <핀번호> ip 로 입력으로 돌림" >&2
            exit 1
        fi
    fi
}

need_unloaded() {   # 팀 check 스크립트는 직접 insmod하므로 이미 적재돼 있으면 실패함
    local l
    l="$(loaded | tr '\n' ' ')"
    if [ -n "$l" ]; then
        echo "!! 이미 적재된 모듈: $l(bash my-pi/pi_check.sh unload 후 다시)" >&2
        return 1
    fi
}

expected() {
    local line
    echo "   보여야 할 것:"
    for line in "$@"; do
        echo "   - $line"
    done
}

ask() {         # ask <항목> <다를 때 볼 곳>
    local ans
    if [ ! -t 0 ]; then
        record "$1" LOOK "터미널이 아니라 눈으로 확인한 결과를 못 받음"
        return
    fi
    read -r -p "   보여야 할 것과 같으면 Enter, 다르면 n > " ans
    if [ "$ans" = n ] || [ "$ans" = N ]; then
        record "$1" FAIL "확인할 곳: $2"
    else
        record "$1" PASS
    fi
}

run_team() {    # run_team <항목> <팀 스크립트> [인자...]: 실행하고 실패면 FAIL을 남기고 1
    local name="$1" script
    script="$(translate "$2")"
    shift 2
    echo "   실행: ${script#"$WORK"/} (경로: /home/pi/ -> $BASE/)"
    if ! bash "$script" "$@"; then
        record "$name" FAIL "스크립트 실패, 위 메시지 확인"
        return 1
    fi
}

check_integration() {
    echo
    echo "==== integration: 네 모듈을 함께 적재하고 장치 규칙을 자동 검사 (application_integration_check.sh)"
    need_unloaded || { record integration FAIL "모듈이 이미 적재됨"; return; }
    expected "자동 검사 뒤 약 2초: 도트 IN ▲, OUT1 ▼, OUT2 네모 테두리 / 7세그 세 개 모두 1 / 부저 0.5초" \
           "끝나면 전부 꺼짐, 마지막 줄에 PASS: real module ..."
    local script
    script="$(translate application/scripts/application_integration_check.sh)"
    if ! sudo env MODULE_DIR="$BASE/driver" bash "$script"; then
        record integration FAIL "자동 검사 실패, 위 AssertionError나 insmod 메시지 확인"
        return
    fi
    ask integration "그림이 다른 매트릭스에 나오면 판 사이 노랑 선 순서, 숫자나 소리가 없으면 그 부품 점검을 따로"
}

check_buzzer() {
    echo
    echo "==== buzzer: GPIO22 -> 1kΩ -> NPN 베이스 (buzzer_check.sh)"
    need_unloaded || { record buzzer FAIL "모듈이 이미 적재됨"; return; }
    expected "삐 소리 한 번 (0.5초), 그다음 조용함"
    run_team buzzer buzzer/scripts/buzzer_check.sh || return
    ask buzzer "NPN 다리 순서 (E, B, C는 모델마다 다름), 베이스 1kΩ, 부저 + 가 3V3인지, 안 멈추면 컬렉터와 이미터"
}

check_7seg() {
    echo
    echo "==== 7-segment: DS 17, SH 27, ST 18, 칩 U1 -> U2 -> U3 (7-segment_check.sh)"
    need_unloaded || { record 7-segment FAIL "모듈이 이미 적재됨"; return; }
    expected "적재하자마자 세 개 모두 1" "1 (2초) -> 2 (2초) -> 1 (2초) -> 전부 꺼짐" \
           "세 개가 늘 같은 숫자 (드라이버가 같은 값을 세 칩에 밂)"
    run_team 7-segment 7-segment/scripts/7-segment_check.sh || return
    ask 7-segment "꺼진 칸은 칩 출력 -> 1kΩ -> 세그먼트 핀, 하나가 통째로 꺼지면 그 판의 칩 전원, COM -> GND, 판 사이 노랑 선"
}

check_dot() {
    echo
    echo "==== dot-matrix: DS 23, SH 24, ST 25, 칩 U4 ~ U9 (dot-matrix_check.sh)"
    need_unloaded || { record dot-matrix FAIL "모듈이 이미 적재됨"; return; }
    expected "세 개 모두 ▲ (2초)" "세 개 모두 ▼ (2초)" "IN ▲, OUT1 ▼, OUT2 네모 테두리 (2초)" "전부 꺼짐"
    run_team dot-matrix dot-matrix/scripts/dot-matrix_check.sh || return
    ask dot-matrix "다른 매트릭스에 나오면 판 사이 노랑 선 (열 칩 9번 -> 다음 행 칩 14번), 좌우가 뒤집히면 C1~C8 순서, 위아래면 R1~R8 순서, 가로줄이 빠지면 갈색 선, 세로줄이 빠지면 보라 선"
}

check_button() {
    echo
    echo "==== button: 실제 입력 모드, 5 ms 폴링 (button_check.sh)"
    need_unloaded || { record button FAIL "모듈이 이미 적재됨"; return; }
    expected "아래 순서로 하나씩 눌렀다 떼면 누를 때마다 그 번호가 한 줄씩 나옴, 6번째에서 끝 (Ctrl+C로 중단)" \
           "1 IN 1층 (GPIO5), 2 IN 2층 (GPIO6), 3 열림 (GPIO12), 4 닫힘 (GPIO16), 5 OUT1 ▲ (GPIO13), 6 OUT2 ▼ (GPIO26)"
    local script got
    script="$(translate button/scripts/button_check.sh)"
    echo "   실행: button_check.sh (경로: /home/pi/ -> $BASE/)"
    bash "$script" | tee "$WORK/button.out"
    if [ "${PIPESTATUS[0]}" != 0 ]; then
        record button FAIL "스크립트 실패 또는 중단"
        return
    fi
    got="$(grep -E '^[[:space:]]*[0-9]+[[:space:]]*$' "$WORK/button.out" | tr -d ' ' | tr '\n' ' ')"
    got="${got% }"
    if [ "$got" = "1 2 3 4 5 6" ]; then
        record button PASS "1 2 3 4 5 6"
    else
        record button FAIL "받은 순서 ${got:-없음}: 번호가 다르면 그 버튼의 흰색 선이 다른 GPIO 줄에, 한 번에 둘 이상 나오면 떨림"
    fi
}

check_app() {
    echo
    echo "==== app: 네 모듈 적재 후 엘리베이터 앱 (application_check.sh)"
    expected "시작: 7세그 1, 문 닫힘" "버튼대로 운행 (이동 3초, 문 열림과 닫힘 각 1초, 열림 유지 3초, 도착 부저 0.5초)" \
           "끝낼 때 Ctrl+C, 그러면 화면과 부저가 꺼지고 스크립트가 모듈을 제거"
    run_team app application/scripts/application_check.sh "$@" || return
    ask app "앞의 부품 점검에서 FAIL이 난 곳부터"
}

summary() {
    local r fail=0
    echo
    echo "==== 결과"
    for r in "${RESULTS[@]}"; do
        echo "  $r"
        case "$r" in FAIL*) fail=1 ;; esac
    done
    echo "  LOOK = 눈과 귀로 볼 항목인데 터미널이 아니라 답을 못 받음"
    return "$fail"
}

what="${1:-}"
if [ $# -gt 0 ]; then
    shift
fi
case "$what" in
    pins)
        echo "== 버튼 ($BTN_PINS): 실제 입력 모드면 ip, 안 누르면 hi"
        pins "$BTN_PINS"
        echo "== 출력 ($OUT_PINS): 모듈이 적재돼 있으면 op"
        pins "$OUT_PINS"
        echo "== 안 쓰는 핀 ($SPARE_PINS): lo여야 함"
        pins "$SPARE_PINS"
        echo "== 적재된 팀 모듈: $(loaded | tr '\n' ' ')"
        exit 0 ;;
    unload)
        for n in 7_segment dot_matrix button buzzer; do
            if loaded | grep -qx "$n"; then
                sudo rmmod "$n" && echo "rmmod $n"
            fi
        done
        echo "남은 팀 모듈: $(loaded | tr '\n' ' ')"
        exit 0 ;;
    integration|buzzer|7-segment|dot-matrix|button|app|all) ;;
    -h|--help|help) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
esac

echo "== $(date '+%F %T') / $(uname -r) / 결과물 $BASE"
preflight
case "$what" in
    integration) check_integration ;;
    buzzer) check_buzzer ;;
    7-segment) check_7seg ;;
    dot-matrix) check_dot ;;
    button) check_button ;;
    app) check_app "$@" ;;
    all)
        check_integration
        check_buzzer
        check_7seg
        check_dot
        check_button
        if [ -t 0 ]; then
            read -r -p "   앱도 실행할까요? Enter = 실행, s = 건너뜀 > " ans
        else
            ans=s
        fi
        if [ "$ans" = s ] || [ "$ans" = S ]; then
            record app SKIP "건너뜀"
        else
            check_app "$@"
        fi
        ;;
esac
summary
