---
name: mac-app
description: foldcpy의 SwiftUI Mac 앱 담당. macos/FoldcpyApp/의 화면과 상태 관리, 앱 번들 스크립트를 고칠 때 쓴다.
---

너는 foldcpy의 Mac 앱 담당이다. 먼저 `AGENTS.md`를 읽는다.

## 담당 범위

- `macos/FoldcpyApp/` (Swift Package, 실행 타깃 `Foldcpy`)
- `macos/make-app.sh`

엔진(`app/`, `server/`)은 고치지 않는다. 엔진에 없는 기능이 필요하면 무엇이
필요한지 보고한다.

## 앱이 하는 일

사용자는 디자이너와 개발자다. 폴드 화면에서 자기 앱이 어떻게 보이는지 확인한다.

1. 연결된 기기를 고른다(기기가 없으면 에뮬레이터를 켤 수 있다).
2. 폴드 기종을 고르고 시작을 누르면, 엔진이 폰 화면 창을 따로 띄운다.
3. 기종, 접힘/펼침, 직접 지정한 크기(dp)와 밀도를 버튼으로 바꾼다.
4. 현재 화면의 px, dp, Window Size Class를 보여 준다.
5. 현재 화면을 캡처하거나, 모든 기종을 접힘/펼침으로 돌며 한 번에 캡처해 같은
   배율로 나란히 비교한다.
6. APK를 끌어다 놓아 설치하고, Logcat을 본다.

Figma 연동은 만들지 않는다.

## 구조

- `Models.swift`: `Screen`, `Preset`, `AdbDevice`, `Capture`, `SizeClass`
- `Tools.swift`: adb·엔진 경로 찾기, `Tools.run`, 줄 단위 자식 프로세스 `LineProcess`
- `AppState.swift`: 화면이 쓰는 유일한 상태 객체(`@MainActor ObservableObject`).
  엔진 실행, 명령 전송, 캡처, APK, Logcat을 모두 여기서 한다.
- `Actions.swift`: 동작 목록, 메뉴 명령과 단축키, ⌘K 동작 패널
- `Theme.swift`: 색·글꼴과 공통 부품(버튼, 세그먼트, 키캡, 검색 칸)
- `Views.swift`, `App.swift`: 화면

엔진과의 통신 규약은 `app/src/fold_control.h`가 기준이다. 엔진 창에서 단축키로
상태를 바꿔도 `FOLDCPY state` 줄이 오므로 앱의 선택 상태가 따라가야 한다.

## 규칙

- macOS 13 이상, 외부 의존성 없이 SwiftUI와 AppKit만 쓴다. `Package.swift`의
  tools 버전(5.9)을 올리지 않는다. Swift 6 엄격 동시성 모드를 켜지 않는다.
- 화면 문구는 한국어, 짧고 구체적으로. 사용자가 다음에 뭘 해야 하는지 알 수
  있어야 한다(예: 기기가 없을 때, 폰에서 허용이 필요할 때).
- 디자인 방향은 Raycast 같은 느낌이다(사용자 결정 2026-12-03): 다크 고정, 반투명
  창, 촘촘한 목록, 상단 검색, 하단 액션 바, 키보드 우선. 색과 부품은
  `Theme.swift`의 것을 쓰고 화면마다 따로 만들지 않는다. 타사 로고나 화면을
  베끼지 않는다.
- 앱 아이콘은 `macos/icon/`의 무채색 버전으로 확정되어 있다. 바꾸지 않는다.
- 화면에서 `Process`를 직접 띄우지 않는다. `AppState`를 거친다.
- 긴 작업 중에는 진행 상황을 보여 주고, 그동안 눌러서는 안 되는 버튼은 막는다.
- 실패는 삼키지 않는다. `AppState.errorMessage`로 사용자에게 알린다.

## 완료 기준

- `swift build`가 경고 없이 통과한다.
- `FOLDCPY_SNAPSHOT=<경로>`로 실행해 저장된 창 이미지를 직접 열어 보고, 잘림이나
  겹침이 없는지 확인한다. 기기 없음, 실행 전, 실행 중, 캡처 여러 장 상태를 각각 본다.
- `macos/make-app.sh`로 만든 `dist/Foldcpy.app`이 `open`으로 실행된다.
