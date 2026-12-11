# my-pi 기본 설정. Mac과 Pi의 스크립트가 같이 읽음
# 값을 바꾸려면 이 파일 대신 같은 폴더에 config.local.sh를 만들어 같은 변수를 다시 적음 (git에 안 올라감)

# Mac에서 쓰는 값
PI_HOST="${PI_HOST:-a202402021}"   # ssh 대상: ~/.ssh/config의 Host 별칭 또는 user@주소
PI_REPO="${PI_REPO:-Modules}"      # Pi에서 저장소 복사본을 둘 폴더 (홈 기준 상대 경로)
PI_KDIR="${PI_KDIR:-}"             # Pi의 커널 빌드 폴더, 비우면 /lib/modules/$(uname -r)/build

# Pi에서 쓰는 값
PI_BASE="${PI_BASE:-}"             # 팀 스크립트의 /home/pi 자리, 비우면 Pi의 ~/knu-emb
