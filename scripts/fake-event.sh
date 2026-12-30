#!/usr/bin/env bash
set -euo pipefail

answer=0
if [[ "${1:-}" == "--answer" ]]; then
  answer=1
  shift
fi

if [[ $# -lt 1 || -z "${AGENT_TERMINAL_SOCK:-}" || -z "${AGENT_TERMINAL_PANE:-}" ]]; then
  echo "Usage: scripts/fake-event.sh [--answer] <EventName> [extra JSON fields]" >&2
  echo "Run this inside an Agent Terminal pane that is not mid-turn with a real Claude session." >&2
  exit 1
fi

event="$1"
extra="${2:-}"
comma=""
if [[ -n "$extra" ]]; then
  comma=", "
fi

body=$(cat <<EOF
{"session_id":"fake-${AGENT_TERMINAL_PANE}","cwd":"$(pwd)","hook_event_name":"${event}"${comma}${extra}}
EOF
)

headers=(-H "X-Agent-Tab: $AGENT_TERMINAL_PANE" -H "Expect:")
timeout=2
if [[ "$answer" == 1 ]]; then
  headers+=(-H "X-Agent-Can-Answer: 1")
  timeout=590
fi

exec /usr/bin/curl -q -s -S --noproxy '*' --max-time "$timeout" \
  --unix-socket "$AGENT_TERMINAL_SOCK" \
  "${headers[@]}" \
  --data-binary "$body" \
  http://localhost/agent-terminal-hook
