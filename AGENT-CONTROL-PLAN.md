# Agent control plan: dashboard, timeline, health, tasks and handoff

The feature after `GIT-DEVELOPMENT-PLAN.md`. `AGENTS.md` still applies in full.
Build one sub-step (C1 to C8) at a time and do its test before the next one.

**C9 (section 18) replaced the side panel of section 4.2 with a conversation. Where it differs from the text or the design file, C9 decides.**

**The design is `design/agent-control.html`.** Open it in a browser and click through it. If a sketch or text here is unclear, the design decides how it looks and this file decides how it behaves.

**What needs the Git plan:** C2 to C5 can be built without it. C6 needs G3, C7 needs G7, C8 needs G2.

## Decisions (agreed on 2026-12-31)

| # | Question | Decision |
|---|---|---|
| D1 | Claude Code has its own agent screen, `claude agents`. Why build ours? | **Build ours.** Theirs is for background sessions, without a tab. Ours shows the agents in your tabs, with your queue, inbox, diff and merge. |
| D2 | Where is the dashboard? | **In the main window, in front of Tab 1, with Cmd+0.** Not a second window. |
| D3 | Pause and Resume? | **Left out.** Claude Code has no real pause, and it is not useful enough. You can still press Esc in the tab yourself. |
| D4 | What does "Stop" do? | **It closes the agent's tab,** after one question. Branch, folder and files stay. |
| D5 | When may Task B start by itself after Task A? | **When A is merged, or when A's own tests pass.** Never only because Claude says "done". |
| D6 | Show progress in percent? | **No.** Claude does not report it, so a number would be invented. Show what it is doing, what it did, and for how long. |
| D7 | Are tasks kept after quitting? | **Yes, in one private file on this Mac.** After a restart nothing starts until you say so. The timeline is not kept. |

## 1. Goal

You see in two seconds which agent needs you, what the others are doing, and what starts next. Starting a new agent means writing one task.

**Before:** you click through six tabs and read terminal text to find out who is stuck.

**After:** Cmd+0. One agent asks for permission, one repeats the same error, two are fine. You answer, help and go back to work.

| Your feature | Where in this plan |
|---|---|
| Agent dashboard | 4, C3 |
| Agent activity timeline | 5, C2 and C3 |
| Agent health monitor | 6, C4 |
| Stop one or all (no pause, D3) | 7, C5 |
| Task-based agent launching | 8, C6 |
| Agent groups | 8.3, C6 |
| Task dependencies | 9, C7 |
| Agent handoff | 10, C8 |

**Not in this plan:** pause and resume, costs and tokens, agents other than Claude Code, background and cloud sessions, tasks at a set time, a board with columns to drag, agents that give each other work without you, statistics.

## 2. Safety rules

1. **The app never presses Esc for you.** On a permission prompt Esc means "No".
2. **Stop always asks first,** and never deletes a branch or a file.
3. **The health monitor only tells.** It never stops, restarts or prompts an agent.
4. **A task starts by itself only if you wrote it, chose its condition, and the condition is proven.** Any doubt: it waits and says why.
5. **Nothing starts by itself after the app was restarted.**
6. **You see the full handoff text before it is sent.**
7. **Allow is never one click in the list.** Only the side panel has it, with the full request, and through the same code as the inbox.
8. Tasks, commands, file names, errors and handoffs are never logged. Log ids, kinds, counts and durations.

## 3. Look and feel

The app's own style: near-black, thin lines, small quiet type. The design adds only one new element.

**The pulse.** Each agent has a row of 40 small bars, one for each 30 seconds of the last 20 minutes. It uses the same rounded bar as the app's status marks. You learn to read it without words: grey and flat is reading, tall is editing, red is failing, hollow is waiting for you.

| Activity in these 30 seconds | Bar |
|---|---|
| Nothing known, or Claude is thinking | 3 points, dim |
| Reading or searching | 7 points, grey |
| Running a command, or another tool | 12 points, cyan |
| Editing a file | 18 points, accent |
| Waiting for you | 12 points, amber **outline** |
| Something failed | 18 points, red |

Several in one slot: the lowest row of this table wins. Height and outline carry the meaning, so it also works without colour. A tooltip says it in words.

**Rules for all screens**
- One accent button per screen. Amber means "you", red means "failed", and neither is decoration.
- Every status has its mark **and** a word.
- Only the newest bar moves, softly. With Reduce Motion nothing moves.
- Rows never jump under your mouse. While the pointer is over the list, new sorting waits.
- Sizes and spacing come from the design file. Colours come from `Theme`; the cyan of the pulse becomes `Theme.activityRun`.
- Narrow window (under 960 points): the side panel lies over the list and closes with Esc.
- No agents and no tasks: one sentence, "Write a task and an agent starts on it.", and the New task button.

## 4. The dashboard (Cmd+0)

"Agents" is a fixed place in front of the first tab. Cmd+0 opens it and goes back to the tab you came from. It replaces the terminals on screen; the shells keep running.

**While it is open, only the terminal of the chosen agent is visible (section 19).** `isOnScreen` must return false for every other pane, and `refreshAfterUserFocus` must not mark the focused pane as seen. Otherwise alerts stay silent, Done turns into Ready, and held permission requests are let go, although you saw nothing.

### 4.1 The list

| Section | Contains |
|---|---|
| Needs you | Waiting for permission, asking a question, failed |
| Working | Working. A health note replaces the "now" line. |
| Waiting to start | Tasks that have not started |
| Stopped | Tasks that ran before and whose tab is closed |
| Finished | Done, or Ready after at least one turn |

- Empty sections are hidden.
- Order inside a section: as in `AgentOverview`, longest first. Extend that type; do not write a second order.
- Each row: mark, name, project, **one** line about now, pulse, time in this state.
- The name is the tab's title. The project is the repository folder. Branch and goal are in the side panel.
- An agent that you started by hand in a tab is listed too. It simply has no task text.
- **Status, Project, Goal** changes only the grouping. In Project and Goal, a section head says "2 of 5 finished", and its right-click menu has "Stop all in this group…".

### 4.2 The side panel

From top to bottom: name and state; the request or the health note, if there is one; the timeline; the buttons.

| State | Buttons |
|---|---|
| Needs you | Allow and Deny, or the question form, exactly as in the inbox (reuse `RequestDetailView` and `QuestionDetailView`). Open tab, Hand off, Stop |
| Working | Open tab, Hand off, Stop |
| Failed | Open tab, Hand off, Stop |
| Finished | Review, Hand off, Merge (both from the Git plan) |
| Waiting to start | Start now, Edit, Remove |

A click selects. Double-click or Return opens the tab. Up and Down move. The keys for Allow and Deny are those of the inbox. Plain Return never allows anything.

## 5. The activity timeline

### 5.1 Where it comes from

Today the app asks for `PreToolUse` only for questions, so it learns about a tool when it is already over. To show "Running `npm test`, 4 minutes", it needs the start too.

- **One new hook entry:** `PreToolUse` for every tool except the question, with the matcher `^(?!AskUserQuestion$)`. It uses the short command that cannot answer (`canAnswer: false`), so it can never allow or deny.
- `HookEvent` reads `tool_name`, `tool_input`, `tool_use_id`, `error` and `duration_ms`. Start and end belong together by `tool_use_id`.
- **You must connect once more.** The app already notices this and offers "Update Claude Connection…". Until then the timeline shows only finished steps.
- The new entry runs before every tool. Measure the delay in C1.

### 5.2 What is shown

| Event | Text |
|---|---|
| `Read`, `Grep`, `Glob` | "Read 8 files", "Searched 5 times" |
| `Edit`, `Write`, `NotebookEdit` | "Edited `src/Checkout.tsx`" |
| `Bash` | "Ran `npm test`" with its time. A failure adds the first useful line of the error. |
| `Agent` | "Asked a helper agent" |
| `WebFetch`, `WebSearch` | "Looked at `example.com`", "Searched the web" |
| Any other tool | "Used" and its name |
| Status changes | Task started, waiting for you, answered, interrupted, finished, failed |

- Newest first. The same kind in a row becomes one line that opens on click.
- "Running tests" is not guessed: the command itself is shown.
- Steps of subagents are indented under "Asked a helper agent".
- Paths are shown from the worktree on. Texts go through `VisibleText.show` and are cut at 200 characters.
- **Never kept:** file contents, command output, or the text inside an edit. Since C9 your prompts and Claude's answers are kept, in memory only.
- 500 entries per pane, in memory. Closing the pane deletes them.

An `ActivityLog` in `AgentCore` keeps the entries. It holds no status; that stays in `AgentStore`.

## 6. The health monitor

| Note | When | Not when |
|---|---|---|
| "Quiet for 6 minutes" | Working, no tool is running, no event for 5 minutes | Waiting for you; a tool or a helper agent is running |
| "`npm run build` has run for 7 minutes" | The same command for 5 minutes | It runs in the background, such as a dev server |
| "The same error 3 times in a row" | The same tool, and the same first line of its error, 3 times without a success of that tool in between | You interrupted it |
| "Usage limit reached", "Not signed in", "Claude's servers had a problem" | `StopFailure` with `rate_limit`, `authentication_failed`, `server_error`. Other kinds: "Claude stopped with an error" | |

- The words are careful on purpose. Long thinking looks the same as being stuck, and failing tests are normal while fixing them.
- Comparing errors: ignore numbers and times, so "failed in 9.1s" and "failed in 8.7s" are the same.
- The Mac slept: all clocks start again when it wakes.
- A note goes away by itself with the next good sign.
- **One silent notification** for each note and turn, if you are not looking at the app. No sound, because it is only a hint. `StopFailure` already has its alert, so no second one.
- The side panel offers what helps: Open tab, Stop. Nothing happens without a click.
- The limits are named constants in one place.

## 7. Stop

**Stop** is the existing `closeTab` with its question. With a worktree it adds: "The branch and its files stay. You find them in the Git panel." It also works for an agent that waits for you: its request is let go without an answer, as when you close a tab today.

**Stop all…** is in the View menu, and for one project or goal in the right-click menu of its section head.
- It asks **once**, with the names of the agents, and also names queued prompts that would be lost. Return means Cancel.
- It closes the tabs with an agent. Tabs with a normal shell stay open.
- Tasks that wait for a stopped task do not start (section 9).

## 8. Tasks

### 8.1 What a task is

`AgentTask`: id, text, project folder, name (also of the branch), goal, start condition, state, and the pane while it is open.

States: **waiting**, **starting**, **running**, **merged**, **stopped**. While it is running, everything else comes from `AgentStore` and Git. No copies.

### 8.2 New task (Cmd+Shift+N)

This is the sheet from G3 with three more fields. Extend that one; do not build a second.

| Field | Default |
|---|---|
| Task | Empty, with the cursor in it |
| Project | That of the focused tab. The list has open and recent projects, and "Choose folder…". |
| Name | Made from the task (G3) |
| Goal | The last one used in this project, or none |
| Start | Now. Or after a task of the same project (9). |

- Write, Cmd+Return, done. Everything else has a good default.
- "Start from" (current commit or remote) of G3 stays, under "More".
- Starting is exactly 4.2 of the Git plan: tab, worktree, Claude, prompt. All its checks and refusals apply.
- A project that is not in Git: allowed, with "No own branch. The agent works directly in this folder." Task conditions are then off.
- It opens the new tab only if you started from a tab. From the dashboard you stay there and see the new row.

### 8.3 Groups

- **Project** comes by itself: the repository, by `--git-common-dir`.
- **Goal** is a short name you type, such as "Spring launch". It can span projects. It is only a label: it disappears when no task uses it.
- A tab that you opened by hand can get a goal in its right-click menu.

### 8.4 The file

`~/Library/Application Support/AgentTerminal/tasks.json`, in the folder that is already `0700`; the file is `0600`.

- It has the task fields only. No activity, no Claude messages, no handoff texts.
- Written completely and then swapped, so a crash cannot leave half a file.
- Broken or from a newer version: keep it under another name, start empty, and say so.
- One unreadable task is skipped and does not take the others with it.
- **After a restart:** a running task becomes "Stopped when the app closed", with "Open" (4.3 of the Git plan). Waiting tasks stay, with the line "2 tasks are waiting. [Continue]". Until you press it, none of them starts.
- Merged tasks are removed after 7 days, or with "Clear finished".

## 9. Task B after Task A

**The trap:** B gets a fresh worktree. If A is only "done", its work is on its own branch, and B would not see it.

| Condition | B starts when | B starts from |
|---|---|---|
| **After A is merged** (default) | You merged A in this app, or A's own commits are found in the target branch. A new branch without a commit does not count. | The current commit of the main folder, which now has A |
| **After A passes its tests** | A is Done, everything is committed, and your test command (G7) succeeds for exactly that commit | A's branch, so B builds on A |

- The second one needs a test command for the project. Without it the choice is off and says why.
- When A becomes Done, the app runs the tests by itself. You allowed that by choosing the condition.
- A is Done but not committed: B waits with "checkout-form has uncommitted work".
- Tests fail: B waits with "The tests of checkout-form failed". A new commit in A tests again. At most one test run per commit.
- Claude's last message is a question: A does not count as Done (as in step 5, D1).
- A is stopped or removed: B waits and asks "Start now" or "Remove".
- B can wait for several tasks: all must be merged. "Passes tests" works with one task only, because B can start from only one branch.
- Circles are impossible: the list never offers tasks that already wait for this one. A file with a circle: those tasks do not start and say why.
- B built on A's branch and A is not merged yet: merging B would bring A along. The merge sheet says "Also contains checkout-form".
- Two tasks become free at the same moment: they start one after the other, in list order.

The start uses `claude --worktree <name>` from A's folder with `baseRef: "head"`. The docs say that inside a worktree this means *that* worktree's commit. **C1 must prove it,** and also where the new folder is created. If it is wrong, make B's worktree with `git worktree add` from A's commit.

## 10. Handoff

You give an agent's work to another one: because the first is stuck, or because its part is done.

**To a new agent:** it starts from A's branch, as in 9, with the handoff as its task. Uncommitted work would be missing, so the sheet says so and offers "Ask to commit".
**To an agent that is running:** the text goes into its prompt queue. It keeps its own branch, so the text names A's commit id. It can read that commit, because all worktrees share one repository. Only agents of the same project are offered.

The text is built from parts you can switch off, and you can edit all of it:

| Part | From |
|---|---|
| Task | The task text |
| Summary | Claude's last message, or the answer to "Ask the agent for a summary" |
| Changed files | Git: base to now (3.4 of the Git plan). Paths only, at most 50, then "and 12 more". |
| Branch and commit | Git |

- **Ask the agent for a summary** sends one prompt to A: "Write a short handoff note: what is done, what is missing, what to watch out for. Do not change any files." Its next `Stop` fills the field. Only offered when A can take a prompt.
- For this, the app keeps the **last** message of each agent, in memory, until the next one or until the pane closes. Until now it was used once and dropped, so change the comment in `HookEvent`.
- Hidden characters are shown with `VisibleText.show`, because the text of one agent becomes the instruction of another. Limit: `QueueText.promptLimit`.
- A is not stopped. Afterwards the panel offers "Stop checkout-form".
- Claude Code can also send messages between sessions by itself. We do not use it here: there Claude writes the text, and you would not see it first.

## 11. What was checked, and what must still be checked

**From the docs on 2026-12-31** ([hooks](https://code.claude.com/docs/en/hooks.md), [interactive mode](https://code.claude.com/docs/en/interactive-mode.md), [worktrees](https://code.claude.com/docs/en/worktrees.md), [tools](https://code.claude.com/docs/en/tools-reference.md)):

| Fact | Effect here |
|---|---|
| On a permission prompt, Esc means No | Safety rule 1 |
| `Interrupt` comes when you stop a turn with Esc | The timeline shows "interrupted" |
| Cancelling a running tool sends no `PostToolUseFailure` | `Interrupt` must also end all open steps |
| Newer models do not have Claude's task list by default, so `TaskCreated` never comes | D6: no percent |
| Foreground commands stop after 2 minutes by default, at most 10, or move to the background | The limit of 5 minutes in section 6 is useful |

**Checked in the code:** `isOnScreen` uses the selected tab group, so the dashboard needs the change in section 4. `lastMessage` is not kept today. An old connection is recognised as "outdated".

**The design was drawn and looked at** as four pictures: dashboard with a request, with a health note, new task, handoff. Grouping by project and goal and the narrow window are not in it yet.

## 12. Sub-steps

### C1 Check with real Claude

A small script outside the repo, in `~/Desktop/agent-test`. The app does not change.

- [ ] The matcher `^(?!AskUserQuestion$)` works, and a question still arrives only once
- [ ] `PreToolUse` and `PostToolUse` have the same `tool_use_id`, also for subagents and tools that run at the same time
- [ ] The delay of the extra hook for 50 quick reads. **More than 50 ms per tool: stop and tell the user.**
- [ ] What closing the tab does to a worktree without changes
- [ ] `claude --worktree b --settings '{"worktree":{"baseRef":"head"}}'` started inside worktree `a`: does `b` contain a's commit, and where is its folder?
- [ ] Section 11 is corrected

### C2 Activity

| File | Its one job |
|---|---|
| `Sources/AgentCore/Agents/ToolStep.swift` | Tool fields of an event to kind and short text |
| `Sources/AgentCore/Agents/ActivityLog.swift` | Entries of each pane; joins start and end; groups; the 40 pulse slots |

**Tests:** `startAndEndBelongTogether`; `endWithoutStart` (old connection); `interruptEndsOpenSteps`; `parallelTools`; `everyToolKind`; `unknownToolIsFine`; `brokenFieldsAreFine`; `contentsAreNeverKept`; `sameKindIsGrouped`; `oldEntriesAreDropped`; `pulseSlots`; `failureWinsInASlot`; in `ClaudeHooksTests`: `oldConnectionIsOutdated`, `questionHasOneEntry`.

- [x] The new hook cannot give a decision
- [x] The log has no command and no path

### C3 Dashboard

| File | Its one job |
|---|---|
| `Sources/AgentCore/Agents/DashboardModel.swift` | Sections, order, "now" line and allowed buttons |
| `Sources/AgentTerminal/Dashboard/DashboardView.swift`, `AgentRowView.swift`, `PulseView.swift`, `AgentDetailView.swift`, `TimelineView.swift` | The screens, in SwiftUI |
| `Sources/AgentTerminal/Dashboard/DashboardController.swift` | Shows and hides it, and connects the buttons |

`PulseView` draws with one `Canvas`, not 40 views. Refresh once a second, only while visible.

**Tests:** `everyStatusHasASection`; `orderMatchesOverview`; `buttonsForEveryState`; `groupsByProjectAndGoal`; `emptyDashboard`; `noPaneIsOnScreenWhileOpen`.

- [ ] Compare it with the design, side by side
- [ ] Draw both other groupings and the narrow window, and show them to the user first
- [x] Done stays unread, and requests stay held, while only the dashboard is open
- [ ] Works with the keyboard only and with VoiceOver
- [ ] 20 agents stay smooth

### C4 Health

`Sources/AgentCore/Agents/HealthRule.swift`: activity, status and time in; one note or none out.

**Tests, with a fake clock:** every row of section 6 and its "not when"; `sameErrorWithOtherNumbers`; `successResetsTheCount`; `sleepResetsTheClock`; `oneNotificationPerTurn`; `noteDisappears`.

- [ ] A long think shows "Quiet", and nothing else happens

### C5 Stop

| File | Its one job |
|---|---|
| `Sources/AgentCore/Agents/StopPlan.swift` | Which tabs "Stop all" closes, and the text of the question |

The closing itself is the `closeTab` that exists. Split its question from the closing, so that many tabs need only one question.

**Tests:** `onlyTabsWithAnAgent`; `onlyTheChosenGroup`; `namesQueuedPrompts`; `nothingToStop`.

- [x] Cancel closes nothing
- [ ] Waiting requests are never answered by Stop

### C6 Tasks and groups

| File | Its one job |
|---|---|
| `Sources/AgentCore/Tasks/AgentTask.swift` | One task and its states |
| `Sources/AgentCore/Tasks/TaskList.swift` | Add, change, remove, group |
| `Sources/AgentCore/Tasks/TaskFile.swift` | Reads and writes `tasks.json` |
| `Sources/AgentTerminal/Tasks/TaskController.swift` | Starts tasks and connects them to panes |

`NewTaskSheet.swift` from G3 gets the new fields.

**Tests, in temporary folders:** `savesAndLoads`; `brokenFileIsKept`; `oneBadTaskIsSkipped`; `newerVersionIsNotTouched`; `fileIsPrivate`; `nothingStartsAfterARestart`; `runningBecomesStopped`; `sameTaskNeverStartsTwice`; `emptyGoalDisappears`.

- [x] From Cmd+Shift+N to a working agent without touching the mouse

### C7 Dependencies

`Sources/AgentCore/Tasks/StartRule.swift`: may this task start, from which commit, and if not, why.

**Tests:** both rows of the table in 9 and every line below it; `doneIsNotEnough`; `testsForAnOldCommitDoNotCount`; `circleNeverStarts`; `afterSeveralTasks`; `gitErrorMeansWait`.

- [ ] B really contains A's work, for both conditions

### C8 Handoff

`Sources/AgentCore/Tasks/HandoffText.swift` (builds the text), `Sources/AgentTerminal/Tasks/HandoffSheet.swift`.

**Tests:** `everyPartCanBeOff`; `manyFilesAreCut`; `hiddenCharactersAreShown`; `tooLongIsRefused`; `summaryComesFromTheNextStop`; `otherProjectIsNotOffered`; `notSentKeepsTheText`.

- [x] The other agent gets exactly the text that was shown

**Finish:** search the log for a task text, a file name and a command: no hits.

## 13. Test by hand

Only in the practice folder, with at least one commit.

| Step | Do this | You should see |
|---|---|---|
| C3 | Start three agents, press Cmd+0 | All three, the waiting one on top |
| C3 | Let an agent finish while the dashboard is open | An alert comes; "Done" stays until you open the tab |
| C3 | Allow a request in the side panel | Claude goes on |
| C3 | Look at the pulse in greyscale | You can still tell editing from waiting |
| C4 | Ask Claude to run `sleep 400` | After 5 minutes the note names the command |
| C4 | Let the same command fail three times | "The same error 3 times in a row", one silent notification |
| C5 | Stop all, with two agents and one normal shell | One question with both names; the shell stays open |
| C5 | Stop an agent that waits for permission | Nothing was allowed; its branch is still in the Git panel |
| C6 | Write a task, press Cmd+Return | New branch, new folder, Claude at work |
| C6 | Quit with two waiting tasks, open the app | Both are there; nothing starts before Continue |
| C7 | B after "A is merged"; let A finish, then merge | B starts only after the merge and has A's files |
| C7 | B after "A passes its tests", with `false` as the test command | B waits and says that the tests failed |
| C8 | Hand a half-done task to a new agent | It continues from A's branch and knows what is missing |
| C8 | Hand off to a busy agent | The text is in its queue |

**Done when:** you run a small project with four tasks, two of them depending on others, from the dashboard, and open a terminal only when you want to.

## 14. Open risks

1. **More agents use up your Claude limit faster.** Tasks that start by themselves add to that. The app shows the limit error, but cannot see it coming.
2. **"Tests pass" is only as good as your tests.** B then builds on A's mistakes. "After A is merged" has your eyes in between.
3. **Health notes will sometimes be wrong.** That is why they are quiet and do nothing. Adjust the limits after a week of real use.
4. **The text of a handoff can contain bad instructions** that A read in a file or on a website. You see it before it is sent, so read it.
5. **"After A is merged" can miss a merge** that you did elsewhere with squash or rebase, because the commits then have other ids. "Start now" helps.
6. **New Claude Code versions can rename tools.** They then appear as "Used X", and nothing breaks.

## 15. Changes to the other plans

- **Git plan, 4.2:** the sheet is extended in C6, so build it in G3 with room for more fields. Its button "+ New agent task" opens the same sheet.
- **Git plan, 4.3:** the Git panel stays the place for branches, the dashboard the place for agents. Both read the same state.
- **Step 6, sidebar:** it lists tabs by project. It should reuse the grouping of `DashboardModel`.
- **Step 7, action list:** Agents (Cmd+0), Stop All, Hand Off. Stop All gets no shortcut, because a wrong key would hurt.

## 16. Time

Claude's working time, rough. Your testing comes on top.

| C1 | C2 | C3 | C4 | C5 | C6 | C7 | C8 | Total |
|---|---|---|---|---|---|---|---|---|
| 5-10 min | 5-10 | 15-30 | 5-10 | 5 | 10-20 | 10-15 | 5-15 | **about 1 to 2 hours** |

## 17. Prompt for each sub-step

Use a new chat for each one, and commit when its hand tests pass.

```text
Read AGENTS.md, PLAN.md, GIT-DEVELOPMENT-PLAN.md and AGENT-CONTROL-PLAN.md fully,
and look at design/agent-control.html. Build only C1 of AGENT-CONTROL-PLAN.md.
Follow every detail of that sub-step and all rules in AGENTS.md.
Write its automatic tests first, then build and run them.
Tick the finished boxes, tell me how to run the app, give me its rows
of the hand-test table with anything you could not check, and stop.
```

## 18. C9: Talk to an agent (asked for on 2026-12-31)

**Why:** the page only offered to finish, merge or stop. You could not ask something, add a task, or run the work yourself first.

| Part | Behaviour |
|---|---|
| Left | All agents, small: name, one line, time. The pulse only while something happens. |
| Right | The conversation: your words, one bar for each step (click to open them), Claude's answer |
| Message field | Claude is ready: goes out now, before queued prompts. Claude is busy: into the queue of its tab. After an error: "Open tab", because Claude can show a menu there. |
| Try it | Runs your own command in the agent's folder, in a new tab. Remembered for each project. Empty: just a terminal. |
| Merge | Stays a choice. "Close, keep the branch…" ends an agent without merging. |

- Return in the list moves the cursor to the message field; Esc goes back. Return sends, Shift+Return makes a new line. Cmd+O opens the tab.
- While you write, Cmd+Return sends your message and never allows a request.
- Your own pause of the queue stays when you send a message. A prompt that may have arrived stays first.
- Prompts and answers: in memory only, at most 20,000 characters each, never logged, gone when the tab closes.
- Links in an answer open only websites.
- **New agent sheet:** one large text field. Project, start and goal are small menus under it; "Start from" is part of the start menu. The branch name follows the task, is always free, and can be changed. This replaces the form in 8.2.
- A stopped task says "Stopped", not "Waiting to start".

- [x] Rules and tests (`DashboardControls`, `AgentTurn`, `ReplyText`, `PromptQueue.say`)
- [x] The page, drawn with sample data in both widths, and its keys
- [ ] By hand, with real Claude: ask, add a task while it works, answer a question, Try it
- [ ] VoiceOver

## 19. C10: The real terminal on the page (asked for on 2026-12-31)

**Why:** our own conversation and message field did less than Claude Code itself. **This replaces "Right" and "Message field" of section 18.**

- The page shows the running terminal of the chosen agent. It is the same terminal as in its tab, moved, not a copy or a second session.
- A click on an agent, or Return in the list, puts the cursor in its terminal. Cmd+Option+Left goes back to the list, Cmd+Option+Right to the terminal.
- The terminal on the page counts as on screen: Claude asks for permission in it, and its alerts are not shown. On the Changes page it does not count.
- While you type in the terminal, Cmd+Return and Cmd+Delete never answer a request.
- Queued prompts, a health note and a request that is still held appear under the terminal.

- [x] The code
- [ ] By hand: type, answer a permission, switch agents, go to the tab and back
