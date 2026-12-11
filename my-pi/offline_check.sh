#!/bin/bash
# Pi 없이 Mac에서 확인 (Docker Desktop 필요): arm64 Debian 컨테이너 안에서
#   1. 커널 모듈 4개를 커널 헤더 두 버전(trixie 6.12, 백포트 최신)으로 빌드 (팀 build 스크립트 그대로) + W=1 경고
#   2. my-pi/pi_build.sh 흐름 (Pi에서 할 빌드와 같은 과정)
#   3. application 모의 운행 (--mock) 시나리오
#   4. 저장소의 모든 셸 스크립트 문법 (bash -n)
#   5. 과제 규칙 및 가짜 레지스터를 사용한 MMIO 동작 확인
#   6. Pi 점검 스크립트의 GPIO 보조 진단 확인
# 실행: bash my-pi/offline_check.sh   (처음 한 번은 빌드 이미지를 만드느라 몇 분 걸림)
# 화면 내용은 my-pi/logs/<날짜>-offline.log에도 남음
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
IMAGE="${IMAGE:-irnchk-modules-build:trixie}"

if ! docker info >/dev/null 2>&1; then
    echo "Docker가 꺼져 있음: open -a Docker 로 켜고 1분쯤 뒤 다시 실행" >&2
    exit 1
fi
if ! docker image inspect "$IMAGE" >/dev/null 2>&1; then
    echo "== 빌드 이미지 만들기 (처음 한 번): $IMAGE"
    docker build --platform linux/arm64 -t "$IMAGE" - <<'EOF'
FROM debian:trixie
RUN echo "deb http://deb.debian.org/debian trixie-backports main" > /etc/apt/sources.list.d/backports.list \
 && apt-get update -qq \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq gcc make perl kmod file python3 linux-headers-arm64 >/dev/null \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq -t trixie-backports linux-headers-arm64 >/dev/null \
 && rm -rf /var/lib/apt/lists/*
EOF
fi

mkdir -p "$HERE/logs"
LOG="$HERE/logs/$(date +%Y%m%d-%H%M%S)-offline.log"
docker run --rm --platform linux/arm64 -v "$ROOT":/src:ro "$IMAGE" bash /src/my-pi/offline_inner.sh 2>&1 | tee "$LOG"
rc="${PIPESTATUS[0]}"
echo "== 기록 $LOG"
exit "$rc"
