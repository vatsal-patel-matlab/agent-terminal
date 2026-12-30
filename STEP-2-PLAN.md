# Step 2: Agent status (detailed plan)

This file replaces the short "Step 2" text in `PLAN.md` while you build step 2. `AGENTS.md` still applies in full.
If this file and `PLAN.md` disagree, follow this file. The differences and reasons are in section 9.
Build one sub-step per Cursor chat, in order. Do its hand test before you start the next one.

## 1. Goal

Every tab shows what its Claude Code agent is doing, so you can see at a glance which one needs you.

**In step 2**
- Seven statuses: No agent, Ready, Working, Waiting for permission, Asking a question, Done, Failed.
- A private socket that receives Claude Code hook events.
- An icon on each tab and on each side-by-side pane header.
- "Connect Claude Code" and "Disconnect Claude Code" menu items.
- A test script, `scripts/fake-event.sh`.

**Not in step 2:** notifications, sounds, menu bar icon, inbox, "next waiting" shortcut, holding a request, answering from the app, prompt queue, settings window. Do not add empty hooks or unused fields for them.

**Before:** Claude finishes in tab 3. Nothing changes on screen. You must open tab 3 to find out.

**After:**
1. The shell in tab 3 starts with two extra variables: the socket path and its pane id.
2. Claude finishes and runs our hook command for the `Stop` event.
3. The hook sends the event and the pane id to the app's socket. The app replies at once with an empty body.
4. The rules in `AgentCore` change the pane from Working to Done.
5. Tab 3 shows a green check mark. When you open tab 3, it becomes Ready.

If any part fails, Claude and the shell keep working as normal. Only the icon may be wrong.

## 2. Words used in this plan

| Word | Meaning |
|---|---|
| Pane | One terminal with one shell. In this app **every pane has its own tab**. Panes side by side form a group. |
| Owner | The Claude session (`session_id`) that a pane is following now |
| Mid-turn | Status is Working, Waiting for permission or Asking a question |
| Main agent | An event with no `agent_id` |
| Subagent | An event with an `agent_id` |
| Waiters | Every agent that waits now (the main agent or subagent ids), and what each one waits for |

## 3. Status rules (the one complete table)

All of this lives in `AgentCore`. The app only asks "what is the status of this pane?".

### 3.1 Checks before the table

Do these in order. "Ignore" means: change nothing and write one `debug` log line with the reason.

1. The pane id is not a UUID, or is not an open pane: ignore. (For example, the pane was just closed.)
2. The body is not a JSON object, or `hook_event_name` or `session_id` is missing, empty or not text: ignore.
3. The event name is not in the table: ignore.
4. Which session is it?

| Situation | What to do |
|---|---|
| Event's session is the owner | Use the table |
| Pane has no owner | This session becomes the owner, then use the table. **Except:** `SessionEnd` is ignored. Events from the session that ended last are ignored too, unless they are `SessionStart` or `UserPromptSubmit`. |
| Another session is the owner, event is `SessionStart` with source `clear` or `compact` | The new session becomes the owner, then use the table |
| Another session is the owner, event is any other `SessionStart` or a `UserPromptSubmit`, both without `agent_id`, and the pane is **not** mid-turn | The new session becomes the owner, then use the table |
| Any other event from another session | Ignore. This protects the tab when Claude itself runs `claude -p ...` inside a Bash command. |

### 3.2 Events

"Any" includes No agent. "Same" means no change.

| Event | Condition | Current status | New status |
|---|---|---|---|
| `SessionStart` | source `compact` | No agent | Ready |
| `SessionStart` | source `compact` | any other | Same (automatic compaction happens in the middle of work) |
| `SessionStart` | source `startup`, same owner as before | mid-turn | Same (it arrived late) |
| `SessionStart` | every other case, also an unknown or missing source | any | Ready |
| `UserPromptSubmit` | main agent | any | Working |
| `PreToolUse` | `tool_name` is `AskUserQuestion` | any | Asking a question; add the waiter |
| `PreToolUse` | any other tool | any | Same |
| `PermissionRequest` | `permission_mode` is `dontAsk` | any | Same (Claude refuses by itself, no prompt is shown) |
| `PermissionRequest` | `tool_name` is `AskUserQuestion` | any | Asking a question; add the waiter |
| `PermissionRequest` | any other tool, also `ExitPlanMode` or missing name | any | Waiting for permission; add the waiter |
| `Notification` | `permission_prompt` | already waiting or asking | Same, and keep the old waiters |
| `Notification` | `permission_prompt` | any other | Waiting for permission |
| `Notification` | `elicitation_dialog` or `elicitation_url_dialog` | already waiting or asking | Same, and keep the old waiters |
| `Notification` | `elicitation_dialog` or `elicitation_url_dialog` | any other | Asking a question |
| `Notification` | any other type | any | Same |
| `PostToolUse`, `PostToolUseFailure` | sent by a waiter | waiting or asking | Remove this waiter. Working if nobody else waits |
| `PostToolUse`, `PostToolUseFailure` | sent by somebody else | waiting or asking | Same (another agent still waits for you) |
| `PostToolUse`, `PostToolUseFailure` | main agent | any other | Working |
| `PostToolUse`, `PostToolUseFailure` | subagent | No agent | Working |
| `PostToolUse`, `PostToolUseFailure` | subagent | Ready, Working, Done, Failed | Same |
| `Stop` | main agent, `background_tasks` missing, empty or not a list | any | Done |
| `Stop` | main agent, `background_tasks` has entries | waiting or asking, and a subagent waits | Same |
| `Stop` | main agent, `background_tasks` has entries | any other | Working |
| `StopFailure` | main agent | any | Failed |
| `Interrupt` | main agent | any | Ready |
| `SessionEnd` | main agent | any | No agent; forget the owner and remember its id as "ended last" |
| `SessionStart`, `UserPromptSubmit`, `Stop`, `StopFailure`, `Interrupt`, `SessionEnd` | subagent | any | Same |
| Any unknown event | | any | Same |

Notes:
- `session_crons` on `Stop` is not used. A `/loop` that sleeps between runs shows Done, then Working again when it wakes up.
- Leaving a waiting status always clears the waiters.
- Do not compare `prompt_id` or times to find late events. Claude waits for our reply before it goes on, so normal order is safe. A wrong guess here could drop a real `Stop`.

### 3.3 Things you do in the app

| Action | Current status | New status |
|---|---|---|
| Return, Enter on the number pad, Esc, or 1 to 9 | Waiting for permission | Working. This is a guess: Claude sends no event when you answer Yes and the command runs for minutes. The next event corrects it. |
| Esc | Asking a question | Working (a guess; `Interrupt` may follow at once and set Ready) |
| Return or a number | Asking a question | Same. A question can have several parts. `PostToolUse` arrives when all are answered. |
| Any typing key | Done | Ready |
| Any typing key | other | Same |
| Return in a pane whose shell runs no command | any except No agent | No agent; forget the owner. Claude is gone (it crashed or was killed). |
| Pane gets the focus (tab click, Cmd+1, pane click, focus shortcut) | Done | Ready |
| The app comes to the front, for its focused pane | Done | Ready |
| Pane gets the focus | other | Same. Failed stays until the next prompt or session. |
| Shell exits or pane closes | any | The pane is removed from the store |

**When is Done "viewed"?** If you are already looking at the pane when Claude finishes, Done stays visible until you press a key, click in it, or leave and come back. Otherwise you would never see it.
A pane that is visible beside the focused one is not "viewed" until it gets the focus.

## 4. The hook entries

### 4.1 The command

The same command is used for all events:

```bash
[ -S "$AGENT_TERMINAL_SOCK" ] && /usr/bin/curl -q -s -o /dev/null --noproxy '*' --max-time 2 --unix-socket "$AGENT_TERMINAL_SOCK" -H "X-Agent-Tab: $AGENT_TERMINAL_PANE" -H "Expect:" --data-binary @- http://localhost/agent-terminal-hook 2>/dev/null || true
```

Why each part is there:

| Part | Reason |
|---|---|
| `[ -S ... ] &&` | Outside this app the variable is empty, so nothing runs |
| `-q` (must be first) | Ignores your `~/.curlrc`, which could print text or change behaviour |
| `-s -o /dev/null 2>/dev/null` | Prints nothing, whatever the app replies |
| `--noproxy '*'` | A proxy setting in your shell must not affect it |
| `--max-time 2` | A stuck app delays Claude by 2 seconds at most per event |
| `-H "Expect:"` | Large messages are sent at once |
| `\|\| true` | Always ends with exit code 0, so it can never block Claude |

This line was tested on this Mac with `sh -c`, a path with a space and a broken proxy setting. It delivered the event, printed 0 bytes and returned 0. With no app or a dead socket it also returned 0.

**Why the reply must be empty:** for `SessionStart` and `UserPromptSubmit`, Claude adds plain text printed by a hook to the conversation. For other events, printed JSON can even approve a tool. So the app replies with an empty body, and `-o /dev/null` is a second safety net. (Step 4 will need a different command for two events. Do not prepare for that now.)

### 4.2 The entries

`<COMMAND>` is the line above. In the file its quotes become `\"`. Let the JSON writer do that; do not escape by hand.

```json
{
  "hooks": {
    "SessionStart":       [{ "hooks": [{ "type": "command", "command": "<COMMAND>", "timeout": 5 }] }],
    "UserPromptSubmit":   [{ "hooks": [{ "type": "command", "command": "<COMMAND>", "timeout": 5 }] }],
    "PreToolUse":         [{ "matcher": "AskUserQuestion",
                             "hooks": [{ "type": "command", "command": "<COMMAND>", "timeout": 5 }] }],
    "PermissionRequest":  [{ "hooks": [{ "type": "command", "command": "<COMMAND>", "timeout": 5 }] }],
    "PostToolUse":        [{ "hooks": [{ "type": "command", "command": "<COMMAND>", "timeout": 5 }] }],
    "PostToolUseFailure": [{ "hooks": [{ "type": "command", "command": "<COMMAND>", "timeout": 5 }] }],
    "Notification":       [{ "matcher": "permission_prompt|elicitation_dialog|elicitation_url_dialog",
                             "hooks": [{ "type": "command", "command": "<COMMAND>", "timeout": 5 }] }],
    "Stop":               [{ "hooks": [{ "type": "command", "command": "<COMMAND>", "timeout": 5 }] }],
    "StopFailure":        [{ "hooks": [{ "type": "command", "command": "<COMMAND>", "timeout": 5 }] }],
    "Interrupt":          [{ "hooks": [{ "type": "command", "command": "<COMMAND>", "timeout": 5 }] }],
    "SessionEnd":         [{ "hooks": [{ "type": "command", "command": "<COMMAND>", "timeout": 5 }] }]
  }
}
```

- No `matcher` means "every time". That is correct for these events.
- `timeout` is in seconds. `SessionEnd` allows only 1.5 seconds by default, so the 5 matters there.
- Do not use `async`. Events could then arrive in the wrong order.
- In Swift, keep one list of (event, matcher) and one command constant. Do not write 11 copies.

### 4.3 Rules for changing `~/.claude/settings.json`

**Our entry** = a hook whose `command` is text containing `agent-terminal-hook`. Nothing else is ours.

**Connect**
1. Read the file. Work out its state: *not connected*, *connected* (our entries are exactly the list above) or *outdated* (some are missing, extra or different).
2. If connected: write nothing and make no backup.
3. If the file is missing but `~/.claude` exists: start from `{}`. If `~/.claude` is missing too, change nothing and say Claude Code was not found.
4. Remove our old entries, then add each entry as a **new group at the end** of its event's list. Never put our hook inside an existing group.
5. Show the exact change and ask (sub-step 2.7).
6. Just before writing, read the file again. If it changed since step 1, write nothing and ask the user to try again.
7. Save the backup, then write.

**Disconnect**
1. Remove only our entries, from every event, also from events not in our list.
2. Remove a group only if *we* made it empty. The same for an event's list, and for `hooks` itself.
3. If there is nothing of ours: write nothing and make no backup.
4. Same re-check, backup and write as Connect.

**Always**
- **Change nothing and explain** if the file is empty, is not valid JSON, is not an object, or if `hooks` is not an object, or if an event's value is not a list. Unusual values deeper inside (a group or hook that is not an object) are kept as they are.
- **Keep order and unknown keys.** `JSONSerialization` must not write this file: it mixes up the key order and turned `1.10` into `1.1000000000000001` in a test here. Use the built-in `JavaScriptCore` framework: `JSON.parse`, change the object, `JSON.stringify(value, null, 2)`. A test on a copy of your real file gave back exactly the same bytes, except the last newline.
- Give the text to JavaScript as a value (`setObject`), never by building a script string from it.
- Keep the final newline if the old text had one.
- **Last check before writing:** parse old and new text with `JSONSerialization`. Every top-level key other than `hooks` must be equal. If not, write nothing and log an `error`.
- **Backup:** copy the old bytes to `~/.claude/settings.json.agent-terminal-backup-2026-12-30-143005` (date and time; `yyyy-MM-dd-HHmmss`). Use permissions `0600`. If that name exists, stop; never overwrite a backup. If the backup fails, do not change the settings. If the file was missing, there is nothing to back up.
- Write the bytes of the backup. Do not use `copyItem`: on a link it copies only the link.
- **Link kept:** find the real file with `resolvingSymlinksInPath()` and write there with `Data.write(options: .atomic)`. Tested here: the link stays a link and permissions stay `0600`.
- Never log the file's contents.

## 5. How status looks

Our own drawings, not SF Symbols. Every mark is made of the same rounded bar, like a terminal cursor (`StatusMark.swift`).

| Status | Mark | Colour (in `Theme`) | Text for tooltip and VoiceOver |
|---|---|---|---|
| No agent | none | none | none |
| Ready | one short bar | `mutedText` | Ready |
| Working | three bars that move like a wave | `statusWorking` blue | Working |
| Waiting for permission | two bars, like pause | `statusPermission` amber | Waiting for permission |
| Asking a question | a prompt sign `>_` | `statusQuestion` violet | Asking a question |
| Done | a tick that draws itself once | `statusDone` mint | Done |
| Failed | a bar with a dot below | `statusFailed` red | Failed |

Each has a different **shape**, so colour is never the only sign. A tab that needs you, and is not focused, also gets a soft tint. In a split, its pane gets a soft coloured edge.

**Tab (`TabButton`), now `[ title            X ]`, will be `[ icon title       X ]`:**
- Icon: 16 x 16 points, `x = 10`, centred vertically.
- With an icon the title starts at `x = 30`. With No agent it starts at `x = 10`, exactly as today.
- The X does not move. The title gets shorter and is cut with "…". The smallest tab is 106 points wide, which leaves about 48 for the title.
- The icon stays the same colour when the tab is not selected. A waiting tab must stand out.
- Tooltip: `api server: Waiting for permission`. VoiceOver label: `api server, Waiting for permission`. With No agent, only the title.

**Pane header (`PaneChromeView`, only when panes are side by side):**
- The same icon at `x = 14`, centred in the 32-point header. The title moves to `x = 34`, or stays at 14 with No agent.
- A single pane has no header, so its tab is the only place. Do not add a header for it.

**Rules:** only Working keeps moving, so movement always means "busy". Nothing blinks. With the Mac's "Reduce motion" on, nothing moves. The icon must not take clicks or drags; `hitTest` returns `nil`, like `ClickThroughView`. One shared view draws the icon in both places.

## 6. Files at the end of step 2

New files:

| File | Its one job |
|---|---|
| `Sources/AgentCore/Agents/AgentStatus.swift` | The seven statuses, their text, and `isMidTurn` |
| `Sources/AgentCore/Agents/HookEvent.swift` | Turns untrusted JSON into a typed event, or `nil` |
| `Sources/AgentCore/Agents/HookRequestReader.swift` | Collects bytes into one HTTP request, or says it is bad |
| `Sources/AgentCore/Agents/PaneAgent.swift` | All rules of section 3 for one pane (a struct, no clock, no UI) |
| `Sources/AgentCore/Agents/AgentStore.swift` | `@MainActor` class; the only place that keeps the status of every pane |
| `Sources/AgentCore/Agents/ClaudeHooks.swift` | The entry list, the command, and add/remove on text |
| `Sources/AgentCore/Agents/ClaudeSettingsFile.swift` | Read, backup and write of the settings file (its URL is passed in) |
| `Sources/AgentTerminal/Agents/HookServer.swift` | The unix socket |
| `Sources/AgentTerminal/Agents/StatusIconView.swift` | Draws one status: symbol and colour |
| `Sources/AgentTerminal/Agents/ClaudeConnection.swift` | The Connect and Disconnect windows |
| `scripts/fake-event.sh` | Sends a test event for the pane it runs in |

Files that change: `Log` (categories `hooks`, `status`, `settings`), `ShellEnvironment`, `TerminalPaneSession`, `WorkspaceController`, `AppDelegate`, `Theme`, `TabItem`, `TabButton`, `PaneLayoutView`, `PaneChromeView`, `AppMenu`. `WorkspaceModel` and `PaneTree` do **not** change: status is not part of the layout.

No new protocols are needed; 2.4 adds one method to an existing delegate. No new packages. Leave `Package.swift` alone.

## 7. Sub-steps

Before each hand test:

```bash
cd ~/Desktop/agent-terminal
swift test
./scripts/build-app.sh
```

**Then press Cmd+Q in the running app, and only then** run `open dist/AgentTerminal.app`. `open` on a running app only shows the old copy.
Your zsh needs about 5 seconds to show a prompt. Wait for it.
Watch the logs in another terminal: `log stream --level debug --predicate 'subsystem == "dev.agentterminal.app"'`

The folder is not a git repository yet. Run `git init` and make a first commit before 2.1, then commit after every sub-step that passes. Then you can always go back.

### 2.1 Read events and requests safely

**Goal:** pure code that turns untrusted bytes into a typed event. Nothing visible changes.

**Files:** add `AgentStatus.swift`, `HookEvent.swift`, `HookRequestReader.swift`, and tests `HookEventTests.swift`, `HookRequestReaderTests.swift`.

**Behaviour: `HookEvent`**
- Keeps only what the rules need: session id, optional agent id, and a `kind` enum. The kinds carry only their own data, for example the `SessionStart` source, the tool name, or "has background tasks".
- Reads with `JSONSerialization` and checked casts. `Codable` is a poor fit, because one wrong field would reject the whole event.
- A wrong type in an optional field counts as missing. An empty `agent_id` counts as missing.
- An unknown event name gives an `unknown` kind, not an error. An unknown `notification_type` or `source` is allowed too.
- Never keeps prompts, commands, answers or messages.

**Behaviour: `HookRequestReader`**
- `mutating func append(_ data: Data) -> Result`, where the result is *need more*, *complete(pane id text, body)* or *bad(HTTP status number)*.
- Accept only `POST /agent-terminal-hook`. Header names ignore upper and lower case.
- `Content-Length` must be there once, as plain digits. Missing, doubled, negative or not a number: 400. Any `Transfer-Encoding`: 400.
- Body over 10 MB: 413, decided from the header, before the body is read. Headers over 16 KB with no end: 400.
- Missing `X-Agent-Tab`: 400. Bytes after the body are ignored.
- Data can be cut anywhere, also in the middle of `\r\n\r\n` or of an emoji.
- `Data` slices do not always start at index 0. Use `startIndex`, or copy with `Data(slice)`.

**Automatic tests**
- `readsEveryKnownEvent` (one case per event, using the JSON samples from the hook docs)
- `unknownEventIsNotAnError`; `missingSessionOrNameIsRejected`; `wrongTypesDoNotCrash` (numbers, null, lists)
- `brokenJSONAndNonObjectsAreRejected` (empty, `[]`, `"text"`, cut in half)
- `backgroundTasksMissingEmptyOrWrongType`; `emptyAgentIDMeansMainAgent`
- `readsARequestInOnePiece`; `readsARequestByteByByte`; `emojiCutInHalfSurvives`
- `rejectsBadContentLength`; `rejectsTooLargeBodyBeforeReadingIt`; `rejectsWrongPathOrMethod`; `rejectsEndlessHeaders`; `rejectsMissingPaneHeader`

**Hand test**

| Do this | You should see |
|---|---|
| Run `swift test` | All tests pass, old ones too |
| Build, Cmd+Q, open the app | It looks and works exactly as before |

**Success criteria**
- [ ] `swift build` gives no new warnings and `swift test` passes
- [ ] No test and no input can crash the readers
- [ ] No UI, AppKit or socket code was added

**Do not:** add a JSON or HTTP package; support chunked bodies or keep-alive; use `!` or `try!`; build the status rules yet.

**Cursor prompt**
```text
Read AGENTS.md and STEP-2-PLAN.md fully. Build only sub-step 2.1.
Add AgentStatus, HookEvent and HookRequestReader in Sources/AgentCore/Agents with the named tests.
Use the event fields named in section 3 and check them in https://code.claude.com/docs/en/hooks.md.
If the docs disagree with the plan, stop and tell me.
Run swift build and swift test. Do not build anything from 2.2 or later.
End with the success criteria, each marked pass, fail or not checked. Do not commit.
```

### 2.2 The status rules and the store

**Goal:** every row of section 3 works and is tested. Still nothing visible.

**Files:** add `PaneAgent.swift`, `AgentStore.swift`, `PaneAgentTests.swift`, `AgentStoreTests.swift`. Change `Log` (add `status`).

**Behaviour: `PaneAgent`** (struct)
- Holds: status, owner session, last ended session, waiters. All `private(set)` or private.
- Has one method for a hook event, one for a key, one for "viewed" and one for "agent process is gone".
- Keys are an enum in `AgentCore`: `submit`, `escape`, `digit`, `other`. No `NSEvent` here.

**Behaviour: `AgentStore`** (`@MainActor final class`)
- Knows panes through `add(pane)` and `remove(pane)`. Events for other panes are ignored.
- `status(of: PaneID) -> AgentStatus` returns No agent for unknown panes.
- One closure, `onChange: ((PaneID) -> Void)?`, is called only when the status really changed. `PostToolUse` arrives very often, so this matters.
- Logs changes at `info`: `pane=3f2a working -> waitingPermission event=PermissionRequest`. Logs ignored events at `debug` with the reason.

**Automatic tests** (table tests with `@Test(arguments:)` where possible)
- `everyEventRow`: every row of 3.2, from every current status it names
- `everyKeyAndViewRow`: every row of 3.3
- `questionArrivingTwiceStaysAQuestion`: `PreToolUse`, then `PermissionRequest`, then `permission_prompt`
- `subagentPermissionIsNotClearedByAnotherAgent`; `subagentNeverMarksDoneOrFailed`; `subagentWorkAfterDoneStaysDone`
- `stopWithBackgroundTasksKeepsASubagentWaiting`
- `compactionDuringWorkStaysWorking`; `lateSessionStartDoesNotHideWorking`
- `nestedClaudeIsIgnoredWhileWorking`: another session sends start, prompt, stop and end
- `clearSwitchesSession` in both orders: end(A), start(B) and start(B), end(A)
- `secondClaudeAfterDoneTakesOver`; `lateStopAfterSessionEndIsIgnored`; `resumingTheEndedSessionWorks`
- `eventsForUnknownOrRemovedPanesAreIgnored`; `onChangeFiresOnlyOnRealChanges`

**Hand test:** run `swift test`; all pass. The app itself has no change to look at.

**Success criteria**
- [ ] Every row of 3.1, 3.2 and 3.3 has at least one test case
- [ ] The rules are in `PaneAgent` only; `AgentStore` has no `switch` on event names
- [ ] No timer, clock or real waiting anywhere

**Do not:** put status into `WorkspaceModel` or `PaneTree`; keep a second copy of the status; add an "urgent order" of statuses (each pane has its own tab, so it is not needed); add history, wait times or counts for step 3.

**Cursor prompt**
```text
Read AGENTS.md and STEP-2-PLAN.md fully. Build only sub-step 2.2.
Section 3 is the exact specification. Write the tests from its tables first, then PaneAgent and AgentStore.
If two rows conflict or a case is missing, stop and ask me. Do not invent a rule.
Run swift build and swift test. Do not touch views or add a socket.
End with the success criteria, each marked pass, fail or not checked. Do not commit.
```

### 2.3 The socket, the shell variables and the test script

**Goal:** a fake event from a shell reaches `AgentStore`. You can see it in the logs.

**Files:** add `HookServer.swift`, `scripts/fake-event.sh`. Change `ShellEnvironment`, `TerminalPaneSession`, `WorkspaceController`, `AppDelegate`, `Log` (add `hooks`).

**Behaviour: folder and path**
- Path: `~/Library/Application Support/AgentTerminal/agent.sock`. Create the folder with `0700`. If it exists, set it to `0700` again. If that fails, do not start the server. The socket file itself is `0755`; only the folder protects it.
- macOS allows at most 103 bytes for the path (104 with the end mark). Here it is 65. If it is longer, do not start, log an `error`, and do not set the shell variables.

**Behaviour: start**
- If a socket file exists, first try to connect to it. If that works, another copy of the app is running: leave its socket alone, do not start, log one `error`. If it is refused, the file is left over from a crash: delete it.
- If something that is not a socket has that name, do not delete it. Log and do not start.
- Use `NWListener` with `NWParameters.tcp` and `requiredLocalEndpoint = .unix(path:)`. This was tested on this Mac. Never open a network port.
- All socket work runs on one serial queue, off the main thread. If the listener fails, log it once; the app keeps working without status.

**Behaviour: each connection**
1. Read until `HookRequestReader` says complete or bad.
2. If complete: hand the event to the main thread **first**, then reply. This keeps events in order.
3. Use `DispatchQueue.main.async` with `MainActor.assumeIsolated`. Do not start a `Task` per event; tasks may run in another order.
4. Reply `200` with `Content-Length: 0` and `Connection: close`, then close. For bad requests reply `400` or `413`, also with an empty body. A readable request with a bad event inside still gets `200`.
5. Close a connection that is not complete after 5 seconds. Keep a strong reference to each open connection until it closes, or it stops early.

**Behaviour: shells**
- `AGENT_TERMINAL_SOCK` is the path. `AGENT_TERMINAL_PANE` is `paneID.rawValue.uuidString`. **Not** `"\(paneID)"`: that is only the first 4 characters, for logs.
- Pass these in through `ShellEnvironment.variables(...)`. Always overwrite inherited values, because the app may have been opened from inside another pane.

**Behaviour: wiring**
- `AppDelegate` creates one `AgentStore` and one `HookServer`. It passes the store to `WorkspaceController` through `init`.
- `WorkspaceController.startSession` calls `store.add`; `endSession` calls `store.remove`. Every close path already uses `endSession`.
- `applicationWillTerminate` stops the server and deletes the socket, but only if this copy created it.

**Behaviour: `scripts/fake-event.sh <EventName> [extra JSON fields]`**
- Example: `scripts/fake-event.sh Stop '"background_tasks":[{"id":"1"}]'`
- Sends `session_id` = `fake-<pane id>`, `cwd` and `hook_event_name`, plus the extra fields. Uses `$AGENT_TERMINAL_SOCK` and `$AGENT_TERMINAL_PANE`.
- With no event name, or outside the app, it prints how to use it and ends with exit code 1. It shows curl errors, because it is a test tool.
- It cannot test a pane where real Claude is mid-turn; that session is the owner. Use it in a plain shell.

**Automatic tests:** the readers and rules are already tested. The server itself is tested by hand, because the test target can only see `AgentCore`.

**Hand test**

| Do this | You should see |
|---|---|
| In a pane, run `echo $AGENT_TERMINAL_PANE; ls -ld "$(dirname "$AGENT_TERMINAL_SOCK")"` | A full id, and `drwx------` |
| Split, then run `echo $AGENT_TERMINAL_PANE` in the new pane | A different id |
| Run `~/Desktop/agent-terminal/scripts/fake-event.sh UserPromptSubmit` | Log line: the pane goes `noAgent -> working` |
| Run the script with `Banana` | Log line: ignored; nothing else happens |
| Run `curl -i --unix-socket "$AGENT_TERMINAL_SOCK" -d hello http://localhost/wrong` | `400` and no body |
| From your normal terminal: find the app with `pgrep -x AgentTerminal`, end it with `kill -9 <pid>`, open the app, run the script in a pane | It works; the old socket was replaced |
| Run `lsof -nP -iTCP -sTCP:LISTEN \| grep AgentTerminal` | Nothing: no network port |
| Press Cmd+Q, then `ls ~/Library/Application\ Support/AgentTerminal` | No `agent.sock` |

**Success criteria**
- [ ] All rows above give the expected result
- [ ] Every reply has an empty body
- [ ] The app opens and works even if the server cannot start (test: `touch` a normal file named `agent.sock` in the folder while the app is closed; delete it afterwards)
- [ ] Logs contain no JSON bodies and no environment values

**Do not:** use a TCP port or `localhost` listener; write a general web server; hold replies; show anything in the UI yet; change `~/.claude`.

**Cursor prompt**
```text
Read AGENTS.md and STEP-2-PLAN.md fully. Build only sub-step 2.3.
Add HookServer and scripts/fake-event.sh, set the two shell variables, and connect the server to AgentStore.
Reuse HookRequestReader, HookEvent and AgentStore from 2.1 and 2.2. Do not parse anything twice.
Hand the event to the main thread before replying, in arrival order. Every reply has an empty body.
Do not touch ~/.claude. No UI changes.
Build, run the tests, run scripts/build-app.sh, and give me the hand test table with what you could not check. Do not commit.
```

### 2.4 Status icons on tabs and pane headers

**Goal:** you can see the status.

**Files:** add `StatusIconView.swift`. Change `Theme`, `TabItem`, `TabButton`, `PaneLayoutView`, `PaneChromeView`, `WorkspaceController`.

**Behaviour**
- Follow section 5 exactly.
- `TabItem` gets `status: AgentStatus`. `TabButton.update` already skips equal items, so nothing redraws without a change.
- `PaneChromeView.update` gets a `status`. `PaneLayoutViewDelegate` gets one new question, `statusOf paneID`, next to `titleOf`.
- `WorkspaceController` sets `store.onChange` once and calls its existing `refreshUI()`. That does not rebuild panes or move the keyboard, because the layout and the focused pane are the same.
- Use `[weak self]` in the closure.
- When the status changes between No agent and another one, the title must move: call `needsLayout = true`.
- Tab reuse: a `TabButton` can show another pane later, so always set the icon from the item, also for No agent.

**Automatic tests:** in `AgentStatusTests`, every status except No agent has text, and all texts are different. (Icons are checked by eye.)

**Hand test** (type `F=~/Desktop/agent-terminal/scripts/fake-event.sh` in each new pane first). After `$F SessionEnd`, send `$F SessionStart` before other events; late events of an ended session are ignored on purpose.

| Do this | You should see |
|---|---|
| Open the app | Tabs look as before, with no icon |
| `$F SessionStart` | Grey circle: Ready |
| `$F UserPromptSubmit` | Blue dots: Working |
| `$F PermissionRequest '"tool_name":"Bash"'` | Yellow hand |
| `$F PermissionRequest '"tool_name":"AskUserQuestion"'` | Magenta question mark |
| `$F Stop`, then `$F StopFailure` | Green check, then red triangle |
| `$F SessionEnd` | No icon, and the title moves back |
| Split right, send events in each side | Each tab and each header shows its own icon |
| Open 12 tabs | Icon, short title and X do not overlap |
| Drag a tab by its icon; click on the icon | The tab moves or is selected; the window does not move |
| Hold the mouse on a tab | The tooltip shows title and status in words |
| Run `sleep 5; $F Stop` and type in another tab meanwhile | Your typing is not interrupted |

**Success criteria**
- [ ] Each status has a different shape and colour, on tab and header
- [ ] Rename, drag, close and reorder still work
- [ ] No text selection is lost in a terminal when a status changes
- [ ] All colours come from `Theme`; symbols are listed in one place only

**Do not:** animate; add a dot without a shape; hide the X or change tab sizes; change how Claude's own terminal title renames a tab; store status in a view for anything except drawing.

**Cursor prompt**
```text
Read AGENTS.md and STEP-2-PLAN.md fully. Build only sub-step 2.4. Section 5 is the exact design.
Use one StatusIconView for both the tab and the pane header.
Read the status from AgentStore through WorkspaceController.refreshUI. Do not add a second refresh path.
Do not change the tab strip layout, the drag code or WorkspaceModel.
Build, run the tests, run scripts/build-app.sh. List visual checks for me; do not claim you saw them. Do not commit.
```

### 2.5 Keys, viewing and a crashed agent

**Goal:** section 3.3 works in the app.

**Files:** change `WorkspaceController`, `AppDelegate`. Add a small `PaneKey` mapping from `NSEvent` in `Sources/AgentTerminal/Agents/`.

**Behaviour: keys**
- SwiftTerm's `keyDown` is `public`, not `open`, so `AgentTerminalView` **cannot** override it. Do not use `send(source:data:)` either: it also carries mouse reports and automatic terminal replies.
- Use one `NSEvent.addLocalMonitorForEvents(matching: .keyDown)`. It must always return the event unchanged, so typing is never affected.
- Act only if the event is for the main window and the first responder is the focused pane's `terminalView`. So keys in the rename box or the find bar do not count.
- Ignore the key if Cmd is held. Ignore it if `terminalView.hasMarkedText()` is true (you are choosing an accented or Asian character).
- Key codes: Return 36, number pad Enter 76, Esc 53. With Shift, Ctrl or Option they are `other`. Digits: `event.characters` is "1" to "9".
- For Return only: first ask `session.hasRunningCommand()`. If it is false and the status is not No agent, report "agent process is gone". Otherwise pass the key to the store.
- Remove the monitor when the controller goes away.

**Behaviour: viewing**
- "Viewed" is called for the pane that has the focus after: a click on its tab or pane, a focus shortcut, any other change of the focused pane, and `applicationDidBecomeActive`.
- Do **not** call it from `refreshUI`, or every status change would clear Done at once.
- A status change must never move the focus or bring the app to the front.

**Automatic tests:** the rules are tested in 2.2. Add missing cases if you find any.

**Hand test**

| Do this | You should see |
|---|---|
| In a pane with no icon, run `sleep 8; $F Stop`, go to another tab, wait | Green check on the first tab |
| Click the first tab | It becomes Ready |
| Run `sleep 8; $F Stop` and stay | Done shows, and stays until you press a key |
| Run `sleep 8; $F Stop`, switch to the browser, wait, come back | Done, then Ready |
| Run `$F PermissionRequest '"tool_name":"Bash"'`, then type `1` | Working. Delete the `1` afterwards. |
| Press Return at the empty prompt | No icon: no agent runs there. If it stays, see section 8, risk 6. |
| Make a pane show the yellow hand, focus another tab, type `1` there | The hand stays |
| Rename a tab and press Return in the box | No status changes |
| Use vim, arrows, Cmd+C, Cmd+V and accented letters | All work as before |

**Success criteria**
- [ ] All rows above give the expected result
- [ ] No key is lost, doubled or delayed
- [ ] Done is never cleared for a pane that did not get the focus, a key or a click

**Do not:** edit files in `.build`; use a *global* key monitor (it needs special permission); add a timer that checks processes; log which key was pressed.

**Cursor prompt**
```text
Read AGENTS.md and STEP-2-PLAN.md fully. Build only sub-step 2.5. Section 3.3 has the exact rules.
Use one local NSEvent key monitor that always returns the event. keyDown in SwiftTerm cannot be overridden.
The rules stay in AgentCore; the app only reports key, viewed or process gone.
Do not call "viewed" from refreshUI.
Build, run the tests, run scripts/build-app.sh, and give me the hand test table. Do not commit.
```

### 2.6 Rules for editing the Claude settings (temporary files only)

**Goal:** safe add and remove, fully tested. The real `~/.claude` is not touched and no menu exists yet.

**Files:** add `ClaudeHooks.swift`, `ClaudeSettingsFile.swift`, `ClaudeHooksTests.swift`, `ClaudeSettingsFileTests.swift`. Change `Log` (add `settings`).

**Behaviour**
- Section 4 is the exact specification.
- `ClaudeHooks` works on text only: state of a text, text with our entries, text without them. It throws a clear error enum: not JSON, not an object, `hooks` has a wrong shape.
- `ClaudeSettingsFile` gets the file URL and the current date through its functions or `init`. It has **no default URL**. So a test cannot touch your real file by mistake.
- It works in two steps: *prepare* (old bytes, new text, backup name) and *apply* (re-check, backup, write). The window in 2.7 shows the prepared result.
- It is in `AgentCore`, although it touches files, because the test target can only see `AgentCore`.

**Automatic tests** (each uses its own temporary folder and deletes it)
- `addsToEmptyObject`; `addsNextToExistingHooks` (example with `PreToolUse`, `PostToolUse`, `PostToolUseFailure` and two `SessionStart` groups, like your real file)
- `keepsKeyOrderNumbersSlashesAndUnicode`; `keepsFinalNewline`; `keepsUnknownKeysAndOddValues`
- `connectingTwiceChangesNothing`, also no second backup; `outdatedEntriesAreReplaced`
- `disconnectAfterConnectGivesTheSameText` (start text written with 2-space `JSON.stringify` style)
- `disconnectKeepsUserHooks`, also when the user added their hook to our group; `disconnectWithNothingOfOurs`
- `refusesBrokenJSON` for: empty file, cut text, comments, a list, `hooks` as a list, an event as an object. The file's bytes must be the same afterwards and there is no backup.
- `backupHasTheOldBytesAndPrivatePermissions`; `failedBackupStopsTheChange`; `existingBackupIsNeverOverwritten`
- `linkStaysALink`, and the real file is updated; `permissionsAreKept`
- `fileChangedMeanwhileIsNotOverwritten`; `missingFileInExistingFolder`; `missingFolderChangesNothing`
- `commandPrintsNothingAndSucceedsWithoutTheApp`: runs the real command with `/bin/sh -c`, both variables unset, and `{}` as input. Expect no output and exit code 0.

**Hand test:** run `ls -l ~/.claude/settings.json` before and after `swift test`. The date and size are the same.

**Success criteria**
- [ ] All tests pass and `~/.claude` is unchanged
- [ ] The text `/.claude` does not appear in `Sources/AgentCore` or `Tests`
- [ ] The marker `agent-terminal-hook` is one constant, also used as the request path

**Do not:** write the file with `JSONSerialization` or `JSONEncoder`; edit JSON with text search and replace; write your own JSON parser; add a menu.

**Cursor prompt**
```text
Read AGENTS.md and STEP-2-PLAN.md fully. Build only sub-step 2.6. Section 4 is the exact specification.
Use JavaScriptCore (JSON.parse and JSON.stringify) to edit the text, so key order is kept.
Work only in temporary folders. Never read or write the real ~/.claude, not even to look at it.
Write the named tests first. Run swift build and swift test.
End with the success criteria, each marked pass, fail or not checked. Do not commit.
```

### 2.7 Connect and Disconnect (this changes your real settings)

**Goal:** you can turn the connection on and off from the menu.

**Make your own backup first:** `cp ~/.claude/settings.json ~/Desktop/claude-settings-backup.json`

**Files:** add `ClaudeConnection.swift`. Change `AppMenu`, `AppMenuTarget`, `AppDelegate`.

**Behaviour**
- Two items in the "Agent Terminal" menu, after About: **Connect Claude Code…** and **Disconnect Claude Code…**. No shortcuts.
- Connect opens a window with: the full file path, the backup name, and the exact entries in a scrollable, selectable text box. Buttons: Connect, Cancel. Esc means Cancel. Nothing is written before you press Connect.
- If already connected, say so. If outdated, say that our old entries will be replaced. If the file is a link, show the real file too.
- Disconnect says what will be removed and has the buttons Disconnect and Cancel.
- After success say: "Restart Claude sessions that were already open." and "In a new folder, accept Claude's trust question first; hooks wait for it."
- On every problem, show one simple sentence, say that nothing was changed, and name the file. Never offer "replace the file".
- File work runs off the main thread. The windows open on the main thread. A second click while one is open must not start a second run.
- Log `info` for connected and disconnected, `error` for failures. Never log contents.
- Only this file knows `~/.claude/settings.json`. It is one constant.

**Automatic tests:** none new; the rules were tested in 2.6.

**Hand test**

| Do this | You should see |
|---|---|
| Connect, then Cancel | The file did not change: `diff ~/Desktop/claude-settings-backup.json ~/.claude/settings.json` prints nothing |
| Connect, then confirm | `diff` shows only added lines with our command (and commas) |
| `ls -l ~/.claude/settings.json*` | One new dated backup, `-rw-------` |
| Connect again | "Already connected", and no new backup |
| Start `claude` in the app and type `/hooks` | Our hooks and your old hooks are both listed |
| Start `claude` in your normal terminal and ask something | It works as before, with no hook errors |
| Disconnect | `diff` prints nothing. Your hooks are still there. |
| Connect again for sub-step 2.8 | Connected |

**Success criteria**
- [ ] Your four existing hook events are the same before and after
- [ ] Nothing is written without a click on the confirm button
- [ ] After Disconnect the file is the same as before

**Do not:** connect automatically at launch; ask for notification permission; edit project settings or `settings.local.json`; test on the real file from code or from the agent.

**Cursor prompt**
```text
Read AGENTS.md and STEP-2-PLAN.md fully. Build only sub-step 2.7.
Use ClaudeHooks and ClaudeSettingsFile from 2.6. Do not write new editing code.
You must not run Connect or Disconnect yourself and must not touch ~/.claude. I will do that by hand.
Show the exact change before writing. Cancel writes nothing.
Build, run the tests, run scripts/build-app.sh, and give me the hand test table. Do not commit.
```

### 2.8 Check with real Claude, then finish

**Goal:** prove the rules with real agents and fix what is different.

**Before you start**
- Practice folder: `mkdir -p ~/Desktop/agent-test && cd ~/Desktop/agent-test && git init`
- Start Claude with `claude --permission-mode default` and accept the trust question.
- Keep the log stream open. Write down the event order you see.

**These things are not certain. Check them first:**

| Question | How to check | If it is different |
|---|---|---|
| Does "No" at a permission prompt send an event? The docs say a denial that ends the turn sends `Interrupt` with reason `permission_denied`. | Ask for `touch a.txt`, choose No, read the log | Both cases end well: the key sets Working, the next event corrects it. If it stays Working, stop and report. |
| Does Esc in a question send `Interrupt`? | Ask for a multiple-choice question, press Esc | Same as above |
| Does `PostToolUse` arrive after you answer a question? | Answer one, read the log | If not, add a rule for Return and test it |
| Do `/help` or other built-in commands send `UserPromptSubmit` and never `Stop`? | Type `/help` | The tab may stay Working. Report it with the log. |
| Does `/branch` or `/fork` send `SessionStart` from a second session? | Try both in the practice folder | The tab may follow the wrong session. Report it with the log. |
| Does `Stop` list a dev server as a background task? | Ask Claude to run `sleep 60` in the background | See risk 1 |

**If a rule is wrong:** first add a failing test with the real event order, then fix `PaneAgent`, then correct the table in this file. Never fix it in a view.

**Finish:** tick step 2 in `PLAN.md`, correct the rows named in section 9, and remove code that nothing uses.

**Hand test:** the checklist below. **Success criteria:** every box below is ticked, or listed with its log.

**Do not:** start step 3; hide a wrong status with a delay or timer; use a project with real work.

**Cursor prompt** (only if something is wrong)
```text
Read AGENTS.md and STEP-2-PLAN.md fully. We are in sub-step 2.8.
This went wrong in a real session: <what you did, what you saw, what you expected>
Log lines: <paste>
First write a failing test in PaneAgentTests with this event order. Then fix the shared rule in AgentCore.
Update the table in section 3 if the rule changed. Do not add timers or special cases in views. Do not commit.
```

## 8. Final checklist, undo and risks

### 8.1 Final end-to-end checklist

- [ ] `swift test` passes; `swift build` has no new warnings
- [ ] Start Claude: Ready. Ask something: Working, then Done. Type: Ready.
- [ ] Ask "Use Bash to run: touch hello.txt": Waiting for permission. Say yes: Working, then Done.
- [ ] Ask for a command that runs 30 seconds and approve it: Working during the whole run
- [ ] "Ask me a multiple-choice question": Asking a question. Answer: Working.
- [ ] Press Esc while Claude works: Ready
- [ ] Ask Claude to use a subagent: the tab stays Working until the main agent is done
- [ ] Type `/compact`, `/clear` and `/resume`: the status stays sensible and later prompts still work
- [ ] Leave Claude with `/exit`: no icon. Start it again in the same pane: Ready.
- [ ] Ask Claude to run `claude -p "say hi"` with Bash: the tab stays Working
- [ ] Two agents side by side and one in another tab: three independent, correct statuses for a whole task
- [ ] Close a pane while Claude works: no crash, and the other tabs are unchanged
- [ ] Turn off Wi-Fi and ask something: Failed in the end (Claude may retry for some minutes first)
- [ ] Use Claude in your normal terminal: no errors and no delay
- [ ] Quit the app while Claude runs in your normal terminal: Claude is not affected
- [ ] Disconnect: your settings are the same as your own backup

### 8.2 Undo everything by hand

1. Quit the app with Cmd+Q. Hooks then do nothing, even if they are still in the file.
2. Best way: open `~/.claude/settings.json` and delete each group whose command contains `agent-terminal-hook`.
3. Or put a backup back. This also loses settings you changed since then:
   `cat ~/Desktop/claude-settings-backup.json > ~/.claude/settings.json` (`cat >` keeps a link; `cp` is also fine for a normal file)
4. Check that it is valid: `python3 -m json.tool ~/.claude/settings.json > /dev/null && echo OK`
5. Remove the socket folder: `rm -r ~/Library/Application\ Support/AgentTerminal`
6. Restart open Claude sessions. `/hooks` shows what is active.
7. To switch off hooks for one run: `claude --settings '{"disableAllHooks": true}'`. This also switches off your own hooks.

### 8.3 Open risks

1. **Long background tasks.** If Claude starts a dev server in the background, `Stop` can list it every time. The tab then shows Working and never Done. We keep the rule from `PLAN.md` for now. **Your decision before step 3:** should tasks of type `shell` and `monitor` count as Done? It matters for alerts and the queue.
2. **Several permission prompts at once.** After you answer the first, the tab may show Working while the second waits. `permission_prompt` corrects it, but only after about 6 seconds without typing.
3. **Another hook can stop a prompt.** If one of your other hooks blocks a prompt, no `Stop` may follow, and the tab stays Working until the next event.
4. **Forked or background sessions** may use the same pane id. See 2.8.
5. **Suspended Claude (Ctrl+Z)** while mid-turn stays the owner. A second Claude in that pane is ignored until the first ends.
6. **Killed Claude.** The icon stays until you press Return in that pane. If your zsh always keeps a helper process running, `hasRunningCommand` is always true and the icon stays until a new session starts. If Claude was mid-turn, close the tab.
7. **Hook delay.** Every tool call runs one short curl. If the app hangs, each event costs up to 2 seconds.
8. **Other settings places.** A different `CLAUDE_CONFIG_DIR`, `disableAllHooks` or company-managed settings can stop our hooks. `/hooks` in Claude shows the truth.
9. **Settings style.** If your file is not in the normal 2-space style, Connect also changes spacing. Keys made only of digits can move. The content stays the same, and there is a backup.
10. **Claude updates** can change events. Unknown ones are ignored, so the terminal keeps working. `Interrupt` needs Claude Code 2.1.335 or later; you have 2.1.358.

## 9. Where this plan differs from `PLAN.md`

| `PLAN.md` says | This plan | Reason |
|---|---|---|
| `SessionStart` always means Ready | Not for source `compact` | Docs: it also fires on automatic compaction, in the middle of work |
| A tab with several panes shows the most urgent status | Removed | Code: every pane has its own tab |
| Return, Esc or a number in a waiting pane sets Working | Only Esc for questions | A question can have 4 parts; `PostToolUse` comes at the end |
| Pressing No sends no event | Check first | Docs: a denial that ends the turn sends `Interrupt` with reason `permission_denied` |
| `PermissionRequest` always means waiting | Not in `dontAsk` mode | Docs: it also fires when Claude will refuse without asking |
| `PostToolUse` always means Working | Not when another agent is the one waiting | Subagents send this event too |
| `SessionEnd` means No agent | Only from the owner session | `/clear` and `/resume` end one session and start another |
| MCP prompts are "Waiting" | Shown as Asking a question | They ask you for input, not for permission |
| Hook command with plain `curl` | Adds `-q`, `-o /dev/null`, `--noproxy '*'` and the full path | Your curl and proxy settings must not change it |
| Restart open Claude sessions | Still advised | Docs: changes are "normally picked up automatically"; a restart is certain |
