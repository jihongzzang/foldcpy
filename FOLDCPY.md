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

각 칸은 `가로x세로/밀도(dpi)`이고, 화면의 기본 방향 기준입니다. 굵게 표시한 밀도만
공개된 근거가 있고, 나머지 밀도는 추정입니다. 어느 값도 우리가 실기기에서 직접
확인한 것은 아닙니다.

| id | 기종 | 메인(펼침) | 커버(접힘) | 창 제목 표시 |
|---|---|---|---|---|
| `fold8-ultra` | Galaxy Z Fold8 Ultra | 2256x2504/**420** | 1080x2520/420 | 추정 |
| `fold8` | Galaxy Z Fold8 | 2448x1848/**420** | 1248x1972/420 | 추정 |
| `fold7` | Galaxy Z Fold7 | 1968x2184/**420** | 1080x2520/**420** | 확인 |
| `fold6` | Galaxy Z Fold6 | 1856x2160/**420** | 968x2376/420 | 추정 |
| `fold5` | Galaxy Z Fold5 | 1812x2176/**420** | 904x2316/**420** | 확인 |
| `fold4` | Galaxy Z Fold4 | 1812x2176/**420** | 904x2316/**420** | 확인 |
| `fold3` | Galaxy Z Fold3 | 1768x2208/**420** | 832x2268/**420** | 확인 |
| `fold2` | Galaxy Z Fold2 | 1768x2208/**480** | 960x2658/**480** | 확인 |
| `fold1` | Galaxy Fold | 1536x2152/420 | 720x1680/360 | 추정 |

메인과 커버 밀도에 모두 근거가 있는 기종만 "확인"으로 표시합니다. 하나라도
추정이면 창 제목에 `(estimated)`가 붙습니다.

근거:

- Firebase Test Lab 기기 목록(구글이 운영하는 실기기 테스트 랩의 기기 정의):
  Fold8 2448x1848/420(가로가 긴 방향이 기본 방향), Fold6 1856x2160/420,
  Fold5·Fold4 1812x2176/420, Fold3 커버 832x2268/420.
- DeviceAtlas의 실제 트래픽 집계(2026년 5월): Fold7이 접힘 약 412x960, 펼침
  750x832 CSS px로 보고됨. 둘 다 DPR 2.625(420dpi)에 해당합니다.
- deviceinfo.app(Device Info 앱 사용자가 공유한 기기 값, 기종당 1~2건): Fold8 Ultra
  메인 2256x2504/420, Fold7 커버 1080x2520/420, Fold4 커버 904x2316/420. 표본이
  작고 화면 확대/축소를 바꾼 기기가 섞일 수 있습니다.
- Chrome DevTools 기기 목록: Fold5 펼침 690x829, 접힘 344x882, DPR 2.625.
- Fold3 메인: 기본 최소 너비 673dp(= 420dpi)로 보도됨. Fold2는 589dp(= 480dpi).
- Fold2: 삼성 개발자 사이트의 Galaxy Z 테스트 문서. 커버 패널은 816x2260이지만
  이 문서는 커버 화면을 960x2658/480dpi(320x886dp)로 적고 있어 그 값을 넣었습니다.
- Fold8, Fold7 메인은 제3자가 Samsung Remote Test Lab 실기기에서 읽었다고 공개한
  값(933x704dp, 750x832dp)과도 일치합니다.

확인되지 않은 값:

- Fold8 Ultra의 커버 밀도와 메인 화면의 기본 방향. 메인 밀도는 사용자 공유 2건이
  전부입니다. 해상도는 스펙표 값입니다.
- Fold8, Fold6의 커버 밀도. 420으로 넣어 두었습니다. Fold6 커버는 사용자 공유
  1건이 496으로 나와 있는데, 화면 확대/축소를 바꾼 기기로 보고 채택하지 않았습니다.
  Chrome DevTools의 Fold6 값(412x968, 744x860)은 패널 해상도와 맞지 않아 쓰지
  않았습니다.
- Fold3 메인은 사용자 공유 1건이 480으로 나와 있어 673dp 보도와 다릅니다.
- Galaxy Fold(1세대): 메인 420은 출시 전 삼성 개발자 스펙(585dp) 기준이고 Chrome
  DevTools는 480(512dp)으로 적고 있습니다. 커버는 패널 720x1680에 너비 320dp를
  가정한 값(360dpi)이며, Chrome DevTools는 280dp로 적고 있습니다.

앱 레이아웃은 dp 기준으로 정해지므로, 밀도가 실기기와 다르면 레이아웃도
달라집니다. 실기기(또는 Samsung Remote Test Lab)에서 펼친 상태와 접은 상태 각각
아래 값을 확인해 프리셋 파일에 넣으면 정확해집니다. 화면 확대/축소 설정은
기본값이어야 합니다.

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
