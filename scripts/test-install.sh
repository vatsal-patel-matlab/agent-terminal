#!/usr/bin/env bash
# Tests install.sh with a tiny fake app, in a temporary folder. It never touches the real app.
set -euo pipefail
INSTALL="$(cd "$(dirname "$0")" && pwd)/install.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
export AGENT_TERMINAL_RELEASES="file://$WORK/releases" AGENT_TERMINAL_FOLDER="$WORK/Apps With Space"
export AGENT_TERMINAL_BIN="$WORK/bin" AGENT_TERMINAL_LIST="file://$WORK/list.json" PATH="$WORK/bin:$PATH"
mkdir "$AGENT_TERMINAL_BIN"
TARGET="$AGENT_TERMINAL_FOLDER/AgentTerminal.app"

publish() { # folder, version, app id
  local app="$WORK/build/AgentTerminal.app" out="$WORK/releases/$1"
  rm -rf "$WORK/build" && mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$out"
  cp "$(dirname "$INSTALL")"/{install.sh,agent-terminal} "$app/Contents/Resources/"
  cp /usr/bin/true "$app/Contents/MacOS/AgentTerminal"
  /usr/bin/plutil -create xml1 "$app/Contents/Info.plist"
  /usr/bin/plutil -insert CFBundleIdentifier -string "$3" "$app/Contents/Info.plist"
  /usr/bin/plutil -insert CFBundleExecutable -string AgentTerminal "$app/Contents/Info.plist"
  /usr/bin/plutil -insert CFBundleShortVersionString -string "$2" "$app/Contents/Info.plist"
  codesign --sign - --force "$app" 2>/dev/null
  ditto -c -k --keepParent "$app" "$out/AgentTerminal.zip"
  (cd "$out" && shasum -a 256 AgentTerminal.zip > AgentTerminal.zip.sha256)
}
version() { /usr/bin/plutil -extract CFBundleShortVersionString raw -o - "$TARGET/Contents/Info.plist"; }
expect() { [[ "$2" == "$3" ]] || { echo "FAILED: $1 (wanted $3, got $2)"; exit 1; }; echo "ok: $1"; }
refuses() { local name="$1"; shift; if "$@" >/dev/null 2>&1; then echo "FAILED: $name"; exit 1; fi; echo "ok: $name"; }
fresh() { rm -rf "$WORK/stage"; mkdir "$WORK/stage"; }
ID=dev.agentterminal.app

refuses "no release, no install" "$INSTALL"
publish latest/download 0.1.1 "$ID"
"$INSTALL" >/dev/null; expect "fresh install" "$(version)" 0.1.1
publish latest/download 0.1.2 "$ID"
"$INSTALL" >/dev/null; expect "install over an old copy" "$(version)" 0.1.2

echo broken >> "$WORK/releases/latest/download/AgentTerminal.zip"
refuses "damaged download" "$INSTALL"
publish latest/download 0.1.3 com.example.other
refuses "another app" "$INSTALL"
expect "old copy stays after refusals" "$(version)" 0.1.2

publish download/v0.1.4 0.1.4 "$ID"
publish download/v0.1.5 0.1.1 "$ID"
fresh; refuses "wrong version inside" "$INSTALL" stage "$WORK/stage" 0.1.5
fresh; "$INSTALL" stage "$WORK/stage" 0.1.4
sleep 2 & pid=$!
"$INSTALL" swap "$WORK/stage/AgentTerminal.app" "$TARGET" "$pid" 0 & swapper=$!
sleep 0.5; expect "update waits for the app to close" "$(version)" 0.1.2
wait "$swapper"; expect "update goes in after it closed" "$(version)" 0.1.4

refuses "missing new app" "$INSTALL" swap "$WORK/nothing.app" "$TARGET" "$pid" 0
expect "old copy stays when the update fails" "$(version)" 0.1.4
expect "nothing is left behind" "$(ls -A "$AGENT_TERMINAL_FOLDER")" AgentTerminal.app

expect "the command finds its app" "$(agent-terminal version)" 0.1.4
echo '[{"tag_name":"v0.1.6","body":"Hi\r\n- Tabs\r\n- Queue \u001b[31m"},{"tag_name":"v0.1.4","body":"- Old"}]' > "$WORK/list.json"
expect "what is new" "$(agent-terminal whats-new)" "$(printf 'You have version 0.1.4.\n\nVersion 0.1.6\n- Tabs\n- Queue [31m\n\nVersion 0.1.4 (yours)\n- Old')"
publish latest/download 0.1.6 "$ID"
agent-terminal update >/dev/null; expect "update from the command" "$(agent-terminal version)" 0.1.6
expect "no second update" "$(agent-terminal update)" "You have the newest version, 0.1.6."
echo '{"message":"rate limit"}' > "$WORK/list.json"
refuses "broken answer" agent-terminal update
refuses "unknown word" agent-terminal nonsense
refuses "the browser needs the app" env -u AGENT_TERMINAL_SOCK agent-terminal browser read
rm "$AGENT_TERMINAL_BIN/agent-terminal"; echo mine > "$AGENT_TERMINAL_BIN/agent-terminal"
"$INSTALL" >/dev/null; expect "another program with this name stays" "$(cat "$AGENT_TERMINAL_BIN/agent-terminal")" mine
