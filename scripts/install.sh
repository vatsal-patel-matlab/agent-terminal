#!/bin/bash
# Installs Agent Terminal, or replaces an older copy:
#   curl -fsSL https://raw.githubusercontent.com/vatsal-patel-matlab/agent-terminal/main/scripts/install.sh | bash
#
# The app carries its own copy of this file for updates and runs it in two parts:
#   install.sh stage FOLDER VERSION               download and check, change nothing
#   install.sh swap STAGED_APP TARGET PID OPEN    wait for PID to end, then replace TARGET
set -euo pipefail

RELEASES="${AGENT_TERMINAL_RELEASES:-https://github.com/vatsal-patel-matlab/agent-terminal/releases}"
APP_NAME="AgentTerminal.app"
# The oldest macOS that Claude Code runs on. build-app.sh reads it here; Package.swift must say the same.
MIN_MACOS=13
APP_ID="dev.agentterminal.app"
ZIP="AgentTerminal.zip"

fail() { echo "Agent Terminal: $*" >&2; exit 1; }

info() { /usr/bin/plutil -extract "$2" raw -o - "$1/Contents/Info.plist"; }

# Puts a checked app at FOLDER/AgentTerminal.app. An empty version means the newest one.
stage() {
  local folder="$1" version="$2" from="$RELEASES/latest/download"
  [[ -z "$version" ]] || from="$RELEASES/download/v$version"
  local name
  for name in "$ZIP" "$ZIP.sha256"; do
    /usr/bin/curl -q -fsSL --connect-timeout 15 --max-time 300 -o "$folder/$name" "$from/$name" \
      || fail "the download failed. Check your internet connection and try again."
  done
  (cd "$folder" && /usr/bin/shasum -a 256 -c "$ZIP.sha256" >/dev/null 2>&1) \
    || fail "the download is damaged. Nothing was changed."
  /usr/bin/ditto -x -k "$folder/$ZIP" "$folder" || fail "the download could not be unpacked."

  local app="$folder/$APP_NAME"
  /usr/bin/codesign --verify --deep --strict "$app" 2>/dev/null || fail "the app's seal is broken. Nothing was changed."
  [[ "$(info "$app" CFBundleIdentifier)" == "$APP_ID" ]] || fail "this is not Agent Terminal. Nothing was changed."
  [[ -z "$version" || "$(info "$app" CFBundleShortVersionString)" == "$version" ]] \
    || fail "the download has the wrong version. Nothing was changed."
}

# The old app stays beside the new one until the new one is in place.
replace() {
  local staged="$1" target="$2" folder new old
  folder="$(dirname "$target")"
  new="$folder/.AgentTerminal-new-$$.app"
  old="$folder/.AgentTerminal-old-$$.app"
  if ! /usr/bin/ditto "$staged" "$new"; then
    rm -rf "$new"
    return 1
  fi
  if [[ -e "$target" ]] && ! mv "$target" "$old"; then
    rm -rf "$new"
    return 1
  fi
  if ! mv "$new" "$target"; then
    [[ ! -e "$old" ]] || mv "$old" "$target"
    rm -rf "$new"
    return 1
  fi
  rm -rf "$old"
}

swap() {
  local staged="$1" target="$2" pid="$3" open_after="$4" result=0
  [[ "$(basename "$target")" == *.app ]] || fail "not an app: $target"
  for _ in $(seq 1 150); do
    kill -0 "$pid" 2>/dev/null || break
    sleep 0.2
  done
  ! kill -0 "$pid" 2>/dev/null || fail "the app is still open. Nothing was changed."
  replace "$staged" "$target" || result=1
  # Also after a failure: then this is the old app.
  [[ "$open_after" != 1 ]] || /usr/bin/open "$target"
  return "$result"
}

target_folder() {
  local home_apps="$HOME/Applications"
  if [[ -n "${AGENT_TERMINAL_FOLDER:-}" ]]; then
    echo "$AGENT_TERMINAL_FOLDER"
  elif [[ ! -e "/Applications/$APP_NAME" && -e "$home_apps/$APP_NAME" ]] || [[ ! -w /Applications ]]; then
    echo "$home_apps"
  else
    echo /Applications
  fi
}

# Puts the `agent-terminal` command in the first usable folder that the shell already searches.
link_command() {
  local command="$1/Contents/Resources/agent-terminal" folder="" candidate link
  [[ -x "$command" ]] || return 0
  for candidate in ${AGENT_TERMINAL_BIN:+"$AGENT_TERMINAL_BIN"} /opt/homebrew/bin /usr/local/bin "$HOME/.local/bin"; do
    if [[ -d "$candidate" && -w "$candidate" && ":$PATH:" == *":$candidate:"* ]]; then
      folder="$candidate"
      break
    fi
  done
  if [[ -z "$folder" ]]; then
    folder="$HOME/.local/bin"
    mkdir -p "$folder"
  fi
  link="$folder/agent-terminal"
  # Somebody else's program with this name stays.
  if [[ -e "$link" || -L "$link" ]] && [[ "$(readlink "$link")" != *"/$APP_NAME/Contents/Resources/agent-terminal" ]]; then
    echo "The command was not added, because $link already exists."
    return 0
  fi
  ln -sfn "$command" "$link" || return 0
  if [[ ":$PATH:" == *":$folder:"* ]]; then
    echo "Command added. Try: agent-terminal help"
  else
    echo "Command added in $folder. Add that folder to your PATH to use: agent-terminal help"
  fi
}

install_app() {
  [[ "$(uname -s)" == Darwin ]] || fail "this app needs a Mac."
  [[ "$(/usr/bin/sw_vers -productVersion | cut -d. -f1)" -ge "$MIN_MACOS" ]] \
    || fail "this app needs macOS $MIN_MACOS or later, like Claude Code itself. Update macOS in System Settings, then try again."
  local folder target
  folder="$(target_folder)"
  target="$folder/$APP_NAME"
  # Closing it would stop the agents in it, so that stays the user's choice.
  ! /usr/bin/pgrep -f "^$target/Contents/MacOS/" >/dev/null \
    || fail "the app is open. Use the Update button at its top right, or quit it and run this again."

  work="$(mktemp -d)"
  trap 'rm -rf "$work"' EXIT
  echo "Downloading Agent Terminal…"
  stage "$work" ""
  mkdir -p "$folder"
  replace "$work/$APP_NAME" "$target" || fail "could not write to $folder. An older copy, if any, is still there."
  echo "Installed version $(info "$target" CFBundleShortVersionString) in $target"
  link_command "$target"
  [[ -n "${AGENT_TERMINAL_FOLDER:-}" ]] || /usr/bin/open "$target"
}

# Last, so that a download that stops halfway runs nothing.
case "${1:-}" in
  "") install_app ;;
  stage) stage "$2" "$3" ;;
  swap) swap "$2" "$3" "$4" "$5" ;;
  *) fail "unknown command: $1" ;;
esac
