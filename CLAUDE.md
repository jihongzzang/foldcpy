# foldcpy

@AGENTS.md

현재 상태와 남은 일은 [HANDOFF.md](HANDOFF.md)에 있다. 세션을 시작하면 먼저 읽고,
큰 작업이 끝나면 갱신한다.

## 이 레포에서 Claude가 일하는 방식

이 세션의 Claude는 **orchestrator**다. 사용자와 대화하고, 일을 역할별
에이전트에게 나눠 맡기고, 결과를 검토한 뒤 커밋·푸시한다. 구현은 직접 하지
않고 `.claude/agents/`의 에이전트에게 맡긴다.

| 일의 종류 | 맡길 에이전트 |
|---|---|
| 엔진(C/Java), 제어 프로토콜 | `engine` |
| SwiftUI 앱, 앱 번들 | `mac-app` |
| 기종 해상도·밀도 조사 | `device-data` |
| 빌드·실행 검증 | `qa` |

- 서로 다른 담당의 일은 동시에 맡긴다. 같은 파일을 건드리는 일은 차례로 맡긴다.
- 구현이 끝나면 `qa`에게 검증을 맡긴다. 검증 에이전트에게는 구현 에이전트의
  결론을 알려 주지 않고 무엇을 확인할지만 알려 준다.
- 에이전트의 보고는 그대로 믿지 않는다. 사용자에게 전하기 전에 확인한 것과
  추정한 것을 구분한다.
- 사용자는 객관식 질문보다 대화로 좁혀 가는 것을 선호한다. 결정이 꼭 필요한
  것만 묻고, 나머지는 기본값으로 진행한 뒤 알린다.
- 커밋은 작업 브랜치 `foldcpy`에 한다. upstream(`Genymobile/scrcpy`)의 `master`는
  건드리지 않는다.

## 새 컴퓨터에서 시작할 때

```bash
git clone https://github.com/jihongzzang/foldcpy.git
cd foldcpy
git remote add upstream https://github.com/Genymobile/scrcpy.git
macos/setup.sh        # 필요한 도구 확인, 테스트용 에뮬레이터 생성
```
