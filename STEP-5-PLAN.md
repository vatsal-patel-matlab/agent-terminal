# Step 5: Prompt queue (detailed plan)

This file replaces the short "Step 5" text in `PLAN.md` while step 5 is built. `AGENTS.md` still applies in full.
Build one sub-step at a time and do its test before the next one.

**Finish step 4 first.** Step 5 needs `sendPrompt` and `PromptRule` from sub-step 4.8. They do not exist yet.

## Decisions (agreed on 2026-12-30)

| # | Question | Decision |
|---|---|---|
| D1 | Claude's last message ends with "?". Send the next prompt anyway? | **No, pause.** Otherwise your next task would be read as the answer. |
| D2 | May the queue hold prompts that start with `!` or `/`? | **Not in version 1.** `!` runs a shell command directly. Some `/` commands never report back, so the queue could not know that they arrived. |

## 1. Goal

You write down the next tasks, and Claude does them one after the other while you do something else.

**Before:** Claude finishes task 1. You see the alert, go back, type task 2, and wait again.

**After:** you add tasks 2 and 3 while task 1 runs. You get one alert when all three are done, or earlier if Claude needs you.

**Claude Code has its own queue. Why build ours?** If you type while Claude works, Claude may read your text in the middle of the current task. Our queue waits until the task is really finished. You can also see, change, reorder and pause it.

**Not in step 5:** one queue for several tabs, prompts at a set time, saving the queue to disk, sending to a tab without Claude, templates.

## 2. Safety rules

1. **A prompt is sent once or not at all.** If it is not clear whether it arrived, pause. Never try again without your click.
2. **Never send into the shell.** All conditions of `PromptRule` (section 8.3 of `STEP-4-PLAN.md`) must be true.
3. **Your own unsent text is never touched.**
4. **The queue never answers** a permission request or a question.
5. **Any doubt means pause,** and the reason is shown.
6. Prompts are never logged and never written to a file.

## 3. How it works

### 3.1 States of one queue

| State | Meaning |
|---|---|
| Waiting | Sends the first prompt when Claude finishes |
| Sending | The first prompt was sent; waits for Claude to confirm it |
| Paused | Does nothing until you press Resume. Always has a reason. |

An empty queue has no state and shows nothing.

### 3.2 When the next prompt is sent

1. A real `Stop` event changes the pane to Done. A quiet terminal is never enough.
2. The app waits 1 second. Claude may still go on by itself, for example with messages from its own queue.
3. If the pane is still Done or Ready and `PromptRule` allows it, the first prompt is sent.
4. Claude confirms with `UserPromptSubmit`. Only then is the prompt removed from the list.

You looked at the tab during the second in point 2, so Done became Ready: it is still sent.

**Claude is already Ready when you add the first prompt:** nothing starts by itself. The bar shows "Send now".

**`UserPromptSubmit` can come from something else,** such as a background helper that reports back. So compare the `prompt` field of the event with the text we sent. Ignore differences in spaces and line ends. Only a match confirms.

### 3.3 What pauses the queue

| What happens | Reason shown |
|---|---|
| No confirmation within 5 seconds | "Not sure this arrived. Check the tab." |
| You press Esc in Claude (`Interrupt`) | "You stopped Claude" |
| Claude stops with an error (`StopFailure`) | "Claude stopped with an error" |
| The session ends, or another session takes over the pane | "Claude was closed" |
| You have unsent text in the pane when it is time to send | "You have unsent text in this tab" |
| Another condition of `PromptRule` is false | "Claude is not ready for a prompt" |
| Claude's last message ends with "?" (D1) | "Claude asked you something" |
| You press Pause | "Paused by you" |

**These do not pause it:**
- Claude waits for a permission or an answer. The queue simply keeps waiting; Claude has not finished.
- Claude stops but still has background work. Step 2 already keeps the status on Working.
- You send a prompt of your own. The queue goes on after that task.

**Not confirmed after 5 seconds:** the prompt stays first in the list with the mark "maybe sent". It has two buttons, "Send again" and "Remove". Resume is off until you choose one. If the confirmation comes late, remove the prompt and go on.

### 3.4 Alerts

- Done and the next prompt will be sent: no Done alert.
- Done and the queue is empty: the normal Done alert.
- The queue pauses while the pane is not on screen: one alert, "Queue paused", with the reason. After an error or a question there is already an alert, so do not send a second one.
- Permission and question alerts stay as they are.

The alert decision needs the queue's decision first. So the order for each event is: status, queue, alert. The 1 second in 3.2 also delays the Done alert of a pane with a queue: if the prompt cannot be sent, "Queue paused" comes instead.

## 4. What you see

### 4.1 The queue bar

A slim bar below the terminal, inside the same card. It is there only when the queue has prompts, so nothing changes for a tab without a queue.

```text
+--------------------------------------------------------------+
|  (terminal)                                                  |
|--------------------------------------------------------------|
|  2 next   Add tests for the login page          Pause    ⌃   |
+--------------------------------------------------------------+
```

Paused: the bar has a soft amber tint, the reason, and "Resume".

A click on the bar opens the list above it:

```text
|  ⠿ 1  Add tests for the login page                 Edit  x   |
|  ⠿ 2  Update the README                            Edit  x   |
|  + Add prompt                                    ⌘⇧Return    |
```

### 4.2 Adding and changing

- **Cmd+Shift+Return** opens a text field at the bottom of the pane that has focus. The same shortcut adds the text. Plain Return makes a new line. Esc closes the field and keeps your text until you add it or close the tab.
- If Claude is not running in the pane: "Start Claude in this tab first."
- An empty prompt cannot be added. Limits: 20,000 characters for a prompt, 50 prompts in a queue.
- Drag to reorder. For the keyboard: Option+Up and Option+Down.
- The prompt that is being sent cannot be edited, moved or removed.

### 4.3 The tab

A small number on the tab shows how many prompts wait, in the muted text colour. Paused: the number is amber. VoiceOver reads "2 prompts queued" or "queue paused".

### 4.4 Closing

- Close a tab with a queue: the question says "2 queued prompts will be lost."
- Quit: one question for everything, for example "5 queued prompts in 2 tabs will be lost." Never two questions in a row.

## 5. What the docs say, and what must be checked

| Fact | Source |
|---|---|
| Text that you send while Claude works can reach it in the same turn | Interactive mode, "Queue messages while Claude works" |
| Pasted text that starts with `!` becomes a shell command | Interactive mode, "Shell mode" |
| After Esc, Claude still sends the messages in its own queue | Interactive mode, "Take back what you queued" |
| `UserPromptSubmit` also runs for scheduled tasks, helpers that report back, and messages from other sessions | Hooks, "UserPromptSubmit" |

**Checked on 2026-12-30 with Claude Code in `~/Desktop/agent-test`:**
- `prompt` is the full text for one line, five lines, 200 lines and emoji. Multi-line pastes may wrap it in `<pasted_content id="…">`. Matching ignores those tags and whitespace.
- `UserPromptSubmit` arrived about 0.22–0.35 seconds after send. The 5 second limit stays.
- Stop versus Claude's own queue was not seen: the isolated session was not logged in (`StopFailure` / `authentication_failed`). The 1 second wait after `Stop` stays.

## 6. Sub-steps

### 5.1 Check with real Claude

**Goal:** answer the three questions in section 5. The app does not change.

**How:** a small script outside the repo starts Claude, sends prompts with bracketed paste, and writes down the hook events with their times. It prints lengths and "same / different", never your settings.

- [x] One line, five lines, 200 lines and an emoji arrive as one prompt each
- [x] The `prompt` field is compared with the sent text in each case
- [x] The three answers are written into section 5, and the times in section 3 are corrected
- [x] **If the text cannot be matched:** stop and choose another way to confirm before 5.2

### 5.2 The rules, without UI

| File | Its one job |
|---|---|
| `Sources/AgentCore/Queue/PromptQueue.swift` | The list and the states of one pane. Gets events and the time; returns what to do: send, remove, pause, nothing. |
| `Sources/AgentCore/Queue/QueueText.swift` | Checks a new prompt (empty, too long, `!`, `/`), compares a sent prompt with the event, and finds a question at the end |

`HookEvent` must pass the prompt text on for the comparison. Like `alertText`, it is used once, never kept in the store and never logged.

**Tests, written first:** `sendsInOrder`; `sendsOnlyAfterARealStop`; `everyPauseReason`; `neverSendsTwice`; `noConfirmationPausesAfterFiveSeconds` and `lateConfirmationRemovesThePrompt`, both with a fake clock; `anotherPromptDoesNotConfirm`; `ownPromptDoesNotPause`; `permissionDoesNotPause`; `theSentPromptCannotBeChanged`; `shellAndSlashPromptsAreRefused`; `questionAtTheEndPauses`.

- [x] Every row of 3.3 has a test
- [x] No timers, no AppKit and no logs with content in `AgentCore`

### 5.3 Sending

Add `Sources/AgentTerminal/Queue/QueueController.swift`. It owns the queues and the two timers, and it is the only caller of `sendPrompt` besides the notification reply.

`WorkspaceController.swift` has 353 lines and the limit is 300. **First** move its delegate extensions into their own file, without changing behaviour.

- [x] Three prompts run in order with test events
- [x] Closing the pane stops its timers and drops its queue
- [x] Nothing is sent to a pane where Claude is not running

### 5.4 The bar, the list and the tab number

Files: `Queue/QueueBarView.swift`, `Queue/QueueListView.swift`, changes in `PaneChromeView`, `TabButton` and `AppMenu`. Section 4 is the design. **Show a picture of it before building it.**

- [ ] Everything works with the keyboard only
- [ ] The terminal keeps its text when the bar appears or goes away
- [ ] In a small split pane the bar is still readable
- [ ] Reduce Motion is respected

### 5.5 Alerts, closing and the check with real Claude

Section 3.4 and section 4.4. Then the list below in `~/Desktop/agent-test`, never in a real project.

| Do this | You should see |
|---|---|
| Queue three small tasks that create files, go to the browser | They run one by one; one alert at the end |
| Press Esc during the second | "You stopped Claude"; the third is not sent |
| Type half a message while Claude works | The queue pauses; your text is untouched |
| Queue a prompt with several lines and an emoji | It arrives as one message |
| Let a queued task ask for permission | The queue waits; it goes on after your answer |
| Ask Claude for a task that ends with a question to you | "Claude asked you something" |
| `/exit` Claude with two prompts in the queue | "Claude was closed"; nothing appears in the shell |
| Close the tab, and quit the app, with prompts in the queue | One warning each time |
| Two tabs with a queue at the same time | Each tab gets only its own prompts |

**Finish:** tick step 5 in `PLAN.md`, and search the log for a prompt text: no hits.

## 7. Open risks

1. **The queue works without you.** In auto mode Claude may do a lot before you look. The queue adds no permissions, but it does start the next task.
2. **A bad result feeds the next task.** Claude can say "done" although the tests fail. The queue cannot judge that. Put a check into the prompt itself.
3. **The question rule is a guess.** "Shall I go on? Let me know." does not end with "?", so the next prompt would be sent.
4. **A new Claude version can change the events.** Then no confirmation comes, and the queue pauses after the first prompt.
5. **A crash loses the queue,** because prompts are not saved to disk.
