# my-pi: 내 Pi에서 팀 저장소 테스트하기

팀 저장소 [KNU-EMB/Modules](https://github.com/KNU-EMB/Modules)를 포크한 이 저장소에만 있는 실행 도구입니다. 팀 파일은 하나도 고치지 않고, 팀의 build 스크립트와 check 스크립트를 내 환경에 맞춰 그대로 부릅니다.

## 팀 환경과 내 환경의 차이

| 항목 | 팀 스크립트 | my-pi |
|---|---|---|
| 빌드 | 빌드 PC에서 `~/linux` + `envsetup`으로 크로스 컴파일 | Pi에서 직접 빌드 (`/lib/modules/$(uname -r)/build`) |
| Pi 접속 | `pi@192.168.200.100` | ssh 별칭 `a202402021` (Tailscale) |
| 결과물 위치 | `/home/pi/driver/`, `/home/pi/application/elevator` | `~/knu-emb/driver/`, `~/knu-emb/application/elevator` |
| 보내는 방법 | 모듈마다 `scp` | 저장소 전체를 Pi의 `~/Modules`로 한 번에 복사 |
| check 스크립트 | `/home/pi/...` 경로 고정 | 실행할 때 사본을 만들어 `/home/pi/`만 `~/knu-emb/`로 바꿔 실행 |

## 처음 한 번 준비

- Mac에서 `ssh a202402021`이 비밀번호 없이 되는지 확인합니다. 안 되면 `ssh-copy-id -i ~/.ssh/id_ed25519_rpi.pub a202402021`.
- Pi에는 지금 커널의 빌드 폴더(`ls /lib/modules/$(uname -r)/build`), `gcc`, `make`, 자동 검사용 `python3`가 있어야 합니다.
- 주소나 폴더가 다르면 `my-pi/config.local.sh`를 만들어 바꿀 값만 적습니다. 이 파일은 git에 올라가지 않습니다.

```sh
# my-pi/config.local.sh 예
PI_HOST=a202402021        # ssh 별칭 또는 user@주소
PI_REPO=Modules           # Pi에서 저장소 복사본을 둘 폴더 (홈 기준)
PI_BASE=                  # 팀 스크립트의 /home/pi 자리, 비우면 ~/knu-emb
PI_KDIR=                  # 커널 빌드 폴더, 비우면 /lib/modules/$(uname -r)/build
```

## 쓰는 법

Mac 터미널에서 저장소 폴더로 가서 실행합니다. 매번 지금 작업 폴더의 파일(커밋 안 한 수정 포함, `.gitignore` 대상 제외)을 Pi로 복사하고, Pi에서 다시 빌드한 뒤 점검합니다.

```sh
bash my-pi/run.sh              # 복사, 빌드, 자동 통합 검사 (integration)
bash my-pi/run.sh dot-matrix   # 부품 하나: buzzer, button, dot-matrix, 7-segment
bash my-pi/run.sh app          # 엘리베이터 앱 (Ctrl+C로 끝)
bash my-pi/run.sh all          # integration, 부품 4개, 앱을 차례로 하고 결과 표
bash my-pi/run.sh build        # 복사와 빌드만
bash my-pi/run.sh pins         # 버튼, 출력, 안 쓰는 핀 상태와 적재된 모듈
bash my-pi/run.sh unload       # 남아 있는 팀 모듈 제거
bash my-pi/offline_check.sh    # Pi 없이 Mac에서 (Docker)
```

화면 내용은 `my-pi/logs/<날짜>-<항목>.log`에도 남습니다. Pi에 직접 들어가서 할 때는 다음처럼 합니다.

```sh
cd ~/Modules
bash my-pi/pi_build.sh
bash my-pi/pi_check.sh dot-matrix
```

Pi의 `~/Modules`는 복사할 때마다 지우고 새로 만듭니다. my-pi가 만든 폴더(`.my-pi-sync` 표시 파일이 있음)가 아니면 덮어쓰지 않고 멈춥니다. Pi에서 고친 내용은 남지 않으니 수정은 Mac에서 합니다.

## 점검마다 보여야 할 것

부품 점검은 보여야 할 것을 먼저 출력하고, 끝나면 같으면 Enter, 다르면 `n`을 받습니다. `n`이면 확인할 배선을 결과에 적습니다.

| 점검 | 팀 스크립트 | 보여야 할 것 |
|---|---|---|
| integration | `application_integration_check.sh` | 자동 판정(중복 open 거절, 버튼 FIFO와 poll, 잘못된 값 거절) 뒤 약 2초 동안 도트 IN ▲, OUT1 ▼, OUT2 네모 테두리, 7세그 세 개 모두 1, 부저 0.5초, 그다음 전부 꺼짐 |
| buzzer | `buzzer_check.sh` | 삐 소리 한 번 (0.5초) |
| 7-segment | `7-segment_check.sh` | 적재하자마자 세 개 모두 1, 그다음 1, 2, 1 (각 2초), 끝나면 꺼짐 |
| dot-matrix | `dot-matrix_check.sh` | 세 개 모두 ▲, 세 개 모두 ▼, IN ▲ + OUT1 ▼ + OUT2 네모 테두리 (각 2초), 끝나면 꺼짐 |
| button | `button_check.sh` | 1 IN 1층(GPIO5), 2 IN 2층(GPIO6), 3 열림(GPIO12), 4 닫힘(GPIO16), 5 OUT1 ▲(GPIO13), 6 OUT2 ▼(GPIO26) 순서로 누르면 번호가 한 줄씩 나옴. 1~6이 순서대로면 자동으로 PASS |
| app | `application_check.sh` | 7세그 1, 문 닫힘에서 시작, 버튼대로 운행 (이동 3초, 문 각 1초, 열림 유지 3초, 도착 부저 0.5초) |

전원 연결 전에 리본 케이블 방향과 1번 핀 표시를 직접 확인합니다. 부팅 후 스크립트는 미사용 GPIO 9, 19, 21을 보조로 확인합니다. HIGH가 나오거나 모든 핀의 LOW를 확인하지 못하면 모듈 적재를 중단합니다. 이 검사로 오배선이나 5V 인가 여부를 판별할 수는 없습니다. 배선과 핀 상태를 별도로 확인한 경우에만 `FORCE=1 bash my-pi/run.sh`로 재실행합니다.

## 결과 읽기

| 표시 | 의미 |
|---|---|
| PASS | 통과 |
| FAIL | 실패, 뒤에 확인할 곳 |
| LOOK | 눈과 귀로 볼 항목인데 터미널이 아니라서 답을 못 받음 |
| SKIP | 건너뜀 |

## Pi 없이 확인 (offline_check.sh)

Docker Desktop을 켠 뒤 실행합니다. 처음 한 번은 빌드 이미지(`irnchk-modules-build:trixie`)를 만드느라 1~2분 걸립니다.

1. 커널 모듈 4개를 커널 헤더 두 버전(Debian 6.12, 백포트 최신)으로 팀 build 스크립트 그대로 빌드하고 `W=1` 경고를 봅니다.
2. `pi_build.sh`를 Pi와 같은 순서로 돌려 모듈 4개와 `elevator`가 모이는지 봅니다.
3. 앱을 `--mock`으로 돌려 '2층 요청 후 1층 호출'은 층 표시가 1, 2, 1이고 도착 부저가 2번 이상인지, '2층 호출'은 1, 2인지, `q`로 끝나는지, 없는 옵션을 거절하는지 봅니다.
4. 저장소의 모든 셸 스크립트를 `bash -n`으로 확인합니다.
5. 네 드라이버가 직접 MMIO를 사용하는지 소스를 검사하고, 가짜 레지스터에서 공통 코드의 마스크, 풀업, 복원과 실패 처리를 시험합니다.
6. 가짜 `pinctrl`과 `raspi-gpio`로 GPIO 보조 진단이 HIGH 또는 읽기 실패에서 실제 적재 단계로 넘어가지 않는지 확인합니다.

## 팀 저장소 따라가기

```sh
git fetch upstream
git merge upstream/main
git push
```

이 브랜치는 팀 드라이버도 수정하므로, 같은 부분의 팀 변경을 가져오면 충돌을 검토해야 합니다. 팀이 check 스크립트의 `/home/pi` 경로 방식을 바꾸면 `pi_check.sh`가 경고를 출력합니다.

## 알아 둘 점

- **과제 규칙**: 네 드라이버는 BCM2711 레지스터를 직접 제어합니다. 핀 충돌을 피하기 위한 적재 조건은 [루트 README](../README.md#gpio-직접-제어)를 참고하세요.
- 7세그 드라이버는 같은 숫자를 세 칩에 모두 밀어서 세 개가 늘 같은 숫자를 보입니다.
- integration은 버튼을 가상 입력(`test_mode=1`)으로 적재합니다. 실제 버튼은 button 점검에서 따로 확인합니다.
- 장치마다 한 번에 한 프로그램만 열 수 있습니다. 앱과 점검을 동시에 돌리지 않습니다.
- `/proc/device-tree/model`이 Raspberry Pi 4가 아니면 드라이버가 적재되지 않습니다(`brcm,bcm2711`만 허용).
