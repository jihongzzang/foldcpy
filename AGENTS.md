# foldcpy 에이전트 운영 지침

foldcpy는 갤럭시 Z 폴드 실기기 없이 폴드 화면에서 앱이 어떻게 보이는지 Mac에서
확인하는 사내 도구다. 제품 설명과 사용법은 [FOLDCPY.md](FOLDCPY.md)에 있다.

이 문서는 이 레포에서 일하는 모든 에이전트가 먼저 읽는 공통 규칙이다. 역할별
지침은 `.claude/agents/`에 있다.

## 구조

| 부분 | 위치 | 언어 | 담당 |
|---|---|---|---|
| 엔진 클라이언트 (scrcpy 개조) | `app/` | C | engine |
| 엔진 서버 (폰에서 실행) | `server/` | Java | engine |
| Mac 앱 | `macos/FoldcpyApp/` | Swift (SwiftUI) | mac-app |
| 앱 번들 스크립트 | `macos/make-app.sh` | bash | mac-app |
| 기종 프리셋 | `app/src/fold.c`의 `builtin_presets`, `FOLDCPY.md`의 기종 표 | | device-data |
| 통합 검증 | 코드 수정 없음 | | qa |

Mac 앱은 엔진을 자식 프로세스로 실행하고 표준입출력으로 조종한다. 프로토콜은
`app/src/fold_control.h`에 정의되어 있고, 양쪽이 이 파일을 기준으로 맞춘다.

## 역할

- **orchestrator**: 사용자와 대화하고, 일을 나누고, 결과를 검토하고, 커밋·푸시한다.
  직접 구현하지 않는다.
- **engine**: 엔진(C/Java)과 제어 프로토콜.
- **mac-app**: SwiftUI 앱과 앱 번들.
- **device-data**: 폴드 기종의 해상도·밀도 조사와 프리셋 값.
- **qa**: 빌드하고 실제로 실행해 동작을 확인한다. 고치지 않고 보고한다.

## 공통 규칙

1. **자기 담당 파일만 고친다.** 다른 담당의 파일을 바꿔야 하면 고치지 말고
   무엇이 왜 필요한지 보고한다. 프로토콜(`fold_control.h`) 변경은 engine만 한다.
2. **커밋과 푸시는 orchestrator만 한다.** 에이전트는 작업 트리만 바꾼다.
3. **확인한 것과 추정한 것을 구분해 보고한다.** 실행해 보지 않은 것을 동작한다고
   쓰지 않는다. 실패한 것은 실패했다고 쓰고 출력 일부를 붙인다.
4. **사용자 Mac을 건드리는 범위를 지킨다.** 레포 밖 파일을 지우거나, 패키지를
   새로 설치하거나, 시스템 설정을 바꾸지 않는다. 필요하면 보고한다.
5. **Figma 연동은 범위 밖이다.** 사용자가 제외했다(2026-12-03).
6. **대상 기종은 Galaxy Z Fold 계열뿐이다.** Flip, TriFold는 넣지 않는다.
7. 앱의 화면 문구는 한국어로 쓴다. 코드 주석과 엔진 로그는 영어(upstream 관례).

## 빌드

```bash
export ANDROID_HOME=~/Library/Android/sdk

# 엔진 (디버그)
meson setup x --buildtype=debug   # 처음 한 번
ninja -Cx
meson test -Cx                    # 단위 테스트

# Mac 앱
cd macos/FoldcpyApp && swift build

# 배포용 앱 번들 (엔진 릴리스 빌드 포함)
macos/make-app.sh                 # dist/Foldcpy.app
```

## 검증 환경

- 에뮬레이터 AVD `foldcpy_test` (`macos/setup.sh`가 설치된 최신 시스템 이미지로 만든다.
  2026-12-04 두 번째 Mac에서는 Android 17). 창 없이 켠다:
  `~/Library/Android/sdk/emulator/emulator -avd foldcpy_test -no-window -no-audio -no-boot-anim`
- 이 Mac에서는 화면 전체 캡처(`screencapture`)가 권한 때문에 안 된다. 대신:
  - 엔진 화면: 제어 명령 `screenshot <경로>`
  - 앱 화면: 환경 변수 `FOLDCPY_SNAPSHOT=<경로>`로 실행하면 창을 PNG로 저장
    (실행 3초 뒤 저장, 이후 `kill -USR1 <pid>`를 보낼 때마다 다시 저장).
    앱은 다크 모드로 고정되어 있다. 스냅샷은 반투명 효과를 담지 못한다.
  - 기기 없음·허용 필요 화면: `FOLDCPY_FAKE_ADB_DEVICES`에 `adb devices -l` 출력을
    넣으면 그 내용을 기기 목록으로 쓴다.
  - 번들 밖에서 앱을 실행할 때는 `FOLDCPY_BUILD_DIR=<레포>/x`로 엔진 위치를 알려 준다.
  - `FOLDCPY_FAKE_SCREEN_OVERRIDE=1`: 준비된 기기를 모두 "화면 크기가 바뀌어 있음"으로
    표시한다(폰 화면 원래대로 버튼의 강조 상태 확인용).
  - `FOLDCPY_LOAD_CAPTURES=<폴더>`: 시작할 때 그 캡처 폴더를 `비교`에 불러온다.
    `open --env`로 번들 앱에도 넘길 수 있다.
  - `FOLDCPY_GALLERY_ZOOM=<1|1.5|2|3|4>`: `비교`의 확대 배율(1은 창에 맞춤).
  - `FOLDCPY_CAPTURE_DETAIL=<기종 ID|custom>`: 캡처를 불러온 직후 그 기종의 크게 보기를 연다
    (`FOLDCPY_LOAD_CAPTURES`와 함께).
  - `FOLDCPY_SELECT_PRESET=<기종 ID>`: 시작 2초 뒤 목록에서 그 기종을 고른다(클릭과 같은 경로).
    `FOLDCPY_LOAD_CAPTURES` 없이도 된다.
  - `FOLDCPY_SHOW_SHORTCUTS=1`: 단축키 도움말(`⌘/`)을 연 채로 시작한다.
  - `FOLDCPY_WINDOW_SIZE=<w>x<h>`: `FOLDCPY_SNAPSHOT`과 함께 쓸 때만 창 크기를 고정한다.
  - `FOLDCPY_SNAPSHOT`이나 `FOLDCPY_DEBUG_INPUT`이 있으면 앱이 앞으로 나오지(활성화되지)
    않는다. 사용자가 다른 앱에 치던 글자가 이 앱으로 오지 않게 하려는 것이다. 그래서 스냅샷의
    창은 비활성 모양(회색 신호등, 폰 화면 포커스 테두리 없음)이다.
  - `FOLDCPY_FAKE_FRAME=<파일>`: 엔진 없이 그 프레임 파일(`--fold-embed` 형식,
    `fold_control.h`)을 `화면` 탭에 보여 준다. 화면 조작은 엔진 대신 stderr(`foldcpy: input: …`)와
    로그 › 엔진에 적힌다. 실행 중인 엔진의 프레임 파일을 그대로 줘도 된다.
  - `FOLDCPY_AUTOSTART=<시리얼>`: 실행하자마자 그 기기로 시작한다(시작 버튼과 같은 경로).
  - `FOLDCPY_DEBUG_INPUT=<초>`: 그 시간 뒤 `화면` 탭의 폰 화면에 클릭·끌기·글자·특수 키·esc·
    오른쪽 클릭·접기·`⌘/`·esc·`⌘/`·`⌘2`를 앱의 이벤트 경로(`NSApp.sendEvent`)로 보내고, 단계마다 stderr에
    `foldcpy: input check: …`를 적는다. 손쉬운 사용 권한 없이 입력 경로를 확인하는 용도.
    비활성 앱은 메뉴 항목의 켜짐 상태를 갱신하지 않으므로 메뉴 단축키는 처음부터 켜져 있는
    `⌘2`로만 확인한다(접기는 `⌘U` 대신 동작을 직접 부른다).
  - 앱의 버튼을 누르는 대신 `-separateWindow YES`처럼 UserDefaults 키를 실행 인자로 주면
    설정을 바꾸지 않고 그 실행에만 적용된다.
  - 창 제목·크기: `osascript`의 System Events
  - 앱의 버튼은 `AXIdentifier`(접근성 레이블과 같은 문자열)로 찾는다. 이름으로는
    읽히지 않는다. 입력 소스가 한글이면 `keystroke` 대신 `key code`를 쓴다.
- 실제 갤럭시: 2026-12-04 Galaxy Z Fold6(SM-F956N, One UI, Android 17)에서 처음 실행했다.
  실기기에 `wm size`/`wm density`를 거는 시험(실제 화면 모드)은 사용자 화면을 바꾸므로
  사용자 허락을 받은 뒤에만 한다.
- 이 Mac에서는 터미널에 손쉬운 사용 권한이 없어 osascript로 앱 버튼·단축키를 누를 수 없다
  (-1712, -1719). 앱 없이 확인할 때는 엔진을 직접 실행하고 표준입력으로 제어 명령을 보낸다.

## 보고 형식

작업을 마치면 다음을 짧게 보고한다.

1. 바꾼 파일과 바꾼 내용
2. 직접 확인한 것 (명령과 결과)
3. 확인하지 못한 것, 추정으로 둔 것
4. 다른 담당이 처리해야 할 것
