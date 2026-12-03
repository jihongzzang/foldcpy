# 이어서 작업하기

2026-12-04 기준 상태 정리. 다른 컴퓨터에서 이 레포를 받아 바로 이어서 일할 수
있도록 지금까지의 결정, 현재 상태, 남은 일을 적는다.

- 제품 설명과 사용법: [FOLDCPY.md](FOLDCPY.md)
- 에이전트 운영 규칙: [AGENTS.md](AGENTS.md), [CLAUDE.md](CLAUDE.md), `.claude/agents/`

## 새 컴퓨터에서 시작하기

```bash
git clone https://github.com/jihongzzang/foldcpy.git
cd foldcpy
git remote add upstream https://github.com/Genymobile/scrcpy.git

macos/setup.sh                     # 필요한 도구 확인·설치, 테스트용 에뮬레이터 생성

export ANDROID_HOME=~/Library/Android/sdk
meson setup x --buildtype=debug    # 처음 한 번
ninja -Cx                          # 엔진(디버그) 빌드
macos/make-app.sh                  # dist/Foldcpy.app 생성
open dist/Foldcpy.app
```

`macos/setup.sh`가 확인하는 것: Homebrew 패키지(scrcpy, meson, ninja, pkg-config,
adb), Xcode(Swift), JDK, Android SDK, 테스트용 AVD `foldcpy_test`. Xcode, JDK,
Android SDK는 스크립트가 설치하지 않으므로 없다고 나오면 직접 설치한다.

Claude Code로 이어서 작업할 때는 레포 폴더에서 Claude Code를 열면 된다.
`CLAUDE.md`가 자동으로 읽히고, Claude가 지휘자로서 `.claude/agents/`의 역할별
에이전트(engine, mac-app, device-data, qa)에게 일을 나눠 맡긴다.

## 무엇을 만들었나

갤럭시 Z 폴드 실기기 없이, 일반 안드로이드 기기나 에뮬레이터에 폴드와 같은
해상도·밀도의 가상 디스플레이를 만들어 앱이 폴드 화면에서 어떻게 보이는지
Mac에서 확인하는 도구.

| 부분 | 위치 | 설명 |
|---|---|---|
| 엔진 | `app/`(C), `server/`(Java) | scrcpy 5.0.1 개조. `--fold`로 폴드 화면을 재현하고, `--fold-control`로 표준입출력 제어를 받는다 |
| Mac 앱 | `macos/FoldcpyApp/` | SwiftUI. 엔진을 자식 프로세스로 띄워 조종한다 |
| 아이콘 | `macos/icon/` | 무채색 접힌 두 면 마크. `make-icns.sh`로 다시 만든다 |
| 기종 프리셋 | `app/src/fold.c` | Fold 1세대부터 Fold8, Fold8 Ultra까지 9종 |

앱에서 할 수 있는 것:

- 연결된 기기 선택, 기기가 없으면 에뮬레이터 켜기
- 폴드 기종 선택, 접힘/펼침 전환, dp와 밀도를 직접 지정
- 현재 화면의 px, dp, 밀도, Window Size Class 표시
- 현재 화면 캡처, 모든 기종을 접힘·펼침으로 돌며 18장 캡처해 같은 배율로 비교
- APK 설치, Logcat과 엔진 로그 보기
- 검색줄, 하단 액션 바, 단축키, ⌘K 동작 목록

## 정해진 것

사용자가 결정한 사항이다. 다시 묻지 않는다.

- **대상 기종**: Galaxy Z Fold 계열만. Flip과 TriFold는 넣지 않는다.
- **Figma 연동**: 만들지 않는다.
- **레포**: 비공개. 여러 컴퓨터에서 쓰므로 에이전트 지침까지 GitHub에서 관리한다.
- **일하는 방식**: Claude는 지휘만 하고 구현은 역할별 에이전트에게 맡긴다.
- **앱 디자인**: Raycast 같은 느낌. 다크 고정, 반투명 창, 키보드 우선.
- **아이콘**: 그레이·화이트·블랙의 접힌 두 면 마크로 확정. 로고 작업은 Codex에게 맡긴다.
- **확인 안 된 밀도 값**: 420 추정값으로 둔다(아래 "추정으로 둔 값").

## 현재 상태

- 엔진, 앱, 문서, 아이콘이 모두 `foldcpy` 브랜치에 푸시되어 있다.
- 빌드와 단위 테스트는 통과한다(`ninja -Cx`, `meson test -Cx`,
  `./gradlew :server:testDebugUnitTest`, `swift build`).
- 검증은 에뮬레이터(Android 15)에서만 했다.

### 검증 이력

1. QA 1차(UI 개편 전): 핵심 흐름 통과, 결함 12건 보고.
2. engine 에이전트가 엔진 결함 수정. 에뮬레이터에서 확인.
3. mac-app 에이전트가 앱 결함 수정과 UI 개편. 에뮬레이터에서 확인.
4. **QA 재검증은 아직 하지 않았다.** UI를 전부 다시 만들었으므로 필요하다.

## 남은 일

우선순위 순.

1. **실제 갤럭시에서 실행해 보기.** 한 번도 해 보지 않았다. 확인할 것:
   - One UI에서 가상 디스플레이가 어떻게 뜨는지(런처, 태스크바)
   - 캡처가 프리셋 해상도 그대로 나오는지(하드웨어 인코더)
   - 회사 앱이 가상 디스플레이에서 정상 실행되는지
2. **QA 재검증.** UI 개편 후의 앱 전체. 특히 다음은 아직 누구도 눌러 보지 않았다.
   - APK 끌어다 놓기, APK 설치 버튼(개편 후)
   - "에뮬레이터 켜기" 버튼의 실제 동작
   - 한글 검색어 입력(예: "폴드7")
   - 폰 화면 창을 손으로 크기 조절하거나 전체화면으로 둔 상태에서의 전환
   - 엔진의 `app-failed` 알림
3. **눈으로 확인할 것.** 자동 스냅샷에 담기지 않아 확인되지 않았다.
   - 반투명 창이 밝은 바탕화면 위에서 읽기 좋은지
   - Dock과 Finder에 아이콘이 제대로 보이는지
4. **앱 강조색.** 선택 행과 시작 버튼이 보라-파랑 계열이다. 아이콘을 무채색으로
   바꾸기 전에 만든 것이라 서로 톤이 다르다. 무채색으로 맞출지 정해야 한다.
5. **impeccable로 UX 개선.** 사용자가 원했으나 설치되어 있지 않아 못 했다.
   플러그인이 세션 시작·파일 수정·응답 종료 때마다 스크립트를 자동 실행하는 훅을
   포함하므로 사용자가 직접 설치해야 한다.
   ```
   /plugin marketplace add pbakaus/impeccable
   /plugin install impeccable@impeccable
   ```
   웹 프론트엔드용 도구라 SwiftUI 앱에는 일반 원칙만 적용될 수 있다.
6. **다른 Mac에서의 배포.** 앱 번들은 Homebrew 라이브러리(SDL3, FFmpeg, libusb)에
   연결되어 있어, 쓰는 Mac마다 `brew install scrcpy android-platform-tools`가
   필요하다. 라이브러리를 번들에 넣는 작업은 하지 않았다.

## 추정으로 둔 값

밀도(dpi)는 삼성이 공개하지 않는 값이라 실기기에서 읽은 자료만 근거가 된다.
값별 출처는 `FOLDCPY.md`의 기종 목록에 있다.

| 기종 | 메인(펼침) | 커버(접힘) |
|---|---|---|
| Fold8 Ultra | 420, 근거 약함(공유 값 2건). 기본 방향 미확인 | 420 추정 |
| Fold8 | 420 확인 | 420 추정 |
| Fold7 | 420 확인 | 420 확인 |
| Fold6 | 420 확인 | 420 추정(496이라는 공유 값 1건 있음, 채택 안 함) |
| Fold5, Fold4, Fold3 | 420 확인 | 420 확인(Fold4 커버는 근거 약함) |
| Fold2 | 480 확인 | 960x2658/480 (삼성 개발자 문서) |
| Fold1 | 420 추정 | 720x1680/360 추정 |

실기기나 Samsung Remote Test Lab에서 펼쳤을 때와 접었을 때 각각 아래 값을 읽으면
확정된다. 읽은 값은 `~/.config/foldcpy/presets.conf`에 넣거나 `app/src/fold.c`를
고친다.

```bash
adb shell wm size
adb shell wm density
```

## 알려진 한계

- **재현하는 것은 화면 크기·비율·밀도뿐이다.** 힌지 각도, 테이블탑 모드,
  `FoldingFeature`, One UI의 폴드 전용 동작은 재현되지 않는다.
- **인코더가 못 다루는 화면은 영상만 줄어든다.** 에뮬레이터의 소프트웨어
  인코더는 Fold2 커버(960x2658)를 처리하지 못해 캡처가 738x2048로 나온다. 화면
  배치는 정확하고, 앱은 그 카드에 "영상 축소됨"을 표시한다. 실제 기기의 하드웨어
  인코더에서는 원본 크기로 나올 가능성이 높지만 확인되지 않았다.
- **모든 기종 캡처는 약 1분 걸린다.** 화면이 바뀐 뒤 앱이 다시 그려지고
  스크롤바가 사라질 때까지 화면당 3초쯤 기다리기 때문이다.
- **아이콘 스크립트.** `macos/icon/make-icns.sh`는 투명 배경을 유지하려고
  Swift(AppKit) 렌더링만 쓴다. 다른 Mac에서 같은 결과가 나오는지는 확인하지 않았다.

## 이 Mac에만 있는 것

레포에 없고 처음 작업한 Mac에만 남아 있는 것. 다른 컴퓨터에서는 필요 없다.

- 검증 중 찍힌 캡처: `~/Pictures/Foldcpy/`
- 앱 설정(패키지 이름 `com.android.settings`, 창 위치): UserDefaults의
  `local.foldcpy`와 `Foldcpy`
- 에뮬레이터 AVD `foldcpy_test` (`macos/setup.sh`가 새 컴퓨터에서 다시 만든다)
