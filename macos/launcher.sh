#!/bin/bash
# foldcpy: launcher of Foldcpy.app
#
# Asks which Galaxy Z Fold device to simulate, then starts foldcpy on the
# connected Android device.

RES="$(cd "$(dirname "$0")/../Resources" && pwd)"
BIN="$RES/foldcpy-bin"
LOG="$HOME/Library/Logs/foldcpy.log"

export PATH="/opt/homebrew/bin:/usr/local/bin:$HOME/Library/Android/sdk/platform-tools:$PATH"
export SCRCPY_SERVER_PATH="$RES/scrcpy-server"
export SCRCPY_ICON_DIR="$RES"

alert() {
    osascript -e 'on run argv' \
              -e 'display dialog (item 1 of argv) with title "Foldcpy" buttons {"확인"} default button 1 with icon caution' \
              -e 'end run' "$1" >/dev/null 2>&1
}

if ! command -v adb >/dev/null; then
    alert "adb를 찾을 수 없습니다.

터미널에서 다음을 실행한 뒤 다시 열어 주세요:
brew install android-platform-tools"
    exit 1
fi

adb start-server >/dev/null 2>&1
STATES="$(adb devices | awk 'NR > 1 && NF >= 2 { print $2 }')"
if ! grep -q '^device$' <<< "$STATES"; then
    if grep -q '^unauthorized$' <<< "$STATES"; then
        alert "폰 화면에 뜬 'USB 디버깅을 허용하시겠습니까?'에서 허용을 누른 뒤 다시 열어 주세요."
    else
        alert "연결된 안드로이드 기기가 없습니다.

1. 갤럭시를 USB로 연결합니다.
2. 설정 > 개발자 옵션 > USB 디버깅을 켭니다.
3. 폰에 뜨는 허용 창에서 허용을 누릅니다."
    fi
    exit 1
fi

# Lines of "--fold=list" describing a device contain "<w>x<h>/<dpi>"
LIST="$("$BIN" --fold=list 2>/dev/null | grep -E '[0-9]+x[0-9]+/[0-9]+')"
if [[ -z "$LIST" ]]; then
    alert "기종 목록을 읽지 못했습니다. 로그: $LOG"
    exit 1
fi

# One "label (id)" item per device
ITEMS=()
while IFS= read -r line; do
    id="$(awk '{ print $1 }' <<< "$line")"
    label="$(sed -E 's/^[^ ]+ +//; s/ +[0-9]+x[0-9]+\/[0-9]+.*$//' <<< "$line")"
    ITEMS+=("$label ($id)")
done <<< "$LIST"

CHOICE="$(osascript -e 'on run argv' \
    -e 'set picked to choose from list argv with title "Foldcpy" with prompt "테스트할 폴드 기종을 고르세요.

실행 후: Cmd+U 접기/펼치기, Cmd+[ / Cmd+] 기종 전환" default items {item 1 of argv} OK button name "시작" cancel button name "취소"' \
    -e 'if picked is false then return ""' \
    -e 'return item 1 of picked' \
    -e 'end run' "${ITEMS[@]}" 2>/dev/null)"

[[ -z "$CHOICE" ]] && exit 0

ID="$(sed -E 's/^.*\(([^()]+)\)$/\1/' <<< "$CHOICE")"

exec "$BIN" --fold="$ID" --no-audio "$@" >> "$LOG" 2>&1
