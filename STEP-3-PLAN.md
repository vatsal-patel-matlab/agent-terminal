# Step 3: Alerts (detailed plan)

This file replaces the short "Step 3" text in `PLAN.md` while you build step 3. `AGENTS.md` still applies in full.
If this file and `PLAN.md` disagree, follow this file. The differences and reasons are in section 10.
Build one sub-step per Cursor chat, in order. Do its hand test before you start the next one.
Finish the hand tests of step 2 first. Step 3 uses its statuses, so a wrong status gives a wrong alert.

## Decisions needed from you

| # | Question | Recommendation | Needed before |
|---|---|---|---|
| **D1** | Claude finishes, but a dev server it started still runs. Should the tab be **Done** or **Working**? | **Done.** Today it is Working, so with a dev server you would never get a "done" alert. | 3.2 |
| D2 | Which sound does Failed use? | The "needs you" sound, because you must act | 3.4 |
| D3 | Which two sounds? | `Glass` for done, `Funk` for "needs you". Hear them: `afplay /System/Library/Sounds/Glass.aiff` | 3.5 |

**More about D1.** `Stop` sends a list called `background_tasks`. Each entry has a `type`. The change: entries of type `shell` or `monitor` no longer count as work. All other types still count: `subagent`, `workflow`, `teammate`, `cloud session`, `MCP task`, unknown and missing types.
The price: if Claude runs a long test in the background and stops to wait for it, you get "Done" early, and a second "Done" when Claude has read the result.
Sub-step 3.2 is this small change with its tests. **If you say no, skip 3.2.** Nothing else in this plan depends on it.

If you give no answer for D2 and D3, Cursor uses the recommendation. For D1 it must have your answer.

## 1. Goal

You never have to check the terminal "just in case".

**In step 3**
- A Mac notification when an agent needs permission, asks a question, is done or has failed.
- A click on it opens the exact pane.
- Smart silence: no alert if you can already see that pane.
- Two different sounds.
- "Next Waiting Agent", Cmd+Shift+A.
- A menu bar item with counts and a list of agents.

**Not in step 3:** Allow, Deny or Reply buttons, an inbox, holding a request, a prompt queue, a settings window, wait times on screen, a shortcut that works from other apps, reminders for the same wait. Do not add empty buttons or unused fields for them.

**Before:** Claude asks for permission in tab 3 while you read in the browser. You find out ten minutes later.

**After:**
1. Claude's hook sends `PermissionRequest` to the app, as in step 2.
2. `AgentStore` changes the pane to "Waiting for permission" and reports the change, with a short text.
3. A rule in `AgentCore` asks: can the user see this pane now? If not, show an alert with the "needs you" sound.
4. The menu bar shows the pause mark and "1".
5. You click the notification. The app comes to the front with tab 3 open. The notification is gone.

If notifications do not work or are refused, the icons, the menu bar and the shortcut still work.

## 2. Words used in this plan

| Word | Meaning |
|---|---|
| Needs you | Status is Waiting for permission or Asking a question (`isWaitingOrAsking` in the code) |
| Result | Status is Done or Failed |
| Unread | Done, or Failed that you have not looked at yet |
| On screen | The app is in front, its window can be seen, and the pane is in the selected group |
| Looked at | A moment when a pane becomes on screen, or you give a pane the focus |
| Alert | One Mac notification for one pane |

Statuses, "owner" and "waiter" mean the same as in `STEP-2-PLAN.md`.

## 3. Alert rules (the complete tables)

The decisions live in `AgentCore`. The app only says "this changed" and "it is on screen: yes or no".

### 3.1 Is a pane on screen?

All three must be true:
1. `NSApp.isActive`: our app is in front.
2. `window.occlusionState.contains(.visible)`: macOS says part of our window can be seen.
3. The pane is in `model.selectedGroup`. A pane beside the focused one counts too.

| Where you are | On screen? |
|---|---|
| You look at the pane, focused or beside the focused one | Yes |
| In our app, but another tab group is selected | No |
| In another app, also if our window is still visible beside it | No |
| App hidden, or window in the Dock | No |
| Our window is in another Space, or you are in another full-screen app | No |
| Our window is full screen and you look at it | Yes |
| Our app is in front and a rename or close question is open | Yes, for panes in the selected group |
| Our app is in front, but you left the desk | Yes. The app cannot know. The count and the icon still show it. |
| The screen is locked | Should be No. Check first, in 3.9. |

### 3.2 Alert or silent

The rule looks at the **new** status. The old one matters only if nothing changed.

| New status | Not on screen | On screen | Sound |
|---|---|---|---|
| Waiting for permission | Alert | Silent | needs you |
| Asking a question | Alert | Silent | needs you |
| Done | Alert | Silent | done |
| Failed | Alert | Silent | needs you (D2) |
| Ready, Working, No agent | Silent | Silent | none |

- "Silent" means no banner and no sound. The icon and the menu bar still change.
- A pane has **at most one** notification. Its id is the full pane id (`paneID.rawValue.uuidString`).
- So every status change does one of two things: **show** (this replaces the old notification of that pane) or **remove**. There is no third case. This makes "forgotten" notifications impossible.

### 3.3 No repeats

| Situation | What happens |
|---|---|
| Claude's `permission_prompt` arrives about 6 seconds after `PermissionRequest` | The status is already "waiting", so step 2 reports no change. No second alert. |
| A question sends `PreToolUse`, `PermissionRequest` and maybe `permission_prompt` | One change, one alert |
| Two subagents ask for permission at the same time | One alert. When you answer the first, the tab may show Working. If the second still waits, `permission_prompt` sets "waiting" again and gives a new alert. That is right: it is another request. |
| Waiting for permission changes to Asking a question, or the other way | A new alert replaces the old one. It is another request. |
| You saw a request (silent), then went to the browser without answering | No alert later. The menu bar shows it. |
| You opened the pane, did not answer, and left again | The same: no second alert |
| `Stop` arrives again while the pane is still Done | No change, no alert |

Do not build a timer or a list of "already alerted" ids. The status change is the only trigger.

### 3.4 When a notification is removed

| What happens | How the app knows |
|---|---|
| You answered in the pane, or work went on | The status changes to Working |
| You pressed Esc, or Claude was interrupted | The status changes to Ready |
| You looked at the pane, also without answering | A "looked at" moment; it removes the alerts of **all** panes on screen |
| The Claude session ended, or Claude crashed and you pressed Return | The status changes to No agent |
| The pane or tab closed, or its shell ended | `AgentStore.remove` reports a change to No agent |
| You quit the app | All are removed in `applicationWillTerminate` |
| The app crashed or was killed | All old ones are removed at the next start. Pane ids are new at each start, so old notifications can never match. |
| You swiped it away yourself | Nothing. The pane keeps its status. |

"Looked at" moments: tab click, pane click, focus shortcut, Cmd+1 to Cmd+9, "next waiting", new tab or split, the app comes to the front, and the window becomes visible again (from the Dock or another Space).

**A race to handle:** showing a notification takes a moment. You could answer in that moment, and the "remove" could come too early. So when macOS says "added", check again: is the pane still in this status, and still not on screen? If not, remove it.

### 3.5 Other cases

| Case | Behaviour |
|---|---|
| Several agents finish together | One notification per pane. macOS shows them one after another and groups them. No bundling: "3 agents are done" could not open one exact pane. Sounds may overlap. |
| Focus mode is on | We do nothing special. macOS keeps the alerts silent in Notification Centre. The menu bar count still changes. Do not try to break through Focus. |
| Notifications refused or not yet allowed | No banner and no sound. One `debug` line per skipped alert. No other popup. The menu item explains how to turn them on. |
| You click a notification of a pane that is closed | It should be gone already. If not: the app comes to the front, the selected tab does not change, no error window. |
| App hidden or in the Dock | A click brings back the window with the right pane |
| Window in another Space or full screen | A click moves you to that Space |
| App not running, and you click an old notification | macOS starts the app. The pane id is unknown, so you get a normal new window. Old notifications are cleared. |
| Alert arrives while a rename or close question is open | The alert is shown if the pane is not on screen. After a click, the question stays open in front. |
| Bare program without a bundle (`scripts/dev-build.sh`) | `UNUserNotificationCenter.current()` can crash there. If `Bundle.main.bundleIdentifier` is `nil`, turn alerts off and log it once. |

## 4. Next waiting, menu bar and unread

### 4.1 Unread

- Done is always unread. When you look at the focused pane it becomes Ready (step 2 rule).
- Failed stays Failed after you look at it (step 2 rule). So `PaneAgent` must remember **one** new thing: "this failure was seen".
- A failure is seen when the pane is viewed, or when you type any key in it. A new Failed after new work is unread again.
- The red mark on the tab does not change. Only the menu bar and "next waiting" ignore a seen failure.

### 4.2 Order without a clock

`AgentStore` gives each pane a number that counts up at each status change. A smaller number means "longer in this status". No dates, no timer, and simple tests.
**One exception:** a change between Waiting for permission and Asking a question keeps the old number. You are still making that agent wait.
Two panes can never have the same number.

### 4.3 "Next Waiting Agent" (Cmd+Shift+A)

1. Take all panes that need you, longest wait first. If there are none, take all unread results, oldest first.
2. If this list is empty: do nothing. No sound, no message.
3. If the focused pane is in the list: go to the one after it. After the last one, go to the first.
4. If not: go to the first one.

No memory between presses is needed. Examples (A waits longest, then B, then C):

| Focused pane | Presses go to |
|---|---|
| A tab that does not wait | A, B, C, A, B ... |
| B | C, A, B ... |
| A, and only A waits | A (nothing moves) |
| Nobody waits; D is Done, E is Failed later, both unread | D (becomes Ready), then E (is now seen), then nothing |
| A was answered and is Working | B |
| One waits and five are Done | Always the waiting one. Results come only when nobody waits. |

It works only when our app is in front, like every other menu shortcut. From other apps, use the notification or the menu bar.

### 4.4 Menu bar item

There are four counters, always in this order. **A counter that is 0 is not shown.** This one rule covers all combinations.

| Counter | Counts | Mark (from `StatusMark`) |
|---|---|---|
| Needs you | Waiting for permission + Asking a question | two bars |
| Failed | Unread Failed | bar with a dot |
| Done | Done | tick |
| Working | Working | three bars, not moving |

| Agents | Menu bar | VoiceOver |
|---|---|---|
| None, or all are Ready or a seen Failed | only the plain `terminal` symbol | Agent Terminal, nothing active |
| 2 working | `… 2` | 2 working |
| 1 permission, 1 question | `✋ 2` | 2 need you |
| 1 permission, 2 working | `✋ 1  … 2` | 1 needs you, 2 working |
| 1 failed unread, 3 done | `⚠ 1  ✓ 3` | 1 failed, 3 done |
| Every kind | `✋ 1  ⚠ 1  ✓ 1  … 1` | 1 needs you, 1 failed, 1 done, 1 working |

(The signs above are only drawings. The app uses the symbols.) Use one colour, as macOS does in the menu bar. Shape and number carry the meaning.

**The list when you click it:**
- One row per pane that has an agent: symbol, then `project · tab`, then the status text. Panes with No agent are not listed.
- Order: needs you (longest first), unread results (oldest first), Working (oldest first), then Ready and seen Failed (oldest first).
- Then a line, then "Open Agent Terminal".
- With no agents: one grey row, "No agents running".
- A click on a row opens that pane, exactly like a notification click.
- The list is built when you open it. If a pane closes while the list is open, a click only brings the app to the front.

## 5. Notification text

| Part | Text | Limit |
|---|---|---|
| Title | What happened: "Claude needs your permission", "Claude has a question", "Claude is done" or "Claude stopped with an error" | none |
| Subtitle | Where: `project · tab name`, for example `agent-test · api server` | 80 characters |
| Body | See the next table | 150 characters |

**Project** is the last part of the folder of the pane's shell: `TerminalPaneSession.currentWorkingDirectory()` already gives it. The home folder is shown as `~`. If it is empty, use only the tab name. **Tab name** is `model.title(of:)`. Claude may set it itself; that is fine.

| Status | Event | Body: the first one that is usable text | If nothing is usable |
|---|---|---|---|
| Waiting for permission | `PermissionRequest` | `command` as `Run: touch a.txt`; `file_path` or `url` as `Edit: main.swift` (the tool name, and only the last part of a file path) | only the tool name, then "Open the tab to answer." |
| Waiting for permission, plan | `PermissionRequest` with tool `ExitPlanMode` | "The plan is ready for you to review." | the same |
| Waiting for permission | `Notification` | `message` | "Open the tab to answer." |
| Asking a question | `PreToolUse` or `PermissionRequest` with `AskUserQuestion` | `question` of the first item in `tool_input.questions`. With more: add ` (+2 more)` | "Open the tab to answer." |
| Asking a question | `Notification` (elicitation) | `message` | "Open the tab to answer." |
| Done | `Stop` | `last_assistant_message` | "Open the tab to see the result." |
| Failed | `StopFailure` | `last_assistant_message` (here it is the error text), then `error_details`, then `error` | "Open the tab to see the error." |

**Cleaning, one shared function**
- Look only at the first 1,000 characters. A message can be 10 MB.
- Every run of spaces, tabs, new lines and control characters becomes one space. Remove spaces at both ends.
- If the result is empty, it counts as missing.
- Too long: cut and end with `…`. Cut by Swift `Character`, so an emoji never breaks. The limit includes ` (+2 more)`; that part is never cut off.
- Leave Markdown signs such as `**` as they are.
- A wrong type (a number, a list, `null`) counts as missing. It must never crash.
- **Percent signs:** use the text as it is. Tested in 3.1 on this Mac: `%%` is shown as `%%`, so do not double them.

**Privacy**
- The text is made while the event is read. It goes with the status change to the alert, and then it is gone. `PaneAgent`, `AgentStore`, views and files never keep it.
- Never log it: not the title, not the body, not the notification request. Log only the short pane id, the status and the reason.
- macOS itself keeps a shown notification until it is removed. That is one more reason to remove them early.
- A command can contain a password. A notification can be seen on the lock screen or while you share your screen. macOS controls this in System Settings > Notifications > "Show previews". **Advice: choose "When Unlocked".** We build no own setting for this now.

## 6. Files at the end of step 3

New files:

| File | Its one job |
|---|---|
| `Sources/AgentCore/Alerts/AlertText.swift` | Makes the short title and body from untrusted fields |
| `Sources/AgentCore/Alerts/AlertRule.swift` | Section 3.2: show with which sound, or remove |
| `Sources/AgentCore/Agents/AgentOverview.swift` | Counts, list order and "next waiting", made from the store's data |
| `Sources/AgentTerminal/Alerts/AlertController.swift` | Shows and removes notifications, and receives clicks |
| `Sources/AgentTerminal/Alerts/AlertPermission.swift` | Asks macOS for permission, or explains how to turn it on |
| `Sources/AgentTerminal/Menus/MenuBarItem.swift` | The menu bar item and its list |
| `Tests/AgentCoreTests/AlertTextTests.swift`, `AlertRuleTests.swift`, `AgentOverviewTests.swift` | Tests |

Files that change: `HookEvent`, `PaneAgent`, `AgentStore`, `Log` (category `alerts`), `WorkspaceController`, `AppDelegate`, `ClaudeConnection`, `AppMenu`, `scripts/build-app.sh` (copies two sounds), and existing tests.
Do not change `WorkspaceModel`, `PaneTree`, `HookServer`, `ClaudeHooks` or `Package.swift`. UserNotifications is part of macOS, so there is no new package. **You do not need to connect Claude again**: the hook entries stay the same.

**How the parts are connected**

```text
HookEvent -> AgentStore -> onChange(StatusChange) -> AppDelegate
                                                      |- WorkspaceController: redraw icons (as today)
                                                      |- AlertController: show or remove
                                                      '- MenuBarItem: new counts
WorkspaceController -> "these panes were looked at" -> AlertController: remove
Notification click, menu bar row -> AppDelegate.openPane(pane) -> focus the pane, show the window
Cmd+Shift+A -> WorkspaceController -> the existing focusPane
```

Today `WorkspaceController.init` sets `store.onChange` and it gives only a `PaneID`. In 3.4 it gets more data. In 3.5 `AppDelegate` sets it, because three parts need it.

## 7. Sub-steps

Before each hand test:

```bash
cd ~/Desktop/agent-terminal
swift test
./scripts/build-app.sh
```

**Then press Cmd+Q in the running app, and only then** run `open dist/AgentTerminal.app`. `open` on a running app shows the old copy.
Watch the logs in your normal terminal: `log stream --level debug --predicate 'subsystem == "dev.agentterminal.app"'`

The folder is not a git repository yet. Run `git init` and make a first commit before 3.1. Commit after every sub-step that passes.

**For tests with fake events**, type this once in each new pane:

```bash
F=~/Desktop/agent-terminal/scripts/fake-event.sh
ask() { $F PermissionRequest '"tool_name":"Bash","tool_input":{"command":"touch a.txt"}'; }
```

Pressing Return at an empty prompt means "no agent runs here" (step 2). It clears the status. So put everything on **one line**, such as `sleep 5; ask`, and use the 5 seconds to go to another app or tab.

### 3.1 Do notifications work in this app? (throwaway check)

**Goal:** a clear yes or no before we build anything. Agent Terminal itself does not change.

**Files:** none in this repo. A tiny test app in `~/Desktop/notify-check`: one Swift file, one `Info.plist`, one build script. Delete the folder afterwards.

**Behaviour**
- Bundle id `dev.agentterminal.notifycheck`. Build with `swiftc`. Sign with `codesign --sign - --force --deep`, exactly like our app. Compile without Xcode.
- A small window with buttons: *Ask permission*, *Send done*, *Send needs you*, *Send again with the same id*, *Remove*. A text area shows each result, each error and each callback with its time.
- "Send" waits 3 seconds, so you can go to another app first.
- The body is `100% of date +%F`, with plain `%` signs. The title also has a `%`.
- The two sounds are copied into `Contents/Resources` and used with `UNNotificationSound(named:)`. Apple's docs say sounds must be in the app bundle; system sound names alone are not promised.
- One test button ("Test") on the notification. We need to know this for step 4. **It stays only in the test app.**
- The app writes down the order of two moments after a click: "app became active" and "click received".

**Hand test** (only you can do this)

| Do this | You should see |
|---|---|
| Build, open the app, press *Ask permission*, press Allow | macOS asks once; the app shows "granted" |
| *Send done*, go to the browser | A banner and the first sound. The body is exactly `100% of date +%F`. Note how the title shows its `%`. |
| *Send needs you*, go to the browser | A banner and a clearly different sound |
| *Send done* and stay in the test app | The banner still appears (the app asked for this) |
| Click the banner | The test app comes to the front and shows the right id. **Write down the order of the two moments.** |
| Click the "Test" button (hold the mouse on the banner) | The app shows the button id |
| *Send again with the same id* | Only one entry in Notification Centre. Does the banner appear and sound again? Write it down. |
| *Remove* | The entry leaves Notification Centre |
| Change one word in the source, build again, Cmd+Q, open, *Send done* | It still works. Did macOS ask again? Write it down. |
| Quit the test app, then click an old entry in Notification Centre | The app starts and gets the click |
| Turn it off in System Settings > Notifications, then *Send done* | A clear error or "denied", and no crash |

**Success criteria**
- [ ] **PASS:** banner, two sounds, click with the right id, and remove all work, **also after a new build**. Go on to 3.2.
- [ ] **PASS with a note:** macOS asks for permission again after each build. This is acceptable. Write it in section 9.
- [ ] **FAIL:** permission is refused without asking, no banner appears, or clicks do not arrive. First restart the Mac's notification service by logging out and in, and try once more. If it still fails, use the fallback below.

**Results so far (30 December 2026)**
- Banner: works with `--sign -`.
- After a new build: still allowed, macOS did not ask again.
- If the first question is closed without Allow, macOS saves "refused" and never asks again.
- Still open: click with the right id, order of the two moments, the Test button, same id, remove, two different sounds.

**Fallback if it fails: our own small alert panel**
- In 3.5, `AlertController` shows an `NSPanel` instead. Everything else stays: rules, texts, removing, `openPane`, menu bar. `AlertPermission` and its menu item are then not needed. Build only one of the two ways, so no protocol is needed.
- Style `[.nonactivatingPanel, .borderless]`, level `.floating`, `hidesOnDeactivate = false`, `collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]`. Show it with `orderFrontRegardless()`. It must never become the key window. These names compile on this Mac; the behaviour is not tested.
- Top right corner, at most three panels, newest on top. Older ones are hidden, and the menu bar still counts them.
- Done closes itself after 8 seconds. "Needs you" and Failed stay until they are removed or closed with X.
- Sound with `NSSound(named:)`. **Limits you must accept:** no Notification Centre, it ignores Focus mode, and it may be visible while you share your screen.
- Check first: closing the main window must still quit the app while a panel is open.

**Do not:** put test code or a test menu into Agent Terminal; use its bundle id; add an Apple account, entitlements or a helper tool; go on after a FAIL without telling the user.

**Cursor prompt**
```text
Read AGENTS.md and STEP-3-PLAN.md fully. Build only sub-step 3.1.
Make the throwaway test app in ~/Desktop/notify-check. Do not change any file in the agent-terminal folder.
Use only swiftc and codesign, no Xcode. Follow the behaviour list exactly.
You cannot see banners or hear sounds. Do not claim they work.
Give me the commands to build and open it, and the hand test table to fill in. Then stop. I will tell you PASS or FAIL.
```

### 3.2 A dev server no longer hides Done (only if you said yes to D1)

**Goal:** Claude finishes while its dev server runs, and the tab shows Done.

**Files:** `HookEvent.swift` (which entries count), `HookEventTests.swift`, `PaneAgentTests.swift` if needed, `STEP-2-PLAN.md` (the two `Stop` rows and risk 1).

**Behaviour**
- Only the function that fills `.stop(hasBackgroundTasks:)` changes. Today it is `hasListEntries`. Now an entry counts unless its `type` is exactly `shell` or `monitor`.
- An entry that is not an object, or has no `type`, or an unknown `type`, still counts. So we never say Done by mistake for something new.
- A mixed list (`shell` and `subagent`) counts as work.
- `PaneAgent` does not change. The rule "a subagent is still waiting for you" stays.

**Automatic tests**
- `shellAndMonitorTasksDoNotCountAsWork`; `otherAndUnknownTaskTypesStillCount`; `mixedTasksCountAsWork`; `taskWithoutTypeCounts`
- One old sample in `knownEventSamples` has a `shell` task and expects `true`. It must now expect `false`. This follows your decision; it does not weaken a test.

**Hand test**

| Do this | You should see |
|---|---|
| `$F UserPromptSubmit; $F Stop '"background_tasks":[{"id":"1","type":"shell"}]'` | Done |
| `$F UserPromptSubmit; $F Stop '"background_tasks":[{"id":"1","type":"subagent"}]'` | Working |
| Ask real Claude: "Run `sleep 120` in the background, then stop" | Done, while the sleep still runs |

**Success criteria**
- [ ] All rows give the expected result and `swift test` passes
- [ ] `STEP-2-PLAN.md` says the same as the code

**Do not:** read `command` or `description` of a task; change what `session_crons` does (nothing).

**Cursor prompt**
```text
Read AGENTS.md, STEP-2-PLAN.md and STEP-3-PLAN.md fully. My answer to decision D1 is YES: Done. Build only sub-step 3.2.
Write the failing tests first, then change the one shared function in HookEvent.
Update the Stop rows and risk 1 in STEP-2-PLAN.md.
Run swift build and swift test. End with the success criteria, each marked pass, fail or not checked. Do not commit.
```

### 3.3 The alert text

**Goal:** a safe, short text for every event that can alert. Nothing visible changes.

**Files:** add `AlertText.swift` and `AlertTextTests.swift`. Change `HookEvent.swift` (one new field, `alertText: String?`) and its tests.

**Behaviour**
- Section 5 is the exact specification.
- `HookEvent.parse` already has the JSON object. It asks `AlertText` for the body there. Do not parse the JSON a second time.
- `alertText` is set only for the events in the table of section 5, already cleaned and cut. For all other events it is `nil`. The raw fields are never kept.
- The fallback sentences are in `AlertText`, chosen by status, because a status can change without a text.
- The titles are in `AlertText`, chosen by status.
- One function makes the place (`project · tab name`) from a folder path, the home folder and a tab name.

**Automatic tests**
- `bodyForEveryEventRow` (each row of the section 5 table, usable and missing)
- `wrongTypesGiveNoText` (numbers, lists, `null`, `questions` empty, `questions` with a non-object)
- `newLinesTabsAndControlCharactersBecomeOneSpace`; `onlySpacesCountsAsMissing`
- `longTextIsCutWithAnEllipsis`; `emojiIsNeverCutInHalf`; `moreQuestionsSuffixSurvivesTheCut`
- `veryLongMessageStaysShort` (1 MB input gives at most 150 characters)
- `everyAlertStatusHasItsOwnTitle`; `placeUsesProjectAndTab`; `homeFolderIsATilde`; `missingFolderUsesOnlyTheTab`
- `eventsThatCannotAlertCarryNoText` (`UserPromptSubmit` with a `prompt` gives `nil`)

Compare with the input text or the limit, not with the exact fallback wording.

**Hand test**

| Do this | You should see |
|---|---|
| Run `swift test` | All pass |
| Build, Cmd+Q, open, run `$F PermissionRequest '"tool_name":"Bash","tool_input":{"command":"echo secret123"}'` with the log stream open | The amber pause mark as before. `secret123` is not in the log. |

**Success criteria**
- [ ] No input can crash the text code, and no text is longer than its limit
- [ ] No text from an event is in any log line
- [ ] Existing tests still pass

**Do not:** keep the prompt or the whole message; add a Markdown reader; hide passwords with guesses; add AppKit.

**Cursor prompt**
```text
Read AGENTS.md and STEP-3-PLAN.md fully. Build only sub-step 3.3. Section 5 is the exact specification.
Check the field names in https://code.claude.com/docs/en/hooks.md (Stop, StopFailure, PermissionRequest, Notification, PreToolUse for AskUserQuestion). If the docs disagree with the plan, stop and tell me.
Write the named tests first. Never log the text. No UI and no notifications yet.
Run swift build and swift test. End with the success criteria, each marked pass, fail or not checked. Do not commit.
```

### 3.4 Alert rule, unread and order

**Goal:** all decisions of sections 3 and 4 exist and are tested. Still nothing visible.

**Files:** add `AlertRule.swift`, `AgentOverview.swift` and their tests. Change `PaneAgent.swift` (failure seen), `AgentStore.swift` (more data in `onChange`, order number, summaries), `WorkspaceController.swift` (only so that it compiles), `PaneAgentTests.swift`, `AgentStoreTests.swift`.

**Behaviour: `StatusChange`**, the new argument of `AgentStore.onChange`

```swift
public struct StatusChange { let pane: PaneID; let from: AgentStatus; let to: AgentStatus; let text: String? }
```

- `text` is the event's `alertText`. For keys, viewing and closing it is `nil`.
- `onChange` is called when the status changed, **or** when only "unread" changed. In the second case `from == to` (a seen failure). The menu bar needs this. Write the "status changed" log line only when the status really changed.
- `remove(pane:)` now also calls `onChange`, with `to` = No agent, but only if the status was not No agent already. Take the pane out first, then call.
- After `remove`, `refreshUI` runs once while the closed pane is still in the model. From reading the code this is harmless, because the layout is not rebuilt. Check it by closing panes with an agent.

**Behaviour: `PaneAgent`**
- `isUnread` is true for Done, and for Failed until it is seen. Section 4.1 has the rules.
- The results of `viewed()` and `apply(key:)` stay the same for the status.

**Behaviour: `AgentStore`**
- Keeps one count-up number per pane, as in section 4.2.
- `summaries` gives a list of (pane, status, unread) for panes with an agent, smallest number first. This is the only thing that others read. They keep no copy.

**Behaviour: `AlertRule`**
- One function. Input: a `StatusChange` and `isOnScreen`. Output: *show with sound "needs you" or "finished"*, or *remove*.
- `from == to` always gives *remove*.

**Behaviour: `AgentOverview`**
- Made from `summaries`. Gives the four counts, the row order, and the next pane after the focused one (section 4.3).

**Automatic tests**
- `everyAlertRow`: every new status, on screen and not; `seenFailureRemovesTheAlert`
- `laterPermissionPromptDoesNotAlertAgain`: `PermissionRequest`, then `permission_prompt`, through the store; exactly one *show*
- `questionThroughThreeEventsAlertsOnce`; `secondRequestAfterAnAnswerAlertsAgain`
- `changeCarriesTheTextOnce`: the next change has no old text
- `removingAPaneReportsNoAgent`; `removingAPaneWithoutAnAgentIsSilent`
- `failedIsUnreadUntilViewed`; `aKeyMarksAFailureAsSeen`; `aNewFailureIsUnreadAgain`
- `longestWaitComesFirst`; `permissionToQuestionKeepsItsPlace`; `answeredAndWaitingAgainGoesToTheEnd`
- `repeatedPressesVisitEveryWaitingPane`; `pressFromInsideTheList`; `resultsOnlyWhenNobodyWaits`; `readResultsAreSkipped`; `nothingToDoGivesNil`
- `countsForEachStatus`; `readyAndSeenFailedAreNotCounted`; `rowsAreInMenuOrder`
- Change `onChangeFiresOnlyOnRealChanges` and `eventsForUnknownOrRemovedPanesAreIgnored` to the new argument and the new `remove` rule.

**Hand test**

| Do this | You should see |
|---|---|
| Run `swift test` | All pass |
| Send fake events and close a tab and a split pane that have an icon | Icons as before, no crash, the other panes stay |

**Success criteria**
- [ ] Every row of 3.2, 3.3, 4.3 and 4.4 has at least one test case
- [ ] No `Date`, timer or real waiting; no AppKit in `AgentCore`
- [ ] The app looks the same as before

**Do not:** keep a list of alerted panes; put order or unread into `WorkspaceModel`; save wait times for the inbox; add a second closure to `AgentStore`.

**Cursor prompt**
```text
Read AGENTS.md and STEP-3-PLAN.md fully. Build only sub-step 3.4. Sections 3 and 4 are the exact specification.
Write the named tests first. Reuse isWaitingOrAsking, PaneAgent and AgentStore; change onChange instead of adding a second one.
Do not change any status rule from STEP-2-PLAN.md. If two rules conflict, stop and ask me.
No notifications, no menu bar, no shortcut yet.
Run swift build, swift test and scripts/build-app.sh. End with the success criteria, each marked pass, fail or not checked. Do not commit.
```

### 3.5 Show and remove notifications

**Goal:** real notifications with smart silence and two sounds. (If 3.1 failed, build the panel here instead.)

**Files:** add `AlertController.swift` and `AlertPermission.swift`. Change `AppDelegate`, `WorkspaceController`, `ClaudeConnection`, `AppMenu` (and `AppMenuTarget`), `Log`, `scripts/build-app.sh`.

**Behaviour: on screen and "looked at"**
- `WorkspaceController` gets one function, `isOnScreen(pane)`, with the three checks of section 3.1. The alert and the "looked at" code both use it.
- `refreshAfterUserFocus` is the one place where the user looks at something. First it checks that the app is in front and the window is visible. Only then does it call `store.handleViewed` and tell `AlertController` to remove the alerts of all panes on screen.
- **This also fixes a step 2 bug.** Today, if a shell ends while you are in the browser, the next pane gets the focus and its Done is cleared, although you never saw it.
- `windowDidChangeOcclusionState` in `AppDelegate` also reports "looked at". This covers the Dock and other Spaces. When the app comes to the front, the visible state can be a little late, and then this call follows.
- `refreshUI` itself still never counts as "looked at".

**Behaviour: show and remove**
- `AppDelegate` sets `store.onChange` once: first redraw, then the alert. Use `[weak self]`.
- `AlertController` asks `AlertRule`, then shows or removes. It holds no status.
- Remove means both `removePendingNotificationRequests` and `removeDeliveredNotifications`, with the pane's id.
- The callback of `add` can arrive on any thread. Go back to the main thread, then do the race check of section 3.4.
- If `add` gives an error: one log line without content. "Not allowed" is `debug`; anything else is `error`.
- **Tested in 3.1: `add` gives no error when notifications are off.** So read `getNotificationSettings` before showing an alert. If it is not authorized, or `alertStyle` is `.none`, write one `debug` line and skip it.
- Implement `willPresent` and return banner, list and sound. Without it macOS shows nothing while our app is in front, for example when you are on another tab.
- Set the delegate and remove all old notifications inside `applicationDidFinishLaunching`. Remove all in `applicationWillTerminate`. macOS may not finish this before the app is gone; the clean-up at the next start covers that.
- Text comes from section 5, unchanged.
- Sounds: `build-app.sh` copies the two files from `/System/Library/Sounds` to `Contents/Resources` **before** signing. Both have a format that Apple's docs allow. Keep the two names as constants in one place.

**Behaviour: permission**
- `AlertPermission` has one function that asks macOS, for alerts and sounds.
- It asks after a successful **Connect**, after the "Connected" message is closed. Never at the first start.
- **You are probably connected already, so Connect will not ask you.** So there is also a menu item **Notifications…** under Disconnect:

| macOS says | What the menu item does |
|---|---|
| Not asked yet | First says in one sentence: "Click Allow in the next message, or you will get no alerts." Then asks. |
| Allowed | Says that notifications are on, and offers "Open System Settings" |
| Refused, or alert style is None | Explains: turn on "Allow notifications" and choose Banners or Alerts. macOS never asks a second time. Offers "Open System Settings". |

- If the user refuses after Connect, do not show another window. The menu item is there.
- Address for the settings page: `x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=dev.agentterminal.app`. Tested in 3.1: the address opens System Settings. Apple does not document it, so if it fails, open the System Settings app.

**Automatic tests:** the rules are tested in 3.4. Nothing new can be tested without macOS.

**Hand test**

| Do this | You should see |
|---|---|
| Agent Terminal menu > Notifications… | macOS asks once. Allow it. |
| `sleep 5; ask`, go to the browser | "Claude needs your permission", `Run: touch a.txt`, the "needs you" sound |
| `sleep 5; $F Stop '"last_assistant_message":"100% done"'`, go to the browser | "Claude is done", `100% done`, the done sound |
| `sleep 5; $F StopFailure '"error":"rate_limit"'`, go to the browser | "Claude stopped with an error" and the "needs you" sound |
| `sleep 5; ask` and stay on the pane | No banner, no sound, only the icon |
| The same, but go to another tab in our app | A banner |
| Split; run `sleep 5; ask` left, then click the right pane | No banner: you see both |
| `sleep 5; ask`, press Cmd+M | A banner |
| `sleep 5; ask`, right-click the Dock icon > Hide | A banner |
| `sleep 5; ask`, move to another Space or a full-screen app | A banner |
| `sleep 5; ask; sleep 6; $F Notification '"notification_type":"permission_prompt"'`, browser | One banner only |
| `sleep 5; ask; sleep 10; $F PostToolUse`, browser | The banner; 10 seconds later it is gone from Notification Centre |
| Get a banner, then open that pane by hand | It is gone from Notification Centre |
| Get a banner, then close that pane from another tab with its X | It is gone |
| Get a banner, then Cmd+Q | It is gone, now or after the next start |
| Close all but two tabs. Tab 1: `sleep 8; $F Stop`. Tab 2: `sleep 12; exit`. Go to the browser and wait 15 seconds | A Done notification for tab 1. It stays when tab 2 closes. |
| Turn on a Focus mode, `sleep 5; ask`, browser | No banner; it is in Notification Centre |
| Turn notifications off in System Settings, then repeat, then use Notifications… | No crash; the menu item explains what to do |

Note for the "exit" row: tab 1 gets the focus when tab 2 ends, but you have not seen it. When you come back it becomes Ready; that is right.

**Success criteria**
- [ ] All rows give the expected result
- [ ] The app never comes to the front and the keyboard never moves because of an alert
- [ ] Logs contain no title, body, command or message
- [ ] Without permission everything else still works
- [ ] macOS never asks at the first start

**Do not:** add buttons, badges on the Dock icon or time-sensitive alerts; play sounds yourself; show our own popup if notifications are refused; ask for permission in a loop; add a delay before alerts.

**Cursor prompt**
```text
Read AGENTS.md and STEP-3-PLAN.md fully. Sub-step 3.1 result: <PASS or FAIL>. Notes: <paste your notes>. Build only sub-step 3.5.
If the result is FAIL, build the fallback panel from 3.1 instead of UserNotifications, and leave out AlertPermission and its menu item.
Use AlertRule, AlertText and StatusChange from 3.3 and 3.4. Do not decide alert or silent anywhere else.
Use one isOnScreen function and the existing refreshAfterUserFocus. Never log the text.
Clicking a notification may just open the app for now; the exact pane is 3.6.
Do not touch ~/.claude and do not run Connect. Build, run the tests, run scripts/build-app.sh.
Give me the hand test table with what you could not check. Do not commit.
```

### 3.6 A click opens the exact pane

**Goal:** from the notification to the right pane in one click.

**Files:** `AlertController`, `AppDelegate`, `WorkspaceController`.

**Behaviour**
- One function, `AppDelegate.openPane(_:)`: focus the pane if it is still open, then `showMainWindow()`. `showMainWindow` already brings the window back from the Dock. The menu bar uses the same function in 3.8.
- `WorkspaceController` gives access to its existing `focusPane`, with a check that the pane is open. If it is not, nothing changes in the tabs. Write one `debug` line.
- `showMainWindow` already runs when the app becomes active. Calling it twice must do no harm.
- The delegate function `didReceive` can arrive on any thread: go to the main thread, open the pane, then call the completion handler. Call it in every case.
- React only to the default click (`UNNotificationDefaultActionIdentifier`).
- The id in the notification is untrusted text. Use `PaneID(uuidString:)`; a wrong one only opens the app.
- **Check first:** does a hidden app come back? If not, add `NSApp.unhide(nil)` in `showMainWindow`.

**A small known problem.** If macOS makes the app active *before* it reports the click (see your notes from 3.1), the pane that was focused before counts as "looked at" for a moment. If it was Done, it becomes Ready although you wanted another pane. Do not add a delay for this now. Test it, and report how it behaves.

**Automatic tests:** none new. `PaneID(uuidString:)` and `WorkspaceModel.focus` for an unknown pane must have a test; add one if it is missing.

**Hand test**

| Do this | You should see |
|---|---|
| Tab 1: `sleep 5; ask`. Go to tab 3, then the browser. Click the banner. | The app is in front on tab 1; you can type there at once |
| The same with the pane inside a split | The right side has the focus |
| The same with the window in the Dock (Cmd+M) | The window comes back on the right pane |
| The same with the app hidden | The same |
| The same with our window in another Space, and full screen | macOS moves to it |
| Get two banners from two tabs, click the older one in Notification Centre | The older one's pane; the other notification stays |
| Tab 1 is Done and focused; you are in the browser; click a banner of tab 2 | Tab 2. Note if tab 1 is still Done. |
| `kill -9` the app while a notification is shown, then click it | The app starts normally, with one new tab |

**Success criteria**
- [ ] The exact pane opens in every row
- [ ] An old or unknown id never crashes and never changes the tab
- [ ] There is one function to open a pane from outside, and one to focus a pane

**Do not:** answer or type anything in the pane; add buttons; open a second window; copy the code of `showMainWindow`.

**Cursor prompt**
```text
Read AGENTS.md and STEP-3-PLAN.md fully. Build only sub-step 3.6.
Add AppDelegate.openPane and use the existing focusPane and showMainWindow. Do not write a second way to focus a pane.
Treat the notification id as untrusted. Always call the completion handler.
Build, run the tests, run scripts/build-app.sh, and give me the hand test table with what you could not check. Do not commit.
```

### 3.7 Next Waiting Agent

**Goal:** Cmd+Shift+A walks through the agents that need you.

**Files:** `AppMenu` (and `AppMenuTarget`), `WorkspaceController`.

**Behaviour**
- "Next Waiting Agent" in the View menu, Cmd+Shift+A. Nothing uses this shortcut now ("Select All" is Cmd+A).
- `WorkspaceController` asks `AgentOverview` for the next pane, then calls the existing `focusPane`. That also removes its notification and marks a result as read.
- `AgentOverview` decides everything. The controller has no list and no index.
- Key monitor: a key with Cmd is already ignored in `PaneKeyMapping`, so the shortcut never counts as typing in the pane.

**Automatic tests:** in 3.4.

**Hand test** (three tabs plus one empty tab)

| Do this | You should see |
|---|---|
| Tab 1: `sleep 10; ask`, tab 2: `sleep 12; ask`, tab 3: `sleep 14; ask`. Go to tab 4 and wait. | Three amber pause marks |
| Press Cmd+Shift+A four times | Tab 1, 2, 3, 1 |
| In tab 2 type `1`, then press the shortcut twice | Tab 1, then tab 3. Tab 2 no longer waits, so the order starts again at the longest wait. (Delete the `1` later.) |
| Make one tab Done, then one Failed, and nobody waiting. Go to tab 4. Press three times. | The Done tab, the Failed tab, then nothing |
| Nobody waits and nothing is unread | Nothing happens |
| Press it while renaming a tab | Nothing breaks |

**Success criteria**
- [ ] The order is as in section 4.3
- [ ] No letter "A" arrives in the shell

**Do not:** add a global shortcut; add a "previous" shortcut; play a sound when nobody waits.

**Cursor prompt**
```text
Read AGENTS.md and STEP-3-PLAN.md fully. Build only sub-step 3.7. Section 4.3 has the exact order, already built in AgentOverview.
Add the View menu item with Cmd+Shift+A and use the existing focusPane.
Build, run the tests, run scripts/build-app.sh, and give me the hand test table with what you could not check. Do not commit.
```

### 3.8 The menu bar item

**Goal:** you see all agents from any app.

**Files:** add `MenuBarItem.swift`. Change `AppDelegate`, `WorkspaceController` (only to give the title of a pane, already used by the alerts).

**Behaviour**
- Section 4.4 is the exact design. Use `NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)` and keep a strong reference.
- Counts and rows come from `AgentOverview`. The marks come from `StatusMark`, drawn into a template image; do not draw them a second time. The plain symbol is `terminal`; it exists on this Mac.
- `AppDelegate` updates it from the same `store.onChange`. Change the button only if the counts are different, because events come often.
- The counts are a text with small symbols in it. **Check first:** do they follow a light and a dark menu bar? If not, draw symbols and numbers into one image with `isTemplate = true`.
- Build the rows in `menuNeedsUpdate`, not at every event. Row titles use the same place function as the notifications.
- A row calls `AppDelegate.openPane`. "Open Agent Terminal" calls `showMainWindow`.
- Opening the list must not bring our app to the front.
- The counts have a VoiceOver text and the same text as a tooltip.
- If the menu bar is full, macOS hides items without telling us. We cannot fix that.

**Automatic tests:** counts and order are tested in 3.4.

**Hand test**

| Do this | You should see |
|---|---|
| Open the app | Only the plain symbol. The list says "No agents running". |
| `$F UserPromptSubmit` in two tabs | Working 2 |
| `sleep 5; ask` in a third tab, go to the browser | Needs you 1, Working 2 |
| Click the item while in the browser | The browser stays in front. The waiting pane is the first row. |
| Click a row | That pane opens and has the keyboard |
| Make a tab Failed, look at it, leave | The failed count goes away. The tab keeps the red mark. |
| Hide the app, send events with `sleep` | The counts are still right |
| Close a Working tab | The count goes down |
| Switch macOS between light and dark | The symbols are readable |
| Open the list with the keyboard (Ctrl+F8) and with VoiceOver | Rows and counts are spoken in words |
| Cmd+Q | The item is gone |

**Success criteria**
- [ ] The counts always match the tab icons
- [ ] Zero counters are not shown
- [ ] No commands or messages are in the menu, only project, tab and status

**Do not:** use SwiftUI `MenuBarExtra`; add settings, Quit, answers or wait times; blink or animate; hide the Dock icon.

**Cursor prompt**
```text
Read AGENTS.md and STEP-3-PLAN.md fully. Build only sub-step 3.8. Section 4.4 is the exact design.
Read everything from AgentOverview. Keep no second copy of a status. Use AppDelegate.openPane for clicks.
Build, run the tests, run scripts/build-app.sh. List visual checks for me; do not claim you saw them. Do not commit.
```

### 3.9 Check with real Claude, then finish

**Goal:** you can work in the browser for an hour and trust the alerts.

**Before you start:** use `~/Desktop/agent-test` and `claude --permission-mode default`. Keep the log stream open.

**These things are not certain. Check them first:**

| Question | How to check | If it is different |
|---|---|---|
| Does `permission_prompt` really give no second alert? | Ask for `touch a.txt`, wait 15 seconds in the browser | Add the event order as a failing test in 3.4's tests, then fix the rule |
| Is the final message in `Stop` always there? | Look at five Done notifications | The fallback text appears. That is fine. |
| Does a locked screen count as "not on screen"? | `sleep 20; ask`, lock with Ctrl+Cmd+Q, wait, unlock | If there is no alert, report it. Do not build a fix without asking. |
| Does "Show previews: When Unlocked" hide the text on the lock screen? | Set it and repeat the test above | Report it |
| Does a new build make macOS ask again or stop the alerts? | Build, Cmd+Q, open, `sleep 5; ask` | If it asks: note it. If alerts stop: use Notifications…, and report it. |
| Does `/loop` give too many Done alerts? | Only if you use `/loop` | Known limit, risk 4 |

**If something is wrong:** first a failing test with the real event order, then fix the shared rule, then correct the table in this file. Never fix it in a view.

**Finish:** tick step 3 in `PLAN.md`, correct the rows named in section 10, delete `~/Desktop/notify-check`, and remove code that nothing uses.

**Hand test:** the checklist in 8.1. **Success criteria:** every box is ticked, or listed with its log.

**Do not:** start step 4; hide a problem with a delay; use a project with real work.

**Cursor prompt** (only if something is wrong)
```text
Read AGENTS.md and STEP-3-PLAN.md fully. We are in sub-step 3.9.
This went wrong: <what you did, what you saw, what you expected>
Log lines: <paste; check first that they contain nothing private>
If it is a rule, write a failing test in AgentCoreTests first, then fix the shared rule. If it is macOS behaviour, explain it before you change code.
Update the tables in STEP-3-PLAN.md if a rule changed. No timers. Do not commit.
```

## 8. Final checklist and undo

### 8.1 Final end-to-end checklist

- [ ] `swift test` passes; `swift build` has no new warnings
- [ ] Give Claude a task and go to the browser: Done alert, done sound, start of the final message
- [ ] Ask "Use Bash to run: touch hello.txt" from the browser: the other sound, and the command in the text
- [ ] "Ask me a multiple-choice question": the question is in the notification
- [ ] Click each of them: the exact pane, ready to type
- [ ] Watch a pane while it finishes: no alert. The same for a pane beside it.
- [ ] Be in the app on another tab: alert
- [ ] Wait 15 seconds at a permission prompt: only one alert
- [ ] Answer in the pane: its notification is gone
- [ ] Three agents finish together: three notifications, each opens its own pane
- [ ] Three agents wait: Cmd+Shift+A goes through them, longest wait first
- [ ] Turn off Wi-Fi and ask something: a Failed alert in the end (Claude may retry for some minutes)
- [ ] Close a pane with a notification: it is gone; the menu bar count is right
- [ ] Focus mode on: no banner, the count is right
- [ ] Notifications off in System Settings: icons, count and shortcut still work, no error
- [ ] App hidden, in the Dock, in another Space, full screen: alert and click work
- [ ] Never during this list: the app comes to the front by itself, or your typing goes to the wrong place
- [ ] Search the saved log for a word from a prompt, a command and an answer: no hits
- [ ] With D1 = yes: Claude starts a dev server and stops: Done

### 8.2 Undo or turn off

- **No banners or sounds:** System Settings > Notifications > Agent Terminal > off. Counts and the shortcut still work.
- **Quiet for an hour:** turn on a Focus mode.
- **Banners disappear too fast:** in the same place, choose "Persistent" (or "Alerts") instead of "Temporary" ("Banners").
- **No status and no alerts:** Agent Terminal menu > Disconnect Claude Code…
- **Go back to step 2:** return to the git commit from before 3.2. Step 3 writes no files and changes no Claude settings, so nothing else is left. macOS keeps an "Agent Terminal" entry in its notification settings; it does no harm.

## 9. Open risks

1. **Local signing.** Nobody has proved yet that notifications work with `--sign -`, or after a new build. 3.1 decides. The fallback is the panel.
2. **App in front, nobody at the desk.** The pane is "on screen", so there is no alert. A later version could use the time since the last key press. Not now.
3. **Short sessions.** `claude -p "..."` sends `Stop` and then `SessionEnd` almost at once. The Done notification may be removed before you see it.
4. **Many Done alerts.** `/loop`, or background work that wakes Claude up, gives Done each time. Step 5 changes this only for queued prompts.
5. **Wrong status gives a wrong alert.** Step 2 guesses "Working" after you press Return or a number. If the guess is wrong, `permission_prompt` corrects it after about 6 seconds and you may get an alert for a prompt you just saw.
6. **Several agents in one pane.** Subagents share one status and so one notification. A second request while the first waits gives no new alert.
7. **Private text on screen.** A command in a notification can be seen by others. See section 5.
8. **Order of "active" and "click".** See 3.6. It can mark one Done as read too early.
9. **Not every prompt has a `PermissionRequest`.** For a sandbox network prompt Claude sends only `permission_prompt`. That alert is about 6 seconds late, and the text is general.
10. **Two copies of the app.** Both use the same bundle id. The second one clears the first one's notifications at start. Use one copy.

## 10. Where this plan differs from `PLAN.md` and `STEP-2-PLAN.md`

| The older plan says | This plan | Reason |
|---|---|---|
| Test notification inside the app | A separate throwaway app | No test code to remove later |
| Ask for permission when the user connects | Also a menu item "Notifications…" | You connected in step 2 already, so Connect would never ask |
| Silent if the pane is visible in the selected **tab** | In the selected **group** | Every pane has its own tab; panes side by side form a group |
| Silent when "the app is in front and the pane is visible" | The window must also be really visible | In the Dock or in another Space the app can still be "in front" |
| "Use built-in Mac sounds" | The same sounds, copied into the app | Apple's docs name only the app bundle and Library folders |
| "Oldest unread Done or Failed" | Failed gets a "seen" mark | In step 2, Failed stays Failed after you look, so it would be "unread" for ever |
| Menu bar: "2 working, 1 waiting" | Also Done and unread Failed | With a Focus mode on, the count is the only sign |
| Longest wait | An order number, no time | Only the order is needed now. The inbox in step 4 can add a time when it shows one. |
| `Stop` with background tasks means Working | Not for `shell` and `monitor`, if D1 is yes | A dev server would block every Done alert |
| Step 2: events never keep messages or commands | `HookEvent` has a short `alertText` for a moment | The notification needs it. It is cut, not stored and not logged. |
| Step 2: `onChange` gives a pane id; `remove` is silent | It gives a `StatusChange`; `remove` reports too | Alerts need old and new status. Notifications and counts must also react when a pane closes. |
| Step 2: focus always means "viewed" | Only if the app is in front and visible | Otherwise a Done is cleared while you are in the browser |
