# Rules for this repo

A native Mac terminal for running several Claude Code agents. Read `plans/PLAN.md` first, then build only the step you were asked for. Plans are private and not in the public repo; if `plans/` is missing, ask what to build.

## How to work

1. Build one step at a time. Nothing from later steps.
2. Search the repo before writing code. Reuse what exists.
3. If the plan and the real code or docs disagree, stop and say so. Do not guess.
4. Build, run the tests, and fix every error and new warning.
5. Tick the finished boxes in `plans/PLAN.md`.
6. End with: what changed, how to run it, what to test by hand, and anything not working or not tested.
7. Do not commit or push unless asked.

Never say something works unless you ran it. List visual checks for the user instead of claiming them.

## Fixed choices

- Intel Mac, Swift 6.1.2 in Swift 5 language mode, macOS 14 or later.
- Swift Package Manager only. Full Xcode is not installed, so no `xcodebuild`, storyboards or `.xcodeproj`.
- **SwiftTerm stays at exactly 1.21.0.** Versions from 1.99 need a newer Swift. Ask before adding any other dependency.
- AppKit for windows, tabs, splits and terminals. SwiftUI for settings, inbox and palette.
- Check SwiftTerm functions in `.build/checkouts/SwiftTerm`. Never edit files in `.build/`.
- Claude Code hook facts come from https://code.claude.com/docs/en/hooks.md, never from memory.

## Commands

```bash
swift build
swift test
./scripts/build-app.sh          # makes dist/AgentTerminal.app (created in step 1)
open dist/AgentTerminal.app
log stream --level debug --predicate 'subsystem == "dev.agentterminal.app"'
```

Always test the `.app`, not the bare program. Notifications need a real app bundle.

## Where code goes

```text
Sources/AgentCore/       Rules and data. No AppKit or SwiftUI. Fully tested.
Sources/AgentTerminal/   Windows, views, notifications, socket.
Tests/AgentCoreTests/
scripts/
```

- Decisions ("which status?", "may this prompt send?") go in `AgentCore`.
- Anything that shows UI or talks to macOS goes in `AgentTerminal`.
- Group files by feature: `Terminal/`, `Agents/`, `Alerts/`, `Inbox/`, `Queue/`, `SourceControl/`, `Settings/`, `Layouts/`, `Updates/`.

## No duplicated code

- The same logic in two places becomes one function, even if it is two lines.
- The same text, number, key or path in two places becomes one named constant.
- Agent status lives only in `AgentStore`. Badges, menu bar, inbox and alerts read it and keep no copy.
- One function focuses a pane, one sends a prompt, one answers a request. Every button, shortcut and notification uses it.
- Fix a bug in the shared function, not in one caller.

## SOLID, in plain words

- **One job per type.**
- **Add without rewriting.** A new theme or action is a new list entry, not edits in five files.
- **Replacements behave the same**, including test stand-ins.
- **Small protocols** with only what the caller needs.
- **Pass dependencies in** through `init`. No hidden globals.

Do not overdo it. Add a protocol only for two real versions, or when a test must replace something like the clock or file system.

## Clean code

- Clear names. No vague `Helper`, `Utils` or `data2`.
- Aim for functions under 40 lines and files under 300.
- Return early. Use enums for fixed choices, not loose strings.
- Comments explain why, not what.
- No unused code, commented-out code, `TODO` or `print`.
- No `!`, `try!` or `as!` in app code. No empty `catch`.
- Hook events, settings and layouts can contain anything. Bad or missing fields must never crash the app.

## Threads and memory

- UI and `AgentStore` are `@MainActor`. Socket and file work runs off the main thread.
- Never block the main thread.
- Closing a pane stops its shell, cancels its waiting requests and frees it.

## Logs

Use `os.Logger` through one shared `Log` type. Subsystem: `dev.agentterminal.app`.
Categories: `app`, `terminal`, `hooks`, `status`, `alerts`, `inbox`, `queue`, `settings`, `layouts`, `updates`.

| Level | Use for |
|---|---|
| `debug` | Hook event received; alert skipped and why |
| `info` | App start, pane opened or closed, status change, request answered |
| `error` | Something failed but the app carries on |
| `fault` | A bug that should be impossible |

- Include short ids and the reason: `pane=3f2a working -> waitingPermission event=PermissionRequest`.
- **Never log** prompts, commands, answers, terminal output, file contents or environment variables.
- Log each failure once, where it is handled.

## Safety rules that must never break

1. The app never approves anything by itself. Allow needs a user action on that exact request.
2. If anything fails, send no decision, so Claude shows its own prompt.
3. The socket folder is readable only by the user (`0700`). No network ports, except phone access (`plans/PLAN.md`, step 8): off by default, listens only on `127.0.0.1`, and every request needs a paired phone's key. Only pairing works without a key: it needs a one-time code and a click on the Mac.
4. Never replace `~/.claude/settings.json`. Back it up and change only our entries. If it is not valid JSON, change nothing.
5. Automatic tests use temporary folders, never the real `~/.claude` or `~/.config`.
6. Show the full command before Allow.
7. Never run commands from an imported layout without asking.

## Tests

- Use Swift Testing: `import Testing`, `@Test`, `#expect`.
- Test every rule in `AgentCore`: normal, empty, broken input and failure.
- A bug fix starts with a failing test.
- Pass the time in. No real waiting in tests.
- Do not test exact UI wording. Never weaken a test to make it pass.

## Feel

- Everything works from the keyboard.
- Never show status by colour alone; add an icon or text.
- Icon buttons have accessibility labels.
- Never steal focus while the user is working in another app.
