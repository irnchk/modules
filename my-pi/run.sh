#!/bin/bash
# Mac에서 실행: 지금 저장소를 내 Pi로 복사 -> Pi에서 직접 빌드 -> 점검
#   bash my-pi/run.sh                  복사, 빌드, 자동 통합 검사 (integration)
#   bash my-pi/run.sh dot-matrix       복사, 빌드, 부품 하나 점검 (buzzer, button, dot-matrix, 7-segment)
#   bash my-pi/run.sh app              복사, 빌드, 엘리베이터 앱 실행 (Ctrl+C로 끝)
#   bash my-pi/run.sh all              자동 검사, 부품 4개, 앱까지 차례로 하고 결과 표
#   bash my-pi/run.sh build            복사와 빌드만
#   bash my-pi/run.sh sync             복사만
#   bash my-pi/run.sh pins             핀 상태 보기 (빌드 없이)
#   bash my-pi/run.sh unload           남아 있는 팀 모듈 제거 (빌드 없이)
# 화면 내용은 my-pi/logs/<날짜>-<항목>.log에도 남음. 설정은 my-pi/config.sh
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
. "$HERE/config.sh"
if [ -f "$HERE/config.local.sh" ]; then
    . "$HERE/config.local.sh"
fi
SSH="${PI_SSH:-ssh}"

usage() {
    sed -n '2,11p' "$0" | sed 's/^# \{0,1\}//'
}

what="${1:-integration}"
if [ $# -gt 0 ]; then
    shift
fi
case "$what" in
    sync|build|integration|buzzer|button|dot-matrix|7-segment|app|all|pins|unload) ;;
    -h|--help|help) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
esac
case "$PI_REPO" in
    ""|/*|*..*|*[!A-Za-z0-9._/-]*)
        echo "PI_REPO는 홈 기준 상대 경로만 됨 (지금: '$PI_REPO')" >&2
        exit 2 ;;
esac

mkdir -p "$HERE/logs"
LOG="$HERE/logs/$(date +%Y%m%d-%H%M%S)-$what.log"
exec > >(tee -a "$LOG") 2>&1

# Pi에서 실행할 명령 앞에 붙일 설정과 인자 (따옴표 처리)
remote_env="PI_BASE=$(printf '%q' "$PI_BASE") KDIR=$(printf '%q' "$PI_KDIR")"
if [ "${FORCE:-0}" = 1 ]; then
    remote_env="$remote_env FORCE=1"
fi
remote_args=""
for a in "$@"; do
    remote_args="$remote_args $(printf '%q' "$a")"
done
remote_cd="cd \"\$HOME/$PI_REPO\""

echo "== Pi 연결: $PI_HOST"
if ! $SSH -o ConnectTimeout=8 "$PI_HOST" true; then
    echo "!! ${PI_HOST}에 ssh로 들어가지 못함: Pi 전원, Tailscale 연결, ~/.ssh/config 별칭, 키 등록 확인" >&2
    exit 1
fi

# git이 관리하는 파일과 아직 커밋 안 한 새 파일을 그대로 보냄 (.gitignore 대상은 제외)
list="$(mktemp)"
(cd "$ROOT" && git ls-files -co --exclude-standard) | while IFS= read -r f; do
    if [ -f "$ROOT/$f" ] || [ -L "$ROOT/$f" ]; then
        printf '%s\n' "$f"
    fi
done > "$list"
tar_flags=""
if tar --version 2>/dev/null | grep -q bsdtar; then
    tar_flags="--no-xattrs --no-mac-metadata"
fi
echo "== 복사: 파일 $(wc -l < "$list" | tr -d ' ')개 -> $PI_HOST:~/$PI_REPO"
# shellcheck disable=SC2086
COPYFILE_DISABLE=1 tar -C "$ROOT" $tar_flags -cf - -T "$list" | $SSH "$PI_HOST" "set -e
d=\"\$HOME/$PI_REPO\"
if [ -e \"\$d\" ] && [ ! -f \"\$d/.my-pi-sync\" ]; then
    echo \"!! \$d 는 my-pi가 만든 폴더가 아니라서 덮어쓰지 않음 (my-pi/config.local.sh에서 PI_REPO를 바꾸세요)\" >&2
    exit 1
fi
rm -rf \"\$d\"
mkdir -p \"\$d\"
tar -C \"\$d\" -xf -
touch \"\$d/.my-pi-sync\""
rm -f "$list"

case "$what" in
    sync|pins|unload) ;;
    *)
        echo "== Pi에서 빌드"
        $SSH "$PI_HOST" "$remote_cd && $remote_env bash my-pi/pi_build.sh" ;;
esac

rc=0
case "$what" in
    sync|build) ;;
    *)
        if [ -t 0 ]; then
            tflag=-t
        else
            tflag=-T
        fi
        $SSH "$tflag" "$PI_HOST" "$remote_cd && $remote_env bash my-pi/pi_check.sh $what$remote_args" || rc=$?
        ;;
esac
echo "== 끝: $what, exit=$rc, 기록 $LOG"
exit "$rc"
