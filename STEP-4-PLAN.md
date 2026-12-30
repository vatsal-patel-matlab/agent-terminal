# Step 4: Inbox and answers (detailed plan)

This file replaces the short "Step 4" text in `PLAN.md` while you build step 4. `AGENTS.md` still applies in full.
If this file and `PLAN.md` disagree, follow this file. The differences are in section 11.
Build one sub-step per Cursor chat, in order. Do its hand test before the next one.

**Finish step 3 first (3.2 to 3.9).** Step 4 uses its code: `StatusChange`, `AlertRule`, `AlertText`, `AlertController`, `AgentOverview`, `isOnScreen` and `openPane`. When this plan was written, that code did not exist yet. If a name is different in the real code, use the real name.

**This is the riskiest step.** Here the app can say "yes" to a command. Test only in `~/Desktop/agent-test`, never in a real project.

**Progress**
- 4.1: not done. The check is written, but it has not run with real Claude yet. **Nothing may be held or allowed before it passes.**
- 4.2: built and tested. By hand: "Update Claude Connection…" and the new list in the window.
- 4.3: rules built and tested. No screen uses them yet.
- 4.4 to 4.9: not started.

## Decisions needed from you

| # | Question | Recommendation | Needed before |
|---|---|---|---|
| D1 | May a notification have an **Allow** button? | **Yes, but only for short commands that you can read completely.** Everything else gets "Review", which opens the inbox. | 4.7 |
| D2 | How long may the app wait for your answer? | **About 10 minutes.** Then Claude shows its normal question in the tab, and nothing is lost. | 4.2 |
| D3 | Should the inbox have "Always allow"? | **Not now.** One wrong click would allow a command for ever. You can still choose it in the tab. | 4.5 |

If you give no answer, Cursor uses the recommendations.

## 1. Goal

You can answer agents without opening their tabs.

**In step 4**
- An inbox (Cmd+Shift+I) with every agent that waits for you.
- Allow or Deny a permission request. Deny can have a reason.
- Answer a question from Claude.
- Allow, Deny, Review and Answer buttons on notifications.
- Reply on a "Claude is done" notification. The text becomes the next prompt.

**Not in step 4:** Allow all, Always allow, automatic answers, editing a command before allowing it, approving plans, a prompt queue (step 5), answers after the app was restarted.

**Before:** Claude in tab 3 wants to run `npm test`. You open tab 3, read, press 1, and go back.

**After:** a notification shows "Run: npm test". You press Allow. Claude goes on, and you never left the browser.

**How it works**
1. Claude calls our hook with the request and waits for the hook to end.
2. The app does not answer at once. It keeps the connection open. We call this **holding**.
3. You press Allow or Deny. The app sends your decision through the open connection.
4. If you do nothing, open the tab, or anything goes wrong, the app sends an **empty** reply. This is a **release**. Claude then uses its own normal prompt.

## 2. Words used in this plan

| Word | Meaning |
|---|---|
| Hold | Keep the hook's connection open and wait for you |
| Release | Send an empty reply. It means "no decision", so Claude asks in the tab |
| Answer | Send Allow, Deny or the answers to a question |
| Held request | One request that is being held. It has its own id and belongs to one pane |
| On screen | As in step 3: app in front, window visible, pane in the selected group |

## 3. Safety rules for this step

These are more important than any feature. Every sub-step must keep them.

1. **Only a click or key press on that exact request can allow it.** No timer, no default, no "allow all".
2. **Any doubt means release.** Broken data, unknown tool shape, closed connection, app quits, time is up: no decision.
3. **One request, one answer.** The id is removed before the reply is sent. A second click finds nothing and does nothing.
4. **You see everything before Allow.** If the app cannot show the complete request, there is no Allow button.
5. **An old button never answers a new request.** Buttons use the request id, never only the pane.
6. **Plain Return never allows anything.**
7. The command, file text, question and answer are never logged and never written to a file.

## 4. What is held, and for how long

### 4a. Hold or not

The rule is in `AgentCore`. Read the rows from top to bottom; the first match decides.

| Situation | Hold? |
|---|---|
| The hook did not say that it can carry an answer (old connection, see 5.1) | No |
| The pane is not open, or the event is ignored by the owner rule of step 2 | No |
| The pane is on screen | No. You see Claude's own prompt. |
| `PermissionRequest` with `permission_mode` = `dontAsk` | No |
| `PermissionRequest` for `ExitPlanMode` or `AskUserQuestion` | No |
| `PermissionRequest` for any other tool | **Yes** |
| `PreToolUse` for `AskUserQuestion`, and the app can show all its questions (section 7) | **Yes** |
| `PreToolUse` for `AskUserQuestion`, anything else | No |
| 50 requests are already held | No. A limit against a broken program. |
| Every other event | No. Empty reply at once, as today. |

The status rules of step 2 do not change. A held request also makes the tab "waiting" and gives an alert.

### 4b. When a held request ends

| What happens | The app does |
|---|---|
| You press Allow, Deny or Send | Sends the answer, sets the status to Working |
| The pane comes on screen (tab click, notification click, app comes to the front) | Releases it. Claude's prompt appears in the tab. |
| 580 seconds are over | Releases it. The tab stays "waiting". |
| The connection closes (Esc in Claude, Claude was killed) | Removes it. Nothing is sent. |
| The pane closes or its shell ends | Releases and removes it |
| The Claude session ends or another session takes over the pane | Releases and removes it |
| An event shows that Claude went on without us (see below) | Releases and removes it |
| You quit the app | Releases all |
| The app crashes | macOS closes the connections. The hook ends without output, so Claude asks in the tab. |

**"Claude went on without us":** the hook has no tool id, so we cannot match a request exactly. Use this safe rule: a `UserPromptSubmit`, `Stop`, `StopFailure`, `Interrupt` or `SessionEnd` from the **main** agent of that session ends all held requests of the main agent in that pane. A `PostToolUse` ends nothing, because another tool that ran at the same time may have sent it.

The 580-second timer runs on the socket queue, not on the main thread. If the window hangs, Claude still gets its prompt back.

### 4c. Several requests in one pane

Subagents can ask at the same time. So one pane can have several held requests.
- The tab is "waiting" as long as **at least one** request is held or waits in the tab.
- After you answer one, the status becomes Working only if no other one waits.
- **This also fixes a known bug from step 2:** `PaneAgent` remembers only the first waiter. Change `waiter` to a set of waiters. Each `PermissionRequest` or question adds one; a `PostToolUse` or an answer from the same agent removes one.

## 5. The connection to Claude

### 5.1 The hook command

Today every hook throws away the reply (`-o /dev/null`) and stops after 2 seconds. An answer needs the opposite. So there are **two** commands:

| Events | Command | Hook `timeout` | `curl --max-time` |
|---|---|---|---|
| `PermissionRequest`, `PreToolUse` for `AskUserQuestion` | Prints the reply; sends the extra header `X-Agent-Can-Answer: 1` | 600 | 590 |
| All other events | As today: prints nothing | 5 | 2 |

- The answering command also has `--connect-timeout 2` and `--fail`, so an error page is never printed.
- Build both commands from one function. The shared parts exist once.
- **Why the header:** a Claude session that started before the update still uses the old command. It would throw your answer away, and the app would show "allowed" although Claude never heard it. Without the header the app never holds.
- `ClaudeHooks.state` already calls old entries `outdated`. **You must connect once more** after 4.2. The app says so (see sub-step 4.2).

### 5.2 The replies

Release: HTTP 200 with an empty body. The three answers:

```json
{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"allow"}}}
{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"deny","message":"Reason"}}}
{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"allow","updatedInput":{"questions":[...],"answers":{"Question text":"Chosen label"}}}}
```

- Without a reason, leave `message` out. Never send `updatedInput` or `updatedPermissions` with Allow: the app does not change the command or any rule.
- For a question, take the whole original `tool_input` and only add `answers`. So unknown fields are kept.
- Always build JSON with `JSONSerialization` or `Codable`, never with text pieces.

### 5.3 Facts from the docs, and what is still unknown

| Fact | Source |
|---|---|
| A hook that times out gives no decision; Claude goes on normally | Hooks docs, "Timeouts" |
| All hooks for an event run in parallel. For `PreToolUse` the strictest decision wins: `deny`, `defer`, `ask`, `allow` | "PreToolUse decision control" |
| An Allow cannot go against a deny rule in your settings | "PermissionRequest decision control" |
| `PermissionRequest` has no `tool_use_id` | "PermissionRequest input" |
| Several choices in one answer are joined with commas | "AskUserQuestion" |
| No `PermissionRequest` for network questions of the sandbox | "PermissionRequest" |

**Unknown, 4.1 must find out:**
- Does Claude show its own prompt already **while** the hook waits, or only after it ends?
- After Esc, does our `curl` really stop, or does it live on?

The rules in section 4 are correct in both cases. Only the hand tests look different.

## 6. What the inbox shows

### 6.1 The window

One separate panel, "Inbox", Cmd+Shift+I. The same shortcut or Esc closes it. Left: the list. Right: the details.

```text
+------------------------+-------------------------------------------+
| || hobson · api        |  Claude wants to run a command            |
|    Run: npm test   2m  |  hobson · api server                      |
|                        |  ~/Desktop/hobson                         |
| >_ shop · Tab 2        |                                           |
|    Tea or coffee?  40s |  npm test -- --watch=false                |
|                        |                                           |
| || docs · Tab 4        |                                           |
|    Open tab        10s |  [Open tab]        [Deny...]  [Allow]     |
+------------------------+-------------------------------------------+
```

- The marks and colours come from `StatusMark`. The row's place text comes from the same function as the notification.
- Empty: "Nobody is waiting for you."
- SwiftUI for the content, as `AGENTS.md` says. An `NSPanel` holds it.
- Opening the inbox never releases a request of a pane that is not on screen.

### 6.2 Which rows, and in which order

1. Every held request is one row.
2. A pane that waits but has no held request (released, plan, old connection) is one row with only "Open tab".

The longest wait is on top. New rows come in at the bottom, so nothing moves under your mouse. For the wait time, `HeldRequest` keeps the time it arrived; pass the clock in, so tests need no waiting. Rows of kind 2 show no time.

### 6.3 The details of a request

| Tool | Shown | Never hide |
|---|---|---|
| `Bash` | The full `command` in a fixed-width font; `description` below it, marked "Claude says" | Every other field, for example `dangerouslyDisableSandbox` |
| `Edit` | The full path, then the old text in red and the new text in green, with `-` and `+` | `replace_all` |
| `Write` | The full path and the full new text | |
| `WebFetch` | The full address | `prompt` |
| Everything else, also MCP tools | The tool name and all of `tool_input` as readable JSON | |

- Any field that the special view does not know is listed below as JSON. So nothing is ever hidden.
- **Invisible characters:** control characters, zero-width characters and text-direction characters are shown as codes such as `⟨U+202E⟩`. Otherwise a command could look different from what it does. New lines and tabs stay normal.
- Long lines wrap. Long text scrolls. Nothing is cut with "…" in the details.
- If the input is not an object, or its text is longer than 200,000 characters: no Allow, only Deny and "Open tab".
- The folder is `cwd` from the event.

### 6.4 Keys

| Key | Does |
|---|---|
| Up, Down | Move in the list |
| Cmd+Return | Allow. For a question: Send. |
| Cmd+Delete | Deny. Opens a text field for the reason; Return there sends it, also when empty. |
| Cmd+O | Open tab |
| Return | Nothing |
| Esc | Closes the reason field first, then the inbox |

**Against wrong clicks:** after an answer the next row is selected, but its Allow button stays off for 0.6 seconds. A key that is held down (`isARepeat`) is ignored. So a double click can never allow two things.

### 6.5 After the click

- The row goes away at once. The status becomes Working.
- If the request is already gone: "No longer waiting" for a moment, and nothing is sent.
- If the connection breaks while sending: the same text. The tab then shows the truth.

## 7. Questions from Claude

`tool_input.questions` has 1 to 4 questions. Each has `question`, `header`, `options` (with `label` and `description`) and maybe `multiSelect`.

- Show all questions of one request on one page. One choice: round buttons. Several choices: check boxes.
- Below the options there is always "Other" with a text field.
- **Send** is on only when every question has an answer. "Other" needs text.
- One answer is the label. Several labels are joined with `, ` in the order they are shown. "Other" sends the typed text.
- There is no Deny for a question. "Open tab" lets you answer in Claude.

**The app cannot show it, so it does not hold it,** if: there are no questions or more than 4; a question has no text or no options; two questions have the same text (the answers use the text as key); two options of one question have the same label; a type is wrong.

## 8. Notifications

### 8.1 Buttons

| Alert | Buttons | A click on the text |
|---|---|---|
| Permission, held, short (8.2) | Allow, Deny | Opens the tab |
| Permission, held, not short | Review | Opens the tab |
| Question, held | Answer | Opens the tab |
| Waiting, but not held | none | Opens the tab |
| Claude is done | Reply (with a text field) | Opens the tab |
| Claude stopped with an error | none | Opens the tab |

- Review and Answer open the inbox with that request selected.
- **One trap:** Review brings the app to the front. If that pane is in the selected group, it is now on screen and its request is released. Then do not open the inbox; the prompt is already in front of you.
- Allow, Deny and Reply do **not** bring the app to the front.
- The buttons are four fixed categories, registered once at the start. The request id is in `userInfo`. It is untrusted text; an unknown id does nothing.
- Allow, Deny and Reply use `.authenticationRequired`, so nobody can press them on a locked Mac. Deny also uses `.destructive`.
- One pane has one notification (step 3). With several held requests it shows the oldest one. After an answer, show the next one, without a sound.
- When a request is released because the time is up, its notification stays. A late Allow finds no request: open the tab, where the real prompt is.

### 8.2 When may a notification have Allow?

All of these must be true. The rule is in `AgentCore`.

1. The tool is `Bash`.
2. `tool_input` has only the fields `command`, `description` and `timeout`.
3. The command has one line and at most 80 characters.
4. The command has no control, zero-width or text-direction characters.
5. The text on the notification is **exactly** `Run: ` plus the command. Nothing was cut or cleaned.
6. macOS shows the text: `showPreviewsSetting` is not `.never`.

80 characters is a guess for "fits on the banner". **Check in 4.7** with a command of exactly 80 wide letters (`W`). If the banner cuts it, make the number smaller.

### 8.3 Reply on "Claude is done"

Reply and, later, the prompt queue use one function: `sendPrompt(_ text:, to pane:)`.

It sends only if **all** are true; the rule is in `AgentCore`:
- The pane is open and its status is Done or Ready.
- A program runs in the pane's shell (`hasRunningCommand`). Otherwise the text would go to zsh **as a command**.
- Claude has bracketed paste on (`terminal.bracketedPasteMode`). This is one more sign that Claude reads the input.
- You have not typed anything in this pane since the last Return. Otherwise your half text and the reply would mix.
- The text is not empty after removing spaces at the ends.

How it sends:
1. Remove all control characters except new line and tab. This matters: `ESC[201~` in the text would end the paste early.
2. Send `ESC[200~`, the text and `ESC[201~` as one block.
3. Send Return separately, a short moment later. **Check first:** how long Claude needs (start with 0.1 seconds).

If it may not send: bring the app to the front with that pane, and show a small window with the reason and your text, so that you can copy it. Your text is never lost and never sent twice.

## 9. Sub-steps

Before each hand test: `swift test`, `./scripts/build-app.sh`, **Cmd+Q in the running app**, then `open dist/AgentTerminal.app`.
Logs: `log stream --level debug --predicate 'subsystem == "dev.agentterminal.app"'`
Commit after each sub-step that passes.

Real tests use a practice folder and normal mode, because auto mode rarely asks:

```bash
mkdir -p ~/Desktop/agent-test && cd ~/Desktop/agent-test && claude --permission-mode default
```

### 4.1 Can we hold a request? (throwaway check)

**Goal:** know how the real Claude behaves before we build anything. Agent Terminal does not change.

**Files:** only in `~/Desktop/hold-check`, deleted afterwards: `hold.sh`, `settings.json`, `README.md`.

**Behaviour**
- `hold.sh` saves its input to a file with the time, then waits up to 120 seconds for a file `answer.json`. If it appears, print it, delete it and exit 0. If not, exit 0 without output.
- It waits with a child program, as our `curl` will be. It writes to `log.txt` when it starts, ends, or gets a signal.
- `settings.json` has it for `PermissionRequest` and for `PreToolUse` with matcher `AskUserQuestion`, `timeout` 600. Start with `claude --settings ~/Desktop/hold-check/settings.json --permission-mode default`. **`~/.claude` is not touched.** Your normal hooks still run too; that is fine.
- `README.md` has the copy commands for each answer from 5.2.

**Hand test**

| Do this | Write down |
|---|---|
| "Use Bash to run: touch a.txt". Do nothing for 10 seconds. | Is Claude's own prompt already on the screen? |
| Now give the Allow answer | Is `a.txt` made? Does the prompt go away? |
| The same with `b.txt` and Deny with the reason "use c.txt" | No `b.txt`; does Claude mention the reason? |
| The same, and wait 120 seconds | Claude's normal prompt works |
| The same, and press Esc while it waits | Does `log.txt` show that the script and its child ended? Look also with `ps`. |
| If Claude's prompt is visible while it waits: answer it there with 1 | Does the script end? |
| "Ask me one multiple-choice question", give the question answer | Does Claude go on with your answer, without its own question? |
| After that answer | Is there also a `PermissionRequest` for `AskUserQuestion`? |
| "Use two subagents, each runs one touch command with Bash" | Do two scripts wait at the same time? |

**Success criteria**
- [ ] **PASS:** Allow, Deny, no answer and the question all work with real Claude
- [ ] The two unknowns of 5.3 are answered and written into that section
- [ ] **FAIL:** an answer is ignored, or Claude is stuck after "no answer". Then stop and tell the user. Do not build 4.2.

**Cursor prompt**
```text
Read AGENTS.md and STEP-4-PLAN.md fully. Build only sub-step 4.1.
Make the throwaway check in ~/Desktop/hold-check. Do not change the agent-terminal folder and do not touch ~/.claude.
You cannot see what Claude shows. Do not claim it works.
Give me the exact commands and the hand test table to fill in. Then stop. I will tell you PASS or FAIL with my notes.
```

### 4.2 A connection that can carry an answer

**Goal:** the hooks can bring an answer back. The app still replies empty at once, so nothing changes for you.

**Files:** `HookEvent.swift` (constant for the header), `HookRequestReader.swift` (reads the header), `ClaudeHooks.swift`, `ClaudeConnection.swift`, `AppMenu.swift`, `HookServer.swift` (only so that it compiles), and their tests.

**Behaviour**
- Section 5.1 is the exact specification.
- `HookRequestReader.Result.complete` also gives `canAnswer: Bool`. Only the exact value `1` is true.
- Use the existing constants of `AgentTerminalHook` in the command. Today the text `agent-terminal-hook` is typed again there; fix that.
- **The Connect window shows only our entries,** not the whole settings file. Today it shows everything, also private values. List: event, matcher, command.
- At the start the app reads the settings file once, off the main thread. If the state is `outdated`, the menu item is called **"Update Claude Connection…"**. No window opens by itself. The app never writes without your click.
- After the update, sessions that are already open must be started again. Say this in the message, as today.

**Automatic tests**
- `answeringEventsUseTheAnsweringCommand`; `otherEventsPrintNothing`; `answeringTimeoutIsLongerThanCurl`
- `oldEntriesAreOutdated` with the entries of today; `updatingReplacesOnlyOurEntries`
- `answeringCommandPrintsTheReply` and `printsNothingWithoutTheApp` and `printsNothingForAnErrorReply`: run the real command against a small test socket in a temporary folder
- `headerMissingOrWrongMeansCannotAnswer`

**Hand test**

| Do this | You should see |
|---|---|
| Open the app, look at the Agent Terminal menu | "Update Claude Connection…" |
| Choose it | A list with only our 11 entries |
| Confirm, then `diff` the backup with the new file | Only our entries are different |
| Start Claude again and use it for a few minutes | Icons and alerts as before; no waiting, no error |
| Quit the app, use Claude in another terminal | Claude is not slower and shows no hook error |

**Success criteria**
- [ ] All rows and tests pass
- [ ] No text of another setting is visible in the window

**Do not:** hold anything yet; change entries that are not ours; write the settings file without a click.

**Cursor prompt**
```text
Read AGENTS.md and STEP-4-PLAN.md fully. My notes from 4.1: <paste>. Build only sub-step 4.2. Section 5.1 is the exact specification.
Write the named tests first. Tests use temporary folders only.
You must not run Connect, Update or Disconnect, and must not touch ~/.claude. I do that by hand.
Every request still gets an empty reply at once.
Run swift build, swift test and scripts/build-app.sh. End with the success criteria, each marked pass, fail or not checked. Do not commit.
```

### 4.3 The rules, without UI

**Goal:** all decisions exist and are tested. Nothing visible changes.

**Files**

| File | Its one job |
|---|---|
| `Sources/AgentCore/Inbox/ToolRequest.swift` | Reads tool name, input and folder; gives the parts to show (6.3) |
| `Sources/AgentCore/Inbox/VisibleText.swift` | Shows invisible characters as codes; tells if a text has any |
| `Sources/AgentCore/Inbox/QuestionForm.swift` | Reads questions, checks them, and builds the answers (7) |
| `Sources/AgentCore/Inbox/ClaudeReply.swift` | The replies of 5.2 as bytes |
| `Sources/AgentCore/Inbox/HoldRule.swift` | The table in 4a |
| `Sources/AgentCore/Inbox/HeldRequests.swift` | The list of held requests: add, take one, take all of a pane, order |
| Change: `PaneAgent.swift` | A set of waiters (4c) and `answered(by:)` |

**Behaviour**
- `HeldRequests` holds data only, no connections. "Take" gives the request **and** removes it. A second "take" with the same id gives `nil`. This one function is how rule 3 of section 3 is kept.
- `HeldRequest`: id, pane, session id, agent id, arrival time, and either a `ToolRequest` or a `QuestionForm`.
- `answered(by:)` removes that waiter. The status becomes Working only if no waiter is left.
- `VisibleText` is also used by the notification rule in 4.7. There is only one list of dangerous characters.

**Automatic tests**
- `everyHoldRow` (each row of 4a)
- `takingTwiceGivesNothing`; `takingAPaneLeavesOthers`; `longestWaitFirst`; `limitOfFifty`
- `mainAgentEventEndsOnlyMainAgentRequests`; `postToolUseEndsNothing`
- `allowHasNoExtraFields`; `denyWithAndWithoutReason`; `quotesNewLinesAndEmojiInAReason`
- `questionReplyKeepsUnknownFields`; `severalChoicesAreJoinedInOrder`; `otherSendsTheTypedText`
- `questionsWeCannotShow` (each reason in section 7)
- `unknownFieldsAreAlwaysShown`; `directionAndZeroWidthCharactersBecomeCodes`; `hugeInputCannotBeAllowed`; `inputThatIsNotAnObject`
- `twoWaitersNeedTwoAnswers`; `answerFromAnotherAgentRemovesNothing`; all existing `PaneAgent` tests still pass

**Hand test:** `swift test` passes, and the app works as before.

**Success criteria**
- [ ] Every row of 4a, 4b, 6.3 and 7 has a test where a rule decides it
- [ ] No AppKit, no timers and no logs with content in `AgentCore`

**Do not:** build UI; hold connections; change a status rule except the waiters.

**Cursor prompt**
```text
Read AGENTS.md, STEP-2-PLAN.md and STEP-4-PLAN.md fully. Build only sub-step 4.3. Sections 3, 4, 5.2, 6.3 and 7 are the exact specification.
Write the named tests first. Pure AgentCore code, no UI, no connections.
If a field name in https://code.claude.com/docs/en/hooks.md is different from the plan, stop and tell me.
Update the waiter text in STEP-2-PLAN.md section 3.
Run swift build and swift test. End with the success criteria, each marked pass, fail or not checked. Do not commit.
```

### 4.4 Hold and release

**Goal:** requests are really held, and Claude always gets its own prompt back. You cannot answer yet. This is on purpose: first we prove that nothing gets stuck.

**Files:** add `Sources/AgentTerminal/Inbox/RequestController.swift`. Change `HookServer`, `WorkspaceController`, `AppDelegate`, `AgentStore`, `Log` (category `inbox`), `scripts/fake-event.sh` (option for the answer header and a longer time).

**Behaviour**
- `HookServer` passes a complete request on with a **reply handle**: "send these bytes once, or empty". A second call does nothing. The handle also reports "connection closed".
- `RequestController` (`@MainActor`) is the only place that knows held requests and their handles. It uses `HoldRule` and `HeldRequests`. It has: `release(pane)`, `releaseAll()`, and later `answer(id, …)`.
- The 5-second limit of `HookConnection` stays for reading the request. When a request is complete and held, the 580-second limit replaces it. It runs on the socket queue and sends the empty reply itself.
- While a request is held, keep reading the connection. An end or an error means "closed". Extra bytes are ignored.
- The "looked at" code of step 3 (`refreshAfterUserFocus`, window visible again) also calls `release` for every pane on screen. Do not add a second check for "on screen".
- Quit: `applicationWillTerminate` releases all **before** the server stops, and waits at most 0.5 seconds for the bytes to leave.
- Log only: pane, request id, "held", "released" and the reason.

**Automatic tests:** the rules are in 4.3. Add tests for the reply handle if it can be tested without a real socket: `replyIsSentOnce`.

**Hand test** (real Claude in tab 1; then go to tab 2)

| Do this | You should see |
|---|---|
| Ask for `sleep 3 && touch a.txt` and go to tab 2 at once | An alert. The log says "held". |
| Open tab 1 | "released" in the log. Claude's normal prompt is there. Press 1: it works. |
| The same, but stay in tab 1 | Never held. The normal prompt comes at once. |
| The same, then click the notification | Tab 1 with the normal prompt |
| The same, then press Cmd+Q | Claude is closed with the app. Nothing was approved: no file. |
| The same, then `kill -9` the app from another terminal | No file |
| Hold one with `fake-event.sh`, then stop it with Ctrl+C | "closed" in the log |
| Hold one and wait 10 minutes in the browser | "released, time is up". The normal prompt works. |
| Ask for a plan (`/plan`) and go away | Never held |

**Success criteria**
- [ ] In every row Claude can go on. It never stays stuck.
- [ ] No file is ever made without your key press in Claude
- [ ] Switching tabs is as fast as before

**Do not:** add Allow or Deny anywhere yet, also not for testing.

**Cursor prompt**
```text
Read AGENTS.md and STEP-4-PLAN.md fully. Build only sub-step 4.4. Section 4b is the exact specification.
RequestController is the only owner of held requests. Use the existing isOnScreen and the one "looked at" place from step 3.
There must be no way to allow or deny yet. Every held request ends with an empty reply.
Do not touch ~/.claude. Build, run the tests, run scripts/build-app.sh.
Give me the hand test table with what you could not check. Do not commit.
```

### 4.5 The inbox with Allow and Deny

**Goal:** you can allow or deny from one window.

**Files:** add `Inbox/InboxPanel.swift` (the panel), `Inbox/InboxView.swift` (list), `Inbox/RequestDetailView.swift` (details). Change `RequestController` (`answer`), `AppMenu` (Inbox, Cmd+Shift+I, in the View menu), `MenuBarItem` (a row "Open Inbox"), `AppDelegate`.

**Behaviour**
- Section 6 is the exact design.
- `RequestController.answer(id, decision)` is **the only function** that sends an answer. It takes the request out of `HeldRequests`, sends the bytes, and tells `AgentStore` that this agent was answered. The notification goes away because the status changes (step 3).
- It returns `sent` or `noLongerWaiting`. The view shows the second one.
- "Open tab" uses `openPane` from step 3.
- The inbox reads the list. It keeps no copy of a request, only the selected id.
- VoiceOver: each row says what, where and how long. Allow is spoken as "Allow: " and the first 100 characters of the command.

**Hand test**

| Do this | You should see |
|---|---|
| Ask for `touch a.txt`, go to tab 2, Cmd+Shift+I | The row and the full command |
| Press Return | Nothing happens |
| Press Allow | The file is made, the row is gone, the tab is Working |
| Ask for `touch b.txt`, Deny with the reason "use c.txt" | No `b.txt`; Claude mentions the reason |
| Two tabs wait. Double-click Allow fast on the first. | Only the first is allowed |
| Ask Claude to change one word in a file | Old and new text, and the full path |
| Ask for a command with 60 lines | You can scroll through all of it |
| A request waits, press Esc in Claude (open the tab for this) | The row is gone |
| Inbox open; open the waiting tab with the mouse | The row now says only "Open tab" |
| Ask for a plan | Only "Open tab" |
| Two subagents ask at the same time | Two rows. After one answer the tab still waits. |
| Do everything with the keyboard only | It works |

**Success criteria**
- [ ] The file system shows exactly what you allowed, nothing more
- [ ] Plain Return and a held key never allow
- [ ] Every field of a request can be seen before Allow
- [ ] No command in the log

**Do not:** add Allow all, Always allow, or an "allow and next" shortcut; edit the command; keep a history.

**Cursor prompt**
```text
Read AGENTS.md and STEP-4-PLAN.md fully. Build only sub-step 4.5. Sections 3 and 6 are the exact specification.
RequestController.answer is the only function that sends an answer, and it needs the request id.
SwiftUI for the content, NSPanel for the window. Use StatusMark, the place text of step 3 and openPane. Do not write them again.
Questions still show only "Open tab"; they come in 4.6.
Build, run the tests, run scripts/build-app.sh. List visual checks for me; do not claim you saw them. Do not commit.
```

### 4.6 Answer questions

**Goal:** you can answer Claude's questions in the inbox.

**Files:** add `Inbox/QuestionDetailView.swift`. Change `RequestDetailView` (chooses the view) and `RequestController` (one more kind of answer).

**Behaviour**
- Section 7 is the exact specification. All checks and the reply are already in `QuestionForm`.
- Your half-finished choices stay while you look at another row. They are gone when the request ends.
- After an answer Claude may still send a `PermissionRequest` for `AskUserQuestion`. The rule in 4a never holds it. **Check in 4.1 what really comes,** and that the tab does not stay "Asking a question" after your answer.

**Hand test**

| Do this | You should see |
|---|---|
| "Ask me one question: tea or coffee?" and go to tab 2 | The question in the inbox |
| Choose tea, Send | Claude goes on with tea; the tab is Working |
| "Ask me three questions at once, one with several choices" | All three on one page. Send is off until all have an answer. |
| Choose two boxes | Claude knows both |
| Choose Other and type `green "tea", hot 🍵` | Claude gets exactly this text |
| Start to answer, then open the tab | Claude's own question is there and works |

**Success criteria**
- [ ] Every row works with real Claude
- [ ] The question and the answer are not in the log

**Do not:** choose an answer in advance; send by itself when one option is clicked.

**Cursor prompt**
```text
Read AGENTS.md and STEP-4-PLAN.md fully. My notes from 4.1 about questions: <paste>. Build only sub-step 4.6. Section 7 is the exact specification.
Use QuestionForm for all checks and for the reply. The view decides nothing.
Build, run the tests, run scripts/build-app.sh, and give me the hand test table with what you could not check. Do not commit.
```

### 4.7 Buttons on notifications

**Goal:** answer a short request without leaving your app.

**Files:** add `Sources/AgentCore/Alerts/AlertButtons.swift` and its tests. Change `AlertController`, `AppDelegate`, `RequestController`, `InboxPanel` (open with one request selected).

**Behaviour**
- Sections 8.1 and 8.2 are the exact specification. `AlertButtons` decides which set of buttons an alert gets.
- The order matters: the request must be held **before** the notification is shown, so that its id is known.
- `didReceive` looks at the action id and the request id. Allow and Deny call `RequestController.answer`. Unknown ids do nothing. Always call the completion handler.
- Deny on a notification has no reason.
- The rule from step 3 "one notification per pane" stays.

**Automatic tests**
- `everyButtonRow` (8.1); `allowOnlyForShortPlainCommands` (each point of 8.2, one test case each)
- `eightyCharactersYesEightyOneNo`; `cleanedTextMeansReview`; `unknownFieldMeansReview`; `hiddenPreviewsMeanReview`

**Hand test**

| Do this | You should see |
|---|---|
| `touch a.txt`, go to the browser, press Allow on the banner | The file is made. The browser stays in front. |
| `touch b.txt`, press Deny | No file; Claude goes on |
| A command with 80 letters `W` | You can read all of it. If not, make the number smaller. |
| A long command, or one with two lines | Review, not Allow |
| Press Review | The inbox, with this request selected |
| A question | Answer opens the inbox |
| Allow in the inbox, then look for the notification | It is gone |
| Let the time run out (10 minutes), then press the old Allow | The tab opens with Claude's prompt. Nothing was allowed. |
| Lock the Mac, press Allow on the lock screen | The Mac wants your password first |
| Two subagents ask in one tab | One notification. After Allow, the next one comes without a sound. |

**Success criteria**
- [ ] Allow never appears if any part of the command is hidden
- [ ] An old notification never allows a new request
- [ ] The app does not come to the front for Allow and Deny

**Do not:** put the answers of a question on the buttons; put the command or the pane alone in `userInfo` as the thing to allow.

**Cursor prompt**
```text
Read AGENTS.md and STEP-4-PLAN.md fully. D1: <yes or no>. Build only sub-step 4.7. Sections 3, 8.1 and 8.2 are the exact specification.
If D1 is no, every permission alert gets Review and Deny, never Allow.
Buttons work with the request id only. Use RequestController.answer; do not send an answer anywhere else.
Write the named tests first. Build, run the tests, run scripts/build-app.sh.
Give me the hand test table with what you could not check. Do not commit.
```

### 4.8 Reply on "Claude is done"

**Goal:** give the next task from the notification.

**Files:** add `Sources/AgentCore/Agents/PromptRule.swift` (may it send, and the clean text) with tests, and `Sources/AgentTerminal/Terminal/PromptSender.swift`. Change `AlertController`, `TerminalPaneSession`, `WorkspaceController`, `AgentStore` or `PaneAgent` (remembers "you typed something").

**Behaviour**
- Section 8.3 is the exact specification.
- "You typed something" becomes true with any key that is not Return, Esc or a Cmd key, and with a paste. It becomes false with Return and with `UserPromptSubmit`.
- The status changes to Working only when Claude sends `UserPromptSubmit`, not when we send the text.

**Automatic tests**
- `sendsOnlyWhenEveryConditionIsTrue` (one case for each condition)
- `escapeSequencesAreRemoved` (with `ESC[201~`); `newLinesStay`; `onlySpacesIsNotSent`
- `typingBlocksAReply`; `returnClearsTheDraft`

**Hand test**

| Do this | You should see |
|---|---|
| Wait for a Done alert, press Reply, type "now say hello" | Claude starts with exactly this text |
| A reply with an emoji and quotes | It arrives correctly |
| Type half a sentence in Claude, go away, use Reply on an old Done alert | Not sent. A window shows the reason and your text. |
| `/exit` Claude after the Done alert, then try Reply | Nothing goes to zsh |
| Close the tab, then try Reply | The notification is gone, or the window shows your text |

**Success criteria**
- [ ] A reply never reaches the shell as a command
- [ ] A text is never lost and never sent twice

**Do not:** build a queue; send while Claude is working; use the clipboard.

**Cursor prompt**
```text
Read AGENTS.md and STEP-4-PLAN.md fully. Build only sub-step 4.8. Section 8.3 is the exact specification.
One sendPrompt function; step 5 will use it too. The conditions are in AgentCore with tests.
Check bracketedPasteMode and send in .build/checkouts/SwiftTerm first.
Build, run the tests, run scripts/build-app.sh, and give me the hand test table with what you could not check. Do not commit.
```

### 4.9 Check with real Claude, then finish

**Goal:** you trust the buttons.

Do the checklist in 10.1 in `~/Desktop/agent-test`. If something is wrong: first a failing test, then fix the shared rule, then correct the table in this file. Never fix a rule in a view.

**Finish:** tick step 4 in `PLAN.md`, correct the rows named in section 11, delete `~/Desktop/hold-check`, remove code that nothing uses.

**Cursor prompt** (only if something is wrong)
```text
Read AGENTS.md and STEP-4-PLAN.md fully. We are in sub-step 4.9.
This went wrong: <what you did, what you saw, what you expected>
Log lines: <paste; check first that they contain nothing private>
If something was allowed that I did not allow, stop everything else and explain that first.
Write a failing test, then fix the shared rule. Do not commit.
```

## 10. Final checklist and undo

### 10.1 Checklist

- [ ] `swift test` passes; `swift build` has no new warnings
- [ ] Three agents wait: allow one, deny one, answer one, without opening their tabs
- [ ] The files in the practice folder are exactly what you allowed
- [ ] Allow twice, fast: only one request is allowed
- [ ] Open a waiting tab: Claude's prompt works
- [ ] Quit, `kill -9`, 10 minutes, Esc: nothing is allowed and Claude is never stuck
- [ ] Old notification after an answer: nothing happens except that the tab opens
- [ ] Long, two-line and strange commands: Review, not Allow
- [ ] A command with an invisible character shows its code
- [ ] A Claude session from before the update: alerts work, no Allow, only "Open tab"
- [ ] Claude in another terminal (not Agent Terminal) works as before
- [ ] Search the saved log for a command, a question, an answer and a reply: no hits

### 10.2 Undo or turn off

- **No answers from the app:** Disconnect in the menu. Status and alerts stop too.
- **Go back to step 3:** return to the git commit before 4.2, build, and use Connect once more. The old app sees the new entries as `outdated` and replaces them.
- Your settings backup is beside `~/.claude/settings.json`.

## 11. Where this plan differs from `PLAN.md`

| `PLAN.md` says | This plan | Reason |
|---|---|---|
| 4a, 4b, 4c | Nine small sub-steps | Each fits one Cursor chat. Holding is proved before Allow exists. |
| A late click shows "No longer waiting" | In the inbox yes; from a notification the tab opens | The real prompt is in the tab |
| Notifications have Answer | Answer opens the inbox | Choices with explanations do not fit on buttons |
| Allow if the whole command fits | Only `Bash`, one line, 80 characters, known fields | "Fits" must be a rule that a test can check |
| The hook timeout is changed | Also a new header | An old session would lose your answer |
| Nothing about reconnecting | "Update Claude Connection…" | The entries change, so you must confirm once |
| Release a question, then do not hold its `PermissionRequest` | `AskUserQuestion` is never held as a `PermissionRequest` | Simpler, and the same result |

## 12. Open risks

1. **Two unknowns about Claude** (5.3). 4.1 answers them. Without a PASS, do not go on.
2. **A new Claude version can change hooks.** Then the app may not get an answer through. It fails safely: Claude asks in the tab. Repeat 4.1 after a big update.
3. **`claude -p` in a pane.** It cannot ask you by itself. With the hook it may now wait up to 10 minutes for your answer instead of refusing at once.
4. **Another hook of yours** can also decide. For questions the strictest decision wins, so your Allow may have no effect.
5. **A killed `curl` that lives on.** Then the row stays in the inbox until another event or the time limit removes it. A click on it does nothing bad: Claude no longer listens.
6. **The Mac sleeps** while a request is held. The time limits may be late. After waking, open the tab if something looks stuck.
7. **Reply timing.** Return is sent a moment after the text. If Claude is slow, the text may stay in its input without being sent. You see it in the tab.
8. **You can still allow something bad.** The app shows everything, but it does not judge a command.
