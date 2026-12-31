# Agent Terminal: version 1 plan

A Mac terminal for running several Claude Code agents at once. It tells you which agent needs you and lets you answer without hunting for the tab. "Agent Terminal" is a working name.

Status on 2026-12-31: steps 1 to 5 are built. The user tried steps 4 and 5 and said they mostly work; the full hand-test tables were not confirmed (see `STEP-4-PLAN.md` and `STEP-5-PLAN.md`). Coding rules are in `AGENTS.md`.

## What is in version 1

| # | Feature | Step |
|---|---|---|
| 1 | Status on every tab: working, waiting for permission, asking a question, done, failed | 2 |
| 2 | Mac notification when an agent finishes or gets stuck; clicking it opens that tab | 3 |
| 3 | Smart alerts: silent if you are looking at that tab, different sounds for "done" and "needs you" | 3 |
| 4 | "Next waiting agent" shortcut | 3 |
| 5 | Menu bar count, such as "2 working, 1 waiting" | 3 |
| 6 | Approve, deny or reply from the notification | 4 |
| 7 | Inbox: every agent's pending questions in one list | 4 |
| 8 | Prompt queue: the next task sends when the agent finishes | 5 |
| 9 | Themes, fonts, blur, tab bar or sidebar, all with live preview | 6 |
| 10 | Colour or icon per project | 6 |
| 11 | Saved layouts | 7 |
| 12 | Command palette, custom shortcuts, one shareable settings file | 7 |

**Next, before steps 6 and 7:** Git and parallel work (worktrees, status, diff, review, merge, conflict warnings). See `GIT-DEVELOPMENT-PLAN.md`. Then agent control (dashboard, timeline, health, tasks, handoff): see `AGENT-CONTROL-PLAN.md`.

**Not in version 1:** restoring Claude chats after a restart, cost tracking, phone alerts, and agents other than Claude Code. In other agents' tabs you get a normal terminal with no status.

## Checked on this Mac

- Intel Mac, macOS 15.5, Swift 6.1.2, Claude Code 2.1.358.
- Full Xcode is not installed, only Apple's Command Line Tools. That is enough to build this app.
- **SwiftTerm 1.21.0 works here.** A test app built and ran a real shell. Newer versions (1.99 and up) need Swift 6.2, so we pin 1.21.0.
- There is no Apple signing certificate. The app can still be signed locally for your own use. Sharing it properly needs a paid Apple Developer account.
- `~/.claude/settings.json` already has hooks in it. We must add to them, never replace them.

## How it works

```mermaid
flowchart LR
    C[Claude Code in a tab] -->|hook event + tab id| S[Private socket on this Mac]
    S --> T[Agent status per tab]
    T --> U[Tab badge, menu bar, inbox, notification]
    U -->|allow, deny or answer| S
    S -->|decision| C
```

1. Each tab starts your normal shell with two extra environment variables: the tab's id and the path of the app's private socket.
2. Claude Code runs a small hook command on events such as "needs permission" or "finished". The command sends the event and tab id to the socket.
3. The app updates that tab's status. The badge, menu bar, inbox and notifications all read that one status, so they cannot disagree.
4. For permissions and questions, the hook waits for your answer and passes it back to Claude.

Outside this app the environment variables are missing, so the hook does nothing. Your other terminals behave as before.

### Which Claude event sets which status

| Claude Code event | Tab status |
|---|---|
| `SessionStart` | Ready |
| `UserPromptSubmit`, `PostToolUse`, `PostToolUseFailure` | Working |
| `PermissionRequest` | Waiting for permission |
| `PreToolUse` for `AskUserQuestion` | Asking a question |
| `Notification`: `permission_prompt`, `elicitation_dialog`, `elicitation_url_dialog` | Waiting (catches prompts the events above miss) |
| `Stop` with no background tasks | Done |
| `Stop` with background tasks still running | Working |
| `StopFailure` | Failed |
| `Interrupt` | Ready (you stopped it, so no alert) |
| `SessionEnd`, or the shell exits | No agent |

Events from subagents carry an `agent_id`. They can mark a tab as waiting, but never as done.

### Approving without opening the tab

- **You are looking at the tab:** the app gives no decision, and Claude shows its normal prompt.
- **You are elsewhere:** the app holds the request and shows it in the inbox and a notification. Allow, Deny or your answer goes back to Claude.
- **You open the tab while it is held:** the app lets go, and Claude's normal prompt appears.
- **The app quits, crashes or takes too long:** no decision is sent, and Claude's normal prompt appears.

The app must never approve something by itself. Every failure ends in Claude's own prompt.

## Technology

| Part | Choice | Why |
|---|---|---|
| App | Swift, with AppKit for windows and terminals, SwiftUI for settings, inbox and palette | Native, fast, good keyboard handling |
| Terminal engine | SwiftTerm 1.21.0 | Tested here; the only outside dependency |
| Agent events | Claude Code hooks, sent with the built-in `curl` to a private socket | No open network port |
| Settings | One JSON file: `~/.config/agent-terminal/settings.json` | Easy to share and edit |
| Build | Swift Package Manager plus a small script that makes the `.app` | No Xcode needed |

## Build steps

Build one step at a time. A step is finished when its boxes are ticked, `swift test` passes and you have done its hand tests.

### Before you test

Make a safe practice folder, so agents never touch real work:

```bash
mkdir -p ~/Desktop/agent-test && cd ~/Desktop/agent-test && git init
```

After every step, build and open the app from the `agent-terminal` folder:

```bash
swift test
./scripts/build-app.sh
open dist/AgentTerminal.app
```

Quit the old copy first, or you will be testing old code. To watch the logs, run this in your normal terminal:

```bash
log stream --level debug --predicate 'subsystem == "dev.agentterminal.app"'
```

To make Claude ask for permission, start it with `claude --permission-mode default` and say: *"Use Bash to run: touch hello.txt"*. If it does not ask, that command is already allowed in your settings.

---

### Step 1: Basic terminal

**Goal:** a normal terminal you can use all day.

**Build**
- [x] `Package.swift` with targets `AgentCore`, `AgentTerminal` and `AgentCoreTests`; SwiftTerm at exactly 1.21.0
- [x] `scripts/build-app.sh`: builds, creates `dist/AgentTerminal.app` with an `Info.plist` and any resource bundles, and signs it locally (`codesign --sign -`)
- [x] Shared `Log` type, and a `.gitignore` for `.build/` and `dist/`
- [x] Window with tabs: new, close, rename, reorder, and Cmd+1 to Cmd+9
- [x] Split right and down, drag to resize, move focus with Cmd+Option+Arrow, close one pane
- [x] Copy, paste, select all, find, clickable links and 10,000 lines of scrollback
- [x] Mac menus for all of these, with shortcuts

**Details**
- Every pane has its own tab in the tab bar, its own id and one shell. Panes shown side by side form a group, which is a tree of panes.
- Closing a tab closes only that pane; the others in its group stay open. Dragging a tab onto a pane puts them side by side, and dragging it back to another place in the tab bar separates it. Keep the tree in `AgentCore`; the views only draw it.
- Use SwiftTerm's `LocalProcessTerminalView`. Start the user's `$SHELL` as a login shell, so their normal `PATH` and settings load.
- Pass the app's environment plus `TERM=xterm-256color` and `COLORTERM=truecolor`. SwiftTerm's default environment leaves out `PATH`.
- A new tab or split starts in the current pane's folder. Do not rely only on the shell reporting it; ask macOS for the shell process's folder.
- Warn before closing a pane, tab or the app if a command is running. An idle shell closes without a warning.
- If the shell exits, close its pane. If it failed to start, keep the pane open and show the error.

**Automatic tests:** splitting, closing and moving focus in the pane tree, including closing the last pane.

**Test by hand**

| Do this | You should see |
|---|---|
| Open the app and run `echo $PATH` | The same tools as your normal terminal |
| Run `cd ~/Desktop/agent-test`, then Cmd+T | The new tab opens in that folder |
| Split right and down, then drag the dividers | Text fits itself to each pane |
| Run `vim`, `top` and `claude` | Colours, arrow keys and Esc all work |
| Paste several lines into Claude | They arrive as one paste and are not sent early |
| Run `seq 1 50000` | Stays responsive, and you can scroll and find |
| Run `sleep 100`, then Cmd+W | A warning appears |
| Type emoji and accented letters | They show correctly |

**Done when:** Claude Code, vim and a dev server run side by side.

---

### Step 2: Agent status

**Goal:** every tab shows what its agent is doing.

**Build**
- [x] Private socket server
- [x] Safe reader for hook events
- [x] `AgentStore` and the status rules
- [x] Connect and Disconnect for Claude Code
- [x] Status icon on each tab and pane
- [x] `scripts/fake-event.sh <EventName>`, which sends a test event for the current pane

**Details: the connection**
- The socket is at `~/Library/Application Support/AgentTerminal/agent.sock`. The folder is `0700`. Remove a leftover socket at launch, but only if no running copy is using it.
- Each shell gets `AGENT_TERMINAL_SOCK` (socket path) and `AGENT_TERMINAL_PANE` (pane id).
- The hook command sends Claude's JSON with `curl`:

```bash
[ -S "$AGENT_TERMINAL_SOCK" ] && curl -s --max-time 2 --unix-socket "$AGENT_TERMINAL_SOCK" -H "X-Agent-Tab: $AGENT_TERMINAL_PANE" -H "Expect:" --data-binary @- http://localhost/agent-terminal-hook 2>/dev/null || true
```

- It must do nothing outside this app and must always succeed, so it can never break Claude.
- **Reply with an empty body.** On `SessionStart` and `UserPromptSubmit`, Claude reads any printed text as part of the conversation.
- Messages can arrive in pieces, so read the full `Content-Length`. Reject anything over 10 MB.

**Details: status**
- Follow the event table in "How it works".
- Request only those events. Use the matcher `AskUserQuestion` for `PreToolUse`.
- `PermissionRequest` can also arrive for `AskUserQuestion`. Show that as "asking a question", not "permission".
- Some answers send no event at once, such as pressing No. If the user presses Return, Esc or a number in a waiting pane, set it to Working and let the next event correct it.
- A tab with several panes shows the most urgent one: permission, question, failed, done, working, ready.
- Done stays until the user views the pane, then becomes Ready.

**Details: Connect Claude Code**
- Show the exact change and ask first. Then save a dated backup beside the file.
- Add our entries next to the existing hooks. Recognise ours by `agent-terminal-hook` in the command.
- Connecting twice adds nothing twice. Disconnect removes only ours.
- If the file is a link, keep the link and update the real file. If it is not valid JSON, change nothing and explain.
- Tell the user to restart any Claude session that was already open.

**Automatic tests:** every row of the event table; subagent events; broken JSON; unknown events; adding and removing hooks with none, some and broken existing settings.

**Test by hand**

Make your own extra backup first: `cp ~/.claude/settings.json ~/Desktop/claude-settings-backup.json`

| Do this | You should see |
|---|---|
| Click Connect, then compare the file with your backup | Only our hooks were added |
| Start Claude and ask something | Ready, then Working, then Done |
| Trigger a permission prompt | Waiting for permission |
| Say "Ask me a multiple-choice question" | Asking a question |
| Press Esc while Claude works | Ready |
| Run `scripts/fake-event.sh StopFailure` in a pane | Failed |
| Run agents in two tabs | Each tab shows its own status |
| Use Claude in your normal terminal | It works as before, with no errors |
| Click Disconnect | Our hooks are gone and yours remain |

**Done when:** two agents show the right status through a whole task.

---

### Step 3: Alerts

**Goal:** you never have to check the terminal "just in case".

**Do first:** make one test notification with a button and check it works in the locally signed app. If it does not, stop and tell the user; the fallback is our own floating alert.

**Build**
- [x] Notifications for permission, question, done and failed
- [x] Click a notification to open the exact pane
- [x] Smart silence, and two different sounds
- [x] "Next waiting agent" (Cmd+Shift+A)
- [x] Menu bar count and agent list

**Details**
- Ask for notification permission when the user connects Claude Code, not at first launch. If refused, show how to turn it on in System Settings.
- The title is the project folder and tab name. The text is short: the command, the question, or the start of Claude's final message.
- **Silent** only when the app is in front and that pane is visible in the selected tab. Put this rule in `AgentCore`.
- One alert per status change. Claude's later `permission_prompt` event must not alert again.
- When a request is answered or its pane is viewed, remove its notification.
- "Next waiting" starts with the longest wait and moves on with each press. If nobody is waiting, it goes to the oldest unread Done or Failed agent, otherwise it does nothing.
- The menu bar shows icons with counts, and only a plain icon when nothing is active. Clicking an agent opens its pane.
- Use built-in Mac sounds.

**Automatic tests:** alert or silent for each case; no repeat alerts; the order of "next waiting"; menu bar counts.

**Test by hand**

| Do this | You should see |
|---|---|
| Start a task, then switch to the browser | A notification and the "done" sound |
| Trigger a permission prompt from another app | A different sound |
| Click the notification | The app opens on the exact pane |
| Watch the tab while the agent finishes | No notification |
| Stay in the app but on another tab | A notification |
| Make three agents wait and press Cmd+Shift+A | Goes through them, longest wait first |
| Hide the app | The menu bar count is still right |
| Turn on a Focus mode | macOS holds the alerts; the count still works |

**Done when:** you can work in the browser and trust the alerts.

---

### Step 4: Inbox and answers

**Goal:** answer agents without opening their tabs. This is the riskiest step, so use only the practice folder.

**Do first:** hold one real permission request, then release it with an empty reply. Check that Claude's normal prompt appears and works. If not, stop and tell the user.

**Build**
- [x] 4a: Hold and release requests
- [x] 4b: Inbox with Allow, Deny and question answers
- [x] 4c: Allow, Deny, Answer and Reply on notifications

**Details: holding**
- Hold `PermissionRequest`, and `PreToolUse` for `AskUserQuestion`. Every other event gets an immediate empty reply.
- For these two, set the hook `timeout` to 600 and `curl --max-time` to 590. The app releases the request at 580 seconds.
- If the user is viewing the pane when the request arrives, do not hold it.
- Release with an empty reply when the user opens the pane, the time is up, or the app quits.
- After releasing a question, do not hold the `PermissionRequest` that may follow it.
- If the connection closes, for example after Esc in Claude, remove the request.
- Each request gets its own id and can be answered once. A late click shows "No longer waiting".

**Details: replies**

Allow:
```json
{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"allow"}}}
```
Deny, with an optional reason:
```json
{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"deny","message":"Reason"}}}
```
Answer a question. Return the original `questions` unchanged; join several choices with commas:
```json
{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"allow","updatedInput":{"questions":[],"answers":{"Question text":"Chosen label"}}}}
```

**Details: screens**
- The inbox (Cmd+Shift+I) lists the longest wait first, with project, tab, wait time, and the full command, file change or question.
- Arrow keys move. Allow and Deny have shortcuts, but plain Return must not allow anything. There is no "Allow all".
- A question can have 1 to 4 parts, one or many choices, and a typed answer.
- `ExitPlanMode` and prompts the app cannot answer show only "Open tab".
- A notification shows Allow only if the whole command fits. Otherwise it shows Review, which opens the inbox.
- A Done notification has Reply, which sends the text as the next prompt. Build one shared `sendPrompt` function; step 5 uses it too.
- `sendPrompt` pastes the text as one block, using bracketed paste when the pane has it on, then sends Return separately.

**Automatic tests:** each reply's JSON; answering twice; expiry; closed connection; pane opened while held; which requests may show Allow on a notification.

**Test by hand**

| Do this | You should see |
|---|---|
| Ask for `touch a.txt`, switch tab, press Allow | The file is created |
| Ask for `touch b.txt` and press Deny with a reason | No file, and Claude mentions the reason |
| Trigger a request, then open its tab | Claude's normal prompt appears and works |
| Trigger a request, then quit the app | Nothing gets approved |
| Answer a question from the inbox | Claude continues with your answer |
| Ask for a very long command | The notification says Review, not Allow |
| Allow in the inbox, then click the old notification | "No longer waiting" |
| Press Reply on a Done notification | Claude starts the new prompt |

**Done when:** you can allow one agent, deny another and answer a third without opening their tabs.

---

### Step 5: Prompt queue

Detailed plan: `STEP-5-PLAN.md`. If the two disagree, follow that file.

**Goal:** line up the next tasks, and they run in order.

**Build**
- [x] Queue panel for each pane (Cmd+Shift+Return adds a prompt)
- [x] Add, edit, reorder, remove, pause and resume
- [x] Number of queued prompts on the tab

**Details**
- Send only on a real Done event, never just because the agent looks quiet. If Claude is already Ready when a prompt is added, offer "Send now".
- Send one prompt, then wait for `UserPromptSubmit`. If it does not arrive within 5 seconds, pause, keep the prompt and tell the user. Never send it twice.
- Pause after Failed, an interrupt, or a closed session, and show why.
- Pause if the user has typed in the pane since the last prompt was sent, so their text is not mixed in.
- Do not show a Done alert between queued prompts. Alert when the queue is empty or paused.
- Prompts can have several lines. The queue is lost when the app quits; warn about that before quitting.

**Automatic tests:** order; each pause reason; no double sending; the 5-second limit using a fake clock.

**Test by hand**

| Do this | You should see |
|---|---|
| Queue three small tasks, such as creating files | They run one by one, with one alert at the end |
| Press Esc during the second | The queue pauses and says why |
| Type half a message while Claude works | The queue pauses and your text is untouched |
| Queue a prompt with several lines | It arrives as one message |
| Let a queued task ask for permission | The queue waits for you |

**Done when:** three tasks run in order and an interrupt stops the rest.

---

### Step 6: Look and feel

**Goal:** make it look the way you want.

**Build**
- [ ] Settings window (Cmd+,) with live preview
- [ ] `~/.config/agent-terminal/settings.json`
- [ ] Themes, font, size, line spacing, transparency and blur
- [ ] Tab bar on top or sidebar on the left
- [ ] Colour and icon per project
- [ ] Status icons: choose the icon style, the colour of each status, and motion on or off

**Details**
- One `SettingsStore` reads and saves everything. Views read from it and never save on their own.
- Every setting has a default, so a missing one is fine. Limit numbers to safe ranges. Include `"version": 1`.
- Save shortly after the last change, and write safely so a crash cannot leave half a file.
- Include at least two dark and two light themes, plus "follow the Mac". A theme has the 16 terminal colours, background, text, cursor, selection and app colours.
- Users can copy a theme and edit its colours. Warn if the text is hard to read.
- Only list fixed-width fonts. If a font is missing, use the system one.
- Blur sits behind the terminal; the text stays fully solid. Follow the Mac's "Reduce transparency" setting.
- The sidebar groups tabs by project and shows status, wait time and queue count.
- A project is the git folder, or the current folder outside git. Its colour and icon show on the tab and the pane edge.

**Automatic tests:** missing, wrong and out-of-range settings; save and load; matching a folder to its project, choosing the closest one.

**Test by hand**

| Do this | You should see |
|---|---|
| Change theme, font and blur with Claude running | Every pane updates at once and nothing restarts |
| Switch between tab bar and sidebar | Tabs, status and shells stay the same |
| Give two projects different colours | Each is easy to recognise |
| Quit and reopen | Your settings are kept |
| Switch the Mac between light and dark | "Follow the Mac" changes too |

**Done when:** you can restyle it without a restart.

---

### Step 7: Layouts, palette and shortcuts

**Goal:** start your whole workspace with one shortcut.

**Build**
- [ ] 7a: Command palette (Cmd+Shift+P)
- [ ] 7b: Custom shortcuts
- [ ] 7c: Saved layouts
- [ ] 7d: Import and export settings, and reload when the file is edited by hand

**Details**
- Keep one list of actions with id, name, default shortcut and what it does. Menus, palette and shortcuts all use that list.
- The palette finds actions, tabs, layouts and themes, even with letters missing. Recent ones come first.
- Click a shortcut and press new keys to change it. On a clash, name the other action and ask. Allow reset for one or all. Do not allow plain letters or Ctrl+C.
- A layout saves splits, sizes, folders and an optional start command per pane. It does not save terminal text.
- When saving, let the user type each start command. Never guess it from what is running.
- Opening a layout makes a new tab. If a folder is missing, use the home folder and say so.
- Layouts made on this Mac run their commands. Imported ones show every command and ask first. Ask again if one changes.
- Before importing, show what will change and back up the current settings.
- If the edited file is broken, keep the last working settings and show the line with the problem. Do not overwrite the file.

**Automatic tests:** palette search; shortcut clashes; layout save and load; imported commands blocked until approved; broken file keeps the old settings.

**Test by hand**

| Do this | You should see |
|---|---|
| Open the palette and type part of a theme name | It is found and applied |
| Give two actions the same shortcut | A clear warning |
| Save a layout: Claude left, server and logs right | One action opens it and starts all three |
| Export, change things, then import | Your old settings return |
| Import a layout containing `echo hi` | It asks before running |
| Break the JSON by hand and save | The app keeps working and shows the error |

**Done when:** one shortcut opens Claude on the left with the server and logs on the right.

## Starting shortcuts (all can be changed)

| Action | Shortcut |
|---|---|
| Next waiting agent | Cmd+Shift+A |
| Inbox | Cmd+Shift+I |
| Command palette | Cmd+Shift+P |
| Add to prompt queue | Cmd+Shift+Return |
| New tab / close | Cmd+T / Cmd+W |
| Split right / split down | Cmd+D / Cmd+Shift+D |

## Things to prove early

| Risk | When | If it fails |
|---|---|---|
| Notifications with buttons may not work in a locally signed app | Start of step 3 | Use our own small floating alert window |
| Releasing a held request may not bring back Claude's normal prompt cleanly | Start of step 4 | Do not hold; send the key press to the tab instead |
| Queued text could land in the wrong place if Claude is showing a menu | Step 5 | Fill in the text and let you press Return |
| Claude Code updates may change hook events | Always | Unknown events are ignored; the terminal keeps working |

## Prompt for each step

Use a new chat for each step. For steps 4 and 7, ask for one part at a time, such as "Step 4a".

```text
Read AGENTS.md and PLAN.md fully. Build only Step 1.
Follow every detail in that step and all rules in AGENTS.md.
Write the automatic tests listed for the step, then build and run them.
Tick the finished boxes, tell me how to run the app, give me the
"Test by hand" table with anything you could not check, and stop.
```

When the hand tests pass, save a git commit before starting the next step.

## Time

| Step | Claude's working time (rough) |
|---|---|
| 1. Basic terminal | 30-45 min |
| 2. Agent status | 20-30 min |
| 3. Alerts | 20-30 min |
| 4. Inbox and answers | 40-60 min |
| 5. Prompt queue | 15-25 min |
| 6. Look and feel | 30-45 min |
| 7. Layouts, palette, shortcuts | 40-60 min |
| **Total** | **about 3.5 to 5 hours** |

Your testing time between steps is extra. Terminal polish, such as keyboard quirks and scrolling, is the part most likely to take longer.

## Decisions for you

None of these block step 1.

1. **Name:** keep "Agent Terminal" or pick another before we share it.
2. **Only for you, or for others too?** Sharing needs an Apple Developer account ($99 a year). The plan assumes only you for now.
3. **"Always allow" button?** The plan leaves it out, because one wrong click would approve that action every time.
