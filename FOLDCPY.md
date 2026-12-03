# foldcpy

갤럭시 Z 폴드 실기기 없이, 가지고 있는 안드로이드 폰 한 대로 폴드 화면에서
앱이 어떻게 보이는지 Mac에서 확인하는 도구입니다. [scrcpy] 5.0.1을 개조한
버전입니다.

[scrcpy]: https://github.com/Genymobile/scrcpy

폰 안에 폴드와 같은 해상도·밀도의 가상 디스플레이를 만들고 그 화면을 Mac 창에
띄웁니다. 실행 중에 접힘(커버 화면)과 펼침(메인 화면)을 오가거나 다른 폴드
기종으로 바꿀 수 있고, 그때마다 앱은 실제 폴드를 접고 펼 때처럼 화면 크기
변경(configuration change)을 받습니다.

## 준비

```bash
brew install scrcpy android-platform-tools meson ninja
```

- `scrcpy` 설치는 SDL3, FFmpeg, libusb 같은 의존 라이브러리를 받기 위한 것입니다.
- 서버(폰에 올라가는 부분)를 빌드하려면 JDK와 Android SDK가 필요합니다.
  `ANDROID_HOME`을 SDK 경로로 지정합니다.
- 폰은 Android 11 이상을 권장하며, 개발자 옵션에서 USB 디버깅을 켜야 합니다.

## 빌드와 실행

```bash
export ANDROID_HOME=~/Library/Android/sdk
meson setup x --buildtype=debug
ninja -Cx

./run x --fold                 # 기본 기종(fold8), 펼친 상태로 시작
./run x --fold=fold7           # 기종 지정
./run x --fold=fold6 --fold-cover   # 접힌 상태(커버 화면)로 시작
./run x --fold=fold8 --start-app=com.example.app   # 앱을 바로 실행
./run x --fold=list            # 기종 목록
```

더블클릭으로 쓰는 Mac 앱은 다음으로 만듭니다.

```bash
macos/make-app.sh      # dist/Foldcpy.app 생성
```

앱을 열면 기종을 고르는 창이 뜨고, 고르면 바로 시작합니다. 로그는
`~/Library/Logs/foldcpy.log`에 쌓입니다.

## 단축키

`MOD`는 왼쪽 Option 또는 왼쪽 Cmd입니다.

| 동작 | 키 |
|---|---|
| 접기 / 펼치기 | `MOD`+`u` |
| 이전 / 다음 기종 | `MOD`+`[` / `MOD`+`]` |
| 화면 회전 | `MOD`+`r` |
| 종료 | `MOD`+`q` |

창 제목에 현재 기종, 상태, 픽셀 해상도, dp 크기, 밀도가 표시됩니다.
나머지 단축키는 scrcpy와 같습니다([doc/shortcuts.md](doc/shortcuts.md)).

## 기종 목록

| id | 기종 | 메인(펼침) | 커버(접힘) | 밀도 값 |
|---|---|---|---|---|
| `fold8-ultra` | Galaxy Z Fold8 Ultra | 2256x2504 | 1080x2520 | 추정 |
| `fold8` | Galaxy Z Fold8 | 2448x1848 | 1248x1972 | 추정 |
| `fold7` | Galaxy Z Fold7 | 1968x2184 | 1080x2520 | 추정 |
| `fold6` | Galaxy Z Fold6 | 1856x2160 | 968x2376 | 추정 |
| `fold5` | Galaxy Z Fold5 | 1812x2176 | 904x2316 | 420 |
| `fold4` | Galaxy Z Fold4 | 1812x2176 | 904x2316 | 420 |
| `fold3` | Galaxy Z Fold3 | 1768x2208 | 832x2268 | 420 |
| `fold2` | Galaxy Z Fold2 | 1768x2208 | 816x2260 | 추정 |
| `fold1` | Galaxy Fold | 1536x2152 | 840x1960 | 추정 |

해상도는 공개 스펙표 기준입니다. 다음 값은 확인되지 않았습니다.

- "추정"으로 표시한 기종의 밀도(dpi). 420으로 넣어 두었습니다. 앱 레이아웃은
  dp 기준으로 정해지므로, 밀도가 실기기와 다르면 레이아웃도 달라집니다.
- Fold8 Ultra의 커버 해상도. Fold7과 같은 값으로 넣어 두었습니다.
- Fold8 메인 화면의 기본 방향. 가로가 긴 화면(2448x1848)으로 넣어 두었습니다.

실기기(또는 Samsung Remote Test Lab)에서 화면별로 아래 값을 확인해 프리셋
파일에 넣으면 정확해집니다.

```bash
adb shell wm size
adb shell wm density
```

## 프리셋 추가·수정

`~/.config/foldcpy/presets.conf`가 있으면 자동으로 읽습니다. 같은 id는 내장
값을 덮어쓰고, 새 id는 목록에 추가됩니다. 새 폴드가 나오면 재빌드 없이 한 줄만
추가하면 됩니다. 다른 파일을 쓰려면 `--fold-presets=파일` 또는 환경 변수
`FOLDCPY_PRESETS`를 씁니다.

```
# id | 표시 이름 | 메인 가로x세로/dpi | 커버 가로x세로/dpi
fold7  | Galaxy Z Fold7 | 1968x2184/420 | 1080x2520/420
fold9  | Galaxy Z Fold9 | 2448x1848/420 | 1248x1972/420
```

예시 파일: [macos/presets.example.conf](macos/presets.example.conf)

## 재현되지 않는 것

화면 크기·비율·밀도만 재현합니다. 다음은 이 도구로 확인할 수 없습니다.

- 힌지 각도, 테이블탑(플렉스) 모드. Jetpack WindowManager의 `FoldingFeature`가
  전달되지 않습니다.
- One UI의 폴드 전용 동작(태스크바, 커버 화면 앱 이어서 쓰기 설정, 멀티 윈도우
  정책 등).
- 화면 가운데 접힘 자국과 카메라 홀 위치.

이런 항목은 폴더블 에뮬레이터나 Samsung Remote Test Lab으로 확인해야 합니다.

## scrcpy에서 바꾼 부분

- `app/src/fold.c`, `fold.h`: 기종 프리셋과 프리셋 파일 읽기.
- `--fold`, `--fold-cover`, `--fold-presets` 옵션과 단축키(`cli.c`,
  `input_manager.c`, `screen.c`).
- `RESIZE_DISPLAY` 제어 메시지에 dpi 필드 추가(클라이언트와 서버 양쪽). 그래서
  이 클라이언트는 함께 빌드한 서버와만 호환됩니다.
- 서버의 `fold_display` 모드(`NewDisplayCapture.java`): 가상 디스플레이를
  인코더 제약에 맞춰 줄이지 않고 정확한 크기로 만들며, 실행 중 크기와 밀도를
  바꿉니다. 영상만 필요할 때 축소합니다.

upstream 변경을 가져올 때:

```bash
git fetch upstream
git merge upstream/master
```
