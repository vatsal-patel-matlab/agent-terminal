# Git development plan: worktrees, diff, review and merge

The next feature after step 5. It is built before steps 6 and 7 and needs nothing from them. `AGENTS.md` still applies in full.
Build one sub-step (G1 to G7) at a time and do its test before the next one.

## Decisions (agreed on 2026-12-31)

| # | Question | Decision |
|---|---|---|
| D1 | Where does a new task start from? Claude Code's default is the newest `main` **on the remote**, so work that you merged but did not push is missing. | **Your current commit.** The sheet can switch to "Latest from remote" for one task. |
| D2 | Where does the diff appear? | **A panel on the right, inside the main window.** Claude stays visible next to it. One shortcut makes it full width. |
| D3 | Who commits Claude's work? | **Claude does.** A button sends "Commit your work". The app never writes commits of its own, except the merge commit. |
| D4 | Where does a merge go? | **Through a pull request, when the project has a remote.** main, develop, staging and other shared branches are never merged into on this Mac. The app itself never pushes: a button asks Claude to push and open the pull request, after a sheet that names both branches. Without a remote, work is merged into the branch that is open in your main folder. |
| D7 | May the app commit and push itself? | **Yes, on a click or key of the user. This changes D3 and D4.** The Changes page stages, commits, undoes the last commit that is not pushed, discards to the Trash, fetches, pulls (fast-forward only) and pushes. It never forces a push, and a push to a shared branch asks first. Buttons that ask Claude to commit stay. |
| D5 | Must tests pass before a merge? | **No, but it is said clearly.** The button reads "Merge without tests". Conflicts and uncommitted work do block. |
| D6 | Is a Git bar under every pane that is in a Git folder fine? It costs one text line. | **Yes,** with "Show Git Bar" in the View menu to turn it off. |

## 1. Goal

Three agents work on one project at the same time without touching each other's files. You read each result, comment on it, and merge it, all in this app.

**Before:** two agents in one folder overwrite each other. You look at changes in another program and type feedback by hand.

**After:** Cmd+Shift+N, type a task, Return. A new tab opens with Claude at work in the project folder. With "Work in a separate copy" ticked, it gets its own branch and folder. When it is done: review, comment, test, merge, clean up.

| Your feature | Where in this plan |
|---|---|
| Git status per pane | 4.1, G2 |
| Worktree manager | 4.3, G3 |
| One-click branch setup | 4.2, G3 |
| Conflict detection | 4.6, G4 |
| Diff viewer | 4.4, G5 |
| Inline code review | 4.5, G6 |
| Safe merge workflow | 4.7, G7 |

**Not in this plan:** editing files, side-by-side diff, syntax colours in the diff, staging single lines (blocks can be staged), stash, amending, solving conflicts in the app, Git graphs, version control other than Git.

## 2. Safety rules

1. **Nothing is merged, removed or committed without your click on that exact item.**
2. **No force, ever.** Never `--force`, `branch -D`, `reset --hard`, `clean`, `stash` or `checkout`. A plain `push` runs only from the push button (D7).
3. **What you saw is what is merged.** The merge uses the commit id on screen, not the branch name. If the branch moved, you look again.
4. **Any doubt blocks the button,** and the reason is shown. A Git error is never read as "no changes".
5. **Looking never disturbs an agent.** Reading status takes no Git lock.
6. **No text from a repository reaches a shell.** Git is started directly with a list of arguments. Only a checked name (4.2) is typed into a shell.
7. **The test command comes from you,** never from a file in the repository.
8. Branch names, paths, code and comments are never logged. Log pane ids, counts, durations and exit codes.

## 3. How it works

### 3.1 Claude Code makes the worktrees

The app types `claude --worktree <name>` into a new tab. Claude Code then:

- creates the folder `.claude/worktrees/<name>/` and the branch `worktree-<name>`
- copies ignored files such as `.env`, if the project has a `.worktreeinclude`
- blocks Claude's file edits in your main folder
- asks on `/exit` whether to keep or remove a worktree that has work in it

**Do not use the hooks `WorktreeCreate` and `WorktreeRemove`.** They sound right, but `WorktreeCreate` *replaces* Claude's own Git logic. Our hook answers with nothing, so every new worktree would fail, also in your other terminals.

### 3.2 Which folder belongs to a pane

With `--worktree`, only Claude moves into the new folder. **The shell stays in the main folder,** so `currentWorkingDirectory()` would show the wrong branch.

| Pane | Folder used |
|---|---|
| Claude is running | `cwd` of the last hook event. Events with an `agent_id` (subagents) do not count. |
| No agent | The shell's folder, as today |

`cwd` is already in every hook event, so **the hook entries do not change and nobody must reconnect.** `HookEvent` only has to read it. Then `git rev-parse` gives two paths:

- `--show-toplevel`: the worktree. Two panes with the same one share files.
- `--git-common-dir`: the repository. All its worktrees have the same one.

### 3.3 Running Git

One type, `GitRunner`, starts every Git command. Off the main thread, with a time limit of 10 seconds.

| Rule | Why |
|---|---|
| Use the first Git found in `/opt/homebrew/bin`, `/usr/local/bin`, `/usr/bin`; put these folders in its `PATH` | An app started from the Dock does not have your shell's `PATH`. You have 2.52 (Homebrew) and 2.39 (Apple). |
| At least Git 2.38 | `merge-tree --write-tree` is needed. If older: say so and hide merge. |
| `GIT_OPTIONAL_LOCKS=0` for reading | Otherwise `git status` can take the lock just when Claude commits |
| `GIT_TERMINAL_PROMPT=0`, no input | It must never wait for a password |
| `-c core.fsmonitor=false`, and for diffs `--no-ext-diff --no-textconv` | Opening a folder must not start programs that its Git settings name |
| `-z` output wherever it exists | File names can contain spaces, quotes and line breaks |
| At most 10 MB of output is read | A giant diff must not fill the memory |

**When it refreshes:** after a hook event of that pane (at most once a second), when you focus the pane, and every 5 seconds for visible panes while the window is visible. One command per worktree at a time. Hidden tabs only refresh after events.

### 3.4 What a worktree is compared with

- **Target:** the branch open in the main folder (the first entry of `git worktree list`). No branch open there: diff works, merge is off.
- **Base:** the common commit of the worktree and the target (`git merge-base`). Try the target and its remote version, and take the one closer to the worktree. Otherwise other people's commits would look like Claude's if your local `main` is behind.
- **All changes** is base to files on disk, so committed and uncommitted work together.

## 4. What you see

Look: the same dark cards, thin lines and small type as today. Only `Theme` colours. One accent colour for the main button; amber and red only for real problems. Every state has an icon **and** a word.

### 4.1 The Git bar

One slim line below the terminal, inside the same card, above the queue bar. Only in a Git folder.

```text
+----------------------------------------------------------------+
|  (terminal)                                                    |
|----------------------------------------------------------------|
|  ⎇ login-page    ● 3 changed   + 1 new   ↑ 2 commits   Review  |
+----------------------------------------------------------------+
```

- `worktree-login-page` is shown as `login-page`, with a small "worktree" mark. The full name is in the tooltip.
- Zero counts are left out. Nothing at all: "No changes".
- A click on the bar or on **Review** opens the diff of this pane.
- Narrow pane: the words go first, then the commits. Branch and Review stay.
- Other states: "No branch (abc1234)", "Merge in progress", "No commits yet", "Git did not answer".
- VoiceOver: "Branch login-page, 3 changed, 1 new, 2 commits".

### 4.2 New agent task (Cmd+Shift+N)

```text
+-----------------------------------------------------------+
|  New agent task                            agent-terminal |
|                                                           |
|  What should Claude do?                                   |
|  +-----------------------------------------------------+  |
|  | Add a login page with email and password            |  |
|  +-----------------------------------------------------+  |
|                                                           |
|  Name    [ add-a-login-page      ]                        |
|  Start   [ Current commit (main) v ]                      |
|                                                           |
|  Creates branch worktree-add-a-login-page in its own      |
|  folder. 2 uncommitted files on main are not included.    |
|                                                           |
|                             Cancel     Start  ⌘Return     |
+-----------------------------------------------------------+
```

- The name comes from the task and can be changed. Only `a-z`, `0-9` and `-`, starting with a letter, at most 40 characters. So it needs no quoting in a shell.
- **A name is refused if its folder or its branch exists.** Claude Code would overwrite an old branch `worktree-<name>` without checking for unmerged commits.
- The task may be empty: then Claude just starts.
- "Current commit" adds `--settings '{"worktree":{"baseRef":"head"}}'`. "Latest from remote" adds `"fresh"`. This is for that session only; no settings file changes.
- Not possible, with the reason in the sheet: not a Git folder, no commit yet, Claude Code not connected (without hooks the app cannot see when Claude is ready).

**What happens on Start:**

1. A new tab opens in the **main folder** of the repository, never inside another worktree. Its title is the name.
2. When the shell is ready, the command is typed once.
3. When Claude reports `SessionStart`, the task is sent through `trySendPrompt`, once.
4. No `SessionStart` after 60 seconds: "Claude did not start. Look at the tab." The task is offered for copying and not sent.

The first time in a folder, Claude Code wants you to run `claude` once and accept its trust question. Its message appears in the tab, and step 4 catches it.

**Waiting for the shell** follows `STEP-7-PLAN.md`, 6.5: bracketed paste is on, nothing typed by you, limit 30 seconds (your login shell needs about 6). Build it here as one type; step 7 reuses it.

**Once per repository**, if `.claude/worktrees/` is not ignored, the sheet has a ticked box: "Hide worktree folders from Git status". It adds one line to `.git/info/exclude`, which is only on this Mac and is not committed.

### 4.3 The Git panel: worktrees (Cmd+Shift+R)

The panel is on the right in the main window. It can be resized, and its width is kept. It has two pages: **Worktrees** and **Review**.

```text
+---------------------------+--------------------------------+
|  Tab 1 | login-page | api                                  |
+---------------------------+--------------------------------+
|                           |  Worktrees   Review        ⤢ × |
|                           |--------------------------------|
|                           |  main              main folder |
|   (Claude's terminal)     |  Tab 1             2 changed   |
|                           |--------------------------------|
|                           |  login-page       ✓ Ready      |
|                           |  login-page tab    2 commits   |
|                           |  Review   Merge…   Remove…     |
|                           |--------------------------------|
|                           |  api-cache        ⚠ Conflict   |
|                           |  No tab            Header.ts   |
|                           |  Open   Review   Remove…       |
|---------------------------|--------------------------------|
|  ⎇ login-page  ↑ 2 commits|  + New agent task         ⌘⇧N  |
+---------------------------+--------------------------------+
```

It lists every worktree of the focused pane's repository, also those made outside this app.

| State, first match wins | Meaning |
|---|---|
| Unknown | Git gave an error, or the folder is missing |
| Working / Needs you | From `AgentStore`, never a copy |
| Conflict | Would not merge cleanly into the target |
| Not committed | Has changed or new files |
| Ready | Has commits, everything is committed, no conflict |
| Nothing to merge | No commits that the target does not have: brand new, or already merged |

**Open:** focuses its tab. Without a tab: a new tab types `claude --worktree <name>`, which starts a new chat in the old worktree. A worktree outside `.claude/worktrees/` opens as a normal shell in its folder.

**Remove…** runs `git worktree remove`, then `git branch -d`. Both refuse to lose commits or changed files.

- Off while a tab or an agent uses it, while it has uncommitted work, or if it is locked. The reason is shown.
- **Git deletes ignored files such as `.env` without a word** (tested, section 5). So first list them: "These files are not in Git and will be deleted: `.env`, `node_modules/`".
- Commits that are not merged: the folder goes, the **branch stays**, and the text says so.

### 4.4 The Git panel: review

```text
+----------------------------------------------------------+
|  Worktrees   Review                                  ⤢ × |
|  login-page → main     All changes v     4 files +82 −13 |
|----------------------------------------------------------|
|  ▾ M  src/Login.tsx                             +40 −12  |
|       12  12    const form = useForm()                   |
|       13      − return null                              |
|           13  + return <Form form={form} />              |
|               +------------------------------------+     |
|               | Show an error if the email is empty|     |
|               |                    Cancel  Add ⌘⏎  |     |
|               +------------------------------------+     |
|  ▸ A  src/Form.tsx                              +38 −0   |
|  ▸ D  old/login.html                            +0 −1    |
|----------------------------------------------------------|
|  2 comments                    Clear    Send to Claude   |
+----------------------------------------------------------+
```

- **All changes** or **Not committed**. Added, removed and renamed lines and files have a sign and a letter, not only a colour.
- The list keeps its place and its open files while Claude goes on working. If the shown files changed: "Files changed. Reload", so lines never jump under your mouse.
- Keyboard: Up and Down move by line, Shift extends, `]` and `[` jump between files, Left and Right fold, Return comments, Esc goes back to the terminal.
- New files are shown as fully added. Pictures and binary files: name and size only.
- A file with more than 2,000 changed lines starts folded. More than 10 MB in total: only the file list, "Too large to show".
- All repository text goes through `VisibleText.show`, so hidden characters that disguise code are visible.
- ⤢ (Cmd+Option+Return) makes the panel fill the window and back. The terminal keeps running.

### 4.5 Comments for Claude

Select one or more lines, press Return, write. Comments collect until you press **Send to Claude**. One message goes out:

````text
Review comments on your changes. Please address each one.

1. src/Login.tsx, line 13 (new)
```
return <Form form={form} />
```
Show an error if the email is empty
````

- The code is included, so Claude finds the place even if the lines have moved. If the code itself is gone, the comment says "This code has changed" and is still sent.
- The code fence is made longer than any fence inside the code.
- It goes to the pane whose agent works in this worktree. Claude is Ready or Done: sent now. Claude is working: added to that pane's **prompt queue**, and the button says "Add to queue".
- No agent there: the button is off, with "Open Claude in this worktree first". Two agents there: you pick one.
- Comments are cleared only after the message was sent or queued.
- Over 20,000 characters (`QueueText.promptLimit`): refused, "Send fewer comments at once".
- Comments live in memory only. Closing the app with unsent comments is part of the one existing quit question.

### 4.6 Conflict warnings

| Level | When | Shown as |
|---|---|---|
| **Same folder** | Two panes with a running agent share a worktree | Amber text in both Git bars: "Shared with Tab 3" and a button "New task…" |
| **Same file** | Two worktrees of one repository changed the same file | A small note in the panel: "Also changed in api-cache", and next to the file in the diff |
| **Real conflict** | `git merge-tree` says that the *commits* do not merge | State "Conflict" with the file names |

- "Same file" is only a hint, because Git often merges it well. No sound and no notification for any level.
- `merge-tree` tests against the target only and changes neither files nor branches. It runs again only when one of the two commit ids changed.
- Uncommitted work is not part of the conflict test, and the panel says so.

### 4.7 Merge

**Merge…** opens one sheet. It never merges by itself when everything turns green.

```text
+-----------------------------------------------------------+
|  Merge login-page into main                               |
|                                                           |
|  ✓  Everything is committed        2 commits, 4 files     |
|  ✓  No conflicts with main                                |
|  ✓  Main folder is clean                                  |
|  –  Tests    [ swift test                 ]   Run         |
|                                                           |
|  Afterwards   [x] Remove worktree and branch              |
|                                                           |
|              Cancel     Review     Merge without tests    |
+-----------------------------------------------------------+
```

| Check | If not | Offered |
|---|---|---|
| No agent is working in the worktree or in the main folder | Blocks | Wait |
| Everything in the worktree is committed | Blocks | "Ask Claude to commit" |
| No conflict | Blocks, with the files | "Ask Claude to merge main in" |
| The main folder has a branch, no changed files and no merge in progress | Blocks | "Open main folder" |
| Tests passed for exactly this commit | Does not block (D5) | Run |
| `main` has newer commits than the worktree | Does not block. "Tests ran without 3 newer commits on main." | "Ask Claude to merge main in" |

**Tests:** you type the command once; it is kept per repository in `UserDefaults`. It runs in the worktree with your shell, as its own process group, with output, Stop and a limit of 15 minutes. The result belongs to one commit id. A new commit or a changed file clears it.

Use `Process` for this, **not** a SwiftTerm view: SwiftTerm 1.21.0 asks for the exit code without waiting, so it can report 0 for a program that failed.

**The merge itself:**

1. Do all blocking checks again.
2. In the main folder: `git merge --no-ff -m "Merge worktree-<name>" <commit id>`. Time limit 2 minutes, because your Git hooks may run.
3. **Worked:** check that the new commit has our commit as second parent. Show "Merged. main was at abc1234 before", so you can always find the way back.
4. **Failed:** if our merge is still open (`MERGE_HEAD` is our commit), run `git merge --abort`. Show Git's message. Check that the main folder is clean again; if not, say so and touch nothing else.
5. Only after 3: remove the worktree, with the rules of 4.3. If Claude still runs there, the worktree stays with "Close its tab to remove it".

## 5. What was checked, and what must still be checked

**Tested on 2026-12-31 in a throwaway repository, with Git 2.52 and partly Apple's Git 2.39:**

| Fact | Result |
|---|---|
| Status, counts, worktree list, and diff from base including uncommitted work | One command each |
| `merge-tree --write-tree` | Exit 0 is clean, 1 is a conflict, with file names. Also in Apple's 2.39. |
| `git diff` leaves out new files | `git diff --no-index -- /dev/null <file>` shows them. Its exit code 1 is normal. |
| `git worktree remove` with changed or new files | Refuses |
| `git worktree remove` with only ignored files, such as `.env` | **Deletes them without a warning** |
| `git branch -d` on a branch that a worktree uses | Refuses, so remove the worktree first |
| Repository without a commit | `HEAD` does not exist; every command needs this case |

**From the docs** ([worktrees](https://code.claude.com/docs/en/worktrees.md), [hooks](https://code.claude.com/docs/en/hooks.md)): folder and branch names, `baseRef`, the trust rule, name reuse, `cwd` in hook events, and what `WorktreeCreate` replaces.

**Not checked yet, so it is G1:** everything that needs a real Claude session.

## 6. Sub-steps

### G1 Check with real Claude

**Goal:** no surprises later. The app does not change. A small script outside the repo, in `~/Desktop/agent-test` with at least one commit.

- [ ] `claude --worktree a1 --settings '{"worktree":{"baseRef":"head"}}'` starts from the local commit
- [ ] `cwd` in `SessionStart` is already the worktree, and what it is after Claude runs `cd`
- [x] A task sent right after `SessionStart` arrives as a prompt
- [ ] What `/exit` does with a clean and with a changed worktree
- [ ] A second start with the same name opens the same worktree
- [ ] In a folder that is not trusted: which message appears, and that no `SessionStart` comes
- [ ] Your test tools are found by `$SHELL -l -c`. If not, use `-l -i -c`.
- [ ] Section 5 is corrected. **If `cwd` is not the worktree: stop and tell the user.**

### G2 Git status per pane

| File | Its one job |
|---|---|
| `Sources/AgentCore/Git/GitStatus.swift` | Reads `status --porcelain=v2 --branch -z` |
| `Sources/AgentCore/Git/GitBarText.swift` | Status to words, for the bar and VoiceOver |
| `Sources/AgentTerminal/Git/GitRunner.swift` | Starts Git (3.3) |
| `Sources/AgentTerminal/Git/RepositoryMonitor.swift` | Which pane is in which worktree, and when to refresh. The only place that keeps Git state. |
| `Sources/AgentTerminal/Git/GitBarView.swift` | The bar |

`HookEvent` gets `workingDirectory`.

**First, without changing behaviour:** `WorkspaceController.swift` has 302 lines and `PaneChromeView.swift` 244, with one delegate function per queue button. Move the shell part to `WorkspaceController+Shells.swift` (step 6 plans the same), and the bars below the terminal into one `PaneFooterView`.

**Tests:** `readsChangedNewAndRenamed`; `readsNamesWithSpacesAndLineBreaks`; `noBranch`; `noCommitYet`; `conflictedFiles`; `brokenOutputIsUnknownNotClean`; `subagentFolderIsIgnored`; `missingFolderIsFine`. `GitRunner` with a real repository in a temporary folder: `timeLimitStopsGit`; `readingTakesNoLock`; `largeOutputIsCut`.

- [ ] Show a picture of the bar before building it
- [ ] The bar follows Claude into a worktree and back
- [ ] The terminal keeps its text when the bar appears
- [ ] Typing stays smooth in a large repository

### G3 New task and worktree list

| File | Its one job |
|---|---|
| `Sources/AgentCore/Git/Worktree.swift` | Reads `worktree list --porcelain -z`; the state table of 4.3 |
| `Sources/AgentCore/Git/WorktreeName.swift` | Task to name; allowed or refused |
| `Sources/AgentCore/Git/RemovalRule.swift` | May it be removed, and what would be lost |
| `Sources/AgentTerminal/Terminal/StartCommand.swift` | Waits for the shell, then types once. Step 7 reuses it. |
| `Sources/AgentTerminal/Git/NewTaskSheet.swift`, `GitPanelView.swift`, `WorktreeListView.swift` | The screens |
| `Sources/AgentTerminal/Workspace/WorkspaceController+Git.swift` | Connects them to tabs |

**Tests:** `nameFromTask` (accents, emoji, only signs, very long); `nameNeverNeedsQuoting`; `existingBranchIsRefused`; `everyWorktreeState`; `lockedAndMissingWorktrees`; `removalListsIgnoredFiles`; `removalIsBlockedWhileInUse`; `unmergedBranchStays`; `commandIsTypedOnce`; `typingCancelsTheCommand`.

- [ ] Show a picture of the sheet and the panel first
- [x] One action creates branch, folder and tab, and Claude starts the task
- [ ] Everything works with the keyboard only

### G4 Conflict warnings

`Sources/AgentCore/Git/OverlapRule.swift`: panes, worktrees and changed files in; warnings out. `RepositoryMonitor` runs `merge-tree`.

**Tests:** `twoAgentsInOneFolder`; `twoShellsAreFine`; `sameFileInTwoWorktrees`; `otherRepositoryIsIgnored`; `renamedFileCounts`; `warningGoesAwayWhenAnAgentEnds`; `gitErrorIsNotNoConflict`.

- [ ] Both panes show the warning, and it goes away by itself

### G5 Diff

| File | Its one job |
|---|---|
| `Sources/AgentCore/Git/DiffParser.swift` | Git's text to files, blocks and lines with numbers |
| `Sources/AgentTerminal/Git/DiffLoader.swift` | Base, diff, new files, limits |
| `Sources/AgentTerminal/Git/DiffTableView.swift` | An `NSTableView`, because it stays fast with 50,000 lines |

**Tests:** `lineNumbers`; `newDeletedRenamedAndEmptyFiles`; `noLineBreakAtTheEnd`; `binaryFile`; `linesThatLookLikeHeaders`; `quotedFileNames`; `cutOffDiff`; `hiddenCharactersAreShown`; `closestBaseWins`.

- [ ] Show a picture first
- [ ] 50,000 lines scroll smoothly
- [ ] The place is kept while Claude changes files

### G6 Review comments

`Sources/AgentCore/Git/ReviewComments.swift`: the list, the "code has changed" check and the message. `Sources/AgentTerminal/Git/CommentEditor.swift`.

**Tests:** `messageForOneAndManyLines`; `codeWithFencesStaysInside`; `deletedLinesSayOld`; `changedCodeIsMarked`; `tooLongIsRefused`; `workingAgentGetsItInTheQueue`; `notSentKeepsTheComments`.

- [ ] Comments reach the right pane, once
- [ ] The log has no comment text and no code

### G7 Merge

| File | Its one job |
|---|---|
| `Sources/AgentCore/Git/MergeRule.swift` | The check table of 4.7: blocked, warned or free |
| `Sources/AgentTerminal/Git/TestRunner.swift` | Runs the test command |
| `Sources/AgentTerminal/Git/MergeController.swift` | The five steps |
| `Sources/AgentTerminal/Git/MergeSheet.swift` | The sheet |

**Tests:** every row of the check table; `unknownBlocks`; `testResultBelongsToOneCommit`. With real repositories in temporary folders: `mergesTheShownCommit`; `movedBranchIsRefused`; `conflictIsAbortedAndMainIsClean`; `failingGitHookLeavesMainClean`; `someoneElsesMergeIsNotAborted`; `worktreeStaysAfterAFailedMerge`; `noForbiddenArguments` (rule 2).

- [ ] Show a picture first
- [ ] After every failure the main folder is as before

**Finish:** search the log for a branch name, a file name and a comment: no hits.

### G8 Changes page as source control

- [x] Staged, changed and conflicted files, with stage, unstage, stage block and discard
- [x] Commit, undo the last local commit, push, pull, fetch, switch and create a branch
- [x] Rules in `AgentCore/Git`, tests with real temporary repositories
- [x] Commit, stage and push tried in the real app on a practice repository
- [ ] Discard, pull, branch switch and stage block tried in the real app

## 7. Test by hand

Only in the practice folder. It needs a commit:

```bash
cd ~/Desktop/agent-test && git add -A && git commit --allow-empty -m "Start"
```

| Step | Do this | You should see |
|---|---|---|
| G2 | Change a file, add a file, commit | The bar follows within 5 seconds |
| G2 | Start the app from the Dock | Git is found |
| G3 | Cmd+Shift+N, tick "Work in a separate copy", "Create hello.txt with a poem" | New tab, own branch, Claude starts; the main folder has no `hello.txt` |
| G3 | Use the same name again | Refused with the reason |
| G3 | Put an `.env` into a finished worktree and press Remove | `.env` is named before anything is deleted |
| G4 | Start Claude in two tabs in one folder | Both bars say "Shared with" |
| G4 | Let two tasks change the same line and commit; merge one | The other shows "Conflict" with the file |
| G5 | Open Review while Claude works | Your place stays; "Reload" appears |
| G5 | Use only the keyboard, then VoiceOver | Everything can be reached and is read out |
| G6 | Comment on two places, send | One message; Claude handles both |
| G6 | Send while Claude is busy | It lands in the queue and is sent later |
| G7 | Merge with changed files in the main folder | Blocked with the reason |
| G7 | Use `false` as the test command | "Failed"; the button says "Merge without tests" |
| G7 | Merge a clean task and remove it | The commit is on main; folder and branch are gone |

**Done when:** three agents finish three tasks in one project at the same time, and you review and merge all three without leaving the app.

## 8. Open risks

1. **A clean merge can still be broken code.** Two changes can fit as text and not work together. Test again on `main` after the merge.
2. **A fresh worktree has no installed packages.** `node_modules` or `.build` are missing, so the first test can be slow or fail. `.worktreeinclude` and Claude's setting `worktree.symlinkDirectories` help. The app does not set them.
3. **"Same folder" sees only agents in this app,** not Claude in another terminal.
4. **A Git filter in a repository's own settings can still run** during `git status`. That is also true for Git in your shell.
5. **Claude Code can change its worktree behaviour.** Then "New task" may break. Status, diff and merge use only Git and go on working.

## 9. Changes to the other plans

- **Step 6, 4.4:** a worktree would count as its own project there. When step 6 is built, a project must be the *repository* (`--git-common-dir`), so all worktrees of a project share one colour. Its `ProjectTracker` should read from `RepositoryMonitor` and not add a second timer.
- **Step 6:** the new screens use `Theme` only, so themes reach them without extra work.
- **Step 7:** `StartCommand` already exists then. New Agent Task (Cmd+Shift+N), Git Panel (Cmd+Shift+R), Fill Window (Cmd+Option+Return) and Show Git Bar go into the action list.

## 10. Time

Claude's working time, rough. Your testing comes on top.

| G1 | G2 | G3 | G4 | G5 | G6 | G7 | Total |
|---|---|---|---|---|---|---|---|
| 5 min | 10-20 | 15-25 | 5-10 | 10-20 | 5-10 | 15-25 | **about 1 to 2 hours** |

## 11. Prompt for each sub-step

Use a new chat for each one, and commit when its hand tests pass.

```text
Read AGENTS.md, PLAN.md and GIT-DEVELOPMENT-PLAN.md fully. Build only G1.
Follow every detail of that sub-step and all rules in AGENTS.md.
Write its automatic tests first, then build and run them.
Tick the finished boxes, tell me how to run the app, give me its rows
of the hand-test table with anything you could not check, and stop.
```
