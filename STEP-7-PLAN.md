# Step 7: Layouts, palette and shortcuts (detailed plan)

This file replaces the short "Step 7" text in `PLAN.md` while step 7 is built. `AGENTS.md` still applies in full.
Build one sub-step at a time and do its test before the next one.

**Finish step 6 first.** Step 7 needs its settings file, store and window. They do not exist yet (section 9).

## Decisions needed from you

| # | Question | Recommendation |
|---|---|---|
| D1 | Must every shortcut contain Cmd? | **Yes.** Programs in the terminal use Ctrl and Option keys. This one rule keeps all of them safe. |
| D2 | A layout's folder is missing. Still run its start command, in the home folder? | **No.** Open the pane in the home folder, say so, and do not run the command. `npm run clean` in the wrong folder can do damage. |
| D3 | Does an import replace your layouts or add to them? | **Add.** A layout with the same id is replaced, the others stay. Looks and shortcuts are replaced. Each part has its own tick box. |
| D4 | May Copy, Paste, Select All, Find, Settings and Quit get other shortcuts? | **Not in version 1.** They are on the list, so a clash with them is noticed, but they cannot be changed. |

## 1. Goal

One shortcut opens Claude on the left, with the server and logs on the right.

**Not in step 7:** saving terminal text or Claude chats, opening a layout when the app starts, several windows, shortcuts with two key presses in a row, sharing online.

## 2. Safety rules

1. **A command runs only if you typed it in this app, or saw it in full and pressed Run.** Everything else asks first: an import, a hand edit, a file synced from another Mac.
2. **The approval is never in the settings file.** A file cannot say about itself that it is safe.
3. **Importing never runs and never approves anything.**
4. **What you saw is what runs.** The app runs the copy that it showed. It does not read the file again after your click.
5. **Any doubt means the command does not run.** The pane still opens, with a normal shell.
6. **A broken settings file is never overwritten,** except when you press the button for it. A backup is made first.
7. Commands, folders and layout names are never logged. Log the layout's short id and the number of panes.

## 3. The action list

Today `AppMenu` writes each title and shortcut by hand, and `AppMenuTarget` has one function per item. Both are replaced by one list.

- `ActionID` in `AgentCore`: an enum with every action. Each has a title, a default shortcut, a menu, and "can be changed: yes or no".
- `ActionRunner` in `AgentTerminal`: one `switch` that runs an `ActionID`. The compiler reports a forgotten action.
- Menu, palette and shortcuts read `ActionID` and call `ActionRunner`. A new action is one entry and one line.

| Menu | Actions |
|---|---|
| App | Settings (Cmd+,, from step 6), Connect, Disconnect, Notifications, Quit |
| Shell | New Tab, Close Tab, Split Right, Split Down, Focus Pane Left, Right, Up and Down, **Save Layout…**, **Open Layout** (submenu) |
| Edit | Copy, Paste, Select All, Find, Find Next, Find Previous |
| View | **Command Palette** (Cmd+Shift+P), Next Waiting Agent, Inbox, Add to Prompt Queue, Move Tab Left and Right, Tab 1 to 9 |
| Window | Minimize, Zoom |

Bold is new. Edit actions keep going to the focused view (`NSApp.sendAction` with no target), so Copy still works in text fields.

Keep the Cmd+W fix from step 6 (6.4): if another window of the app has focus, Close Tab closes that window.

## 4. Command palette

A small floating window over the main window. SwiftUI in an `NSPanel`, like `InboxPanel`.

```text
+--------------------------------------------------+
|  spl r                                           |
|--------------------------------------------------|
|  Split Right                Action          ⌘D   |
|  Spring theme               Theme                |
+--------------------------------------------------+
```

- It lists actions, open tabs, layouts and themes. Each row names its kind in words. Copy, Paste, Select All, Tab 1 to 9 and the palette itself are left out.
- Up and Down move, Return runs, Esc or a click outside closes. Return while an accent or Japanese text is being composed must not run anything.
- The palette closes first, then the action runs. So the action reaches the terminal that had focus.
- **Search:** the typed letters must appear in this order; capitals and accents do not matter. Best first: start of the title, start of a word, letters next to each other, the rest. Equal: recent first, then list order.
- **Empty search:** recent ones first, then everything in list order. Remember the last 20, but not tabs. They are kept in `UserDefaults`, not in the settings file.
- A tab that closed in the meantime does nothing (`openPane` already checks this).
- No hit: "Nothing found". VoiceOver reads the title, kind and shortcut.

## 5. Shortcuts

### 5.1 In the file

Only changes are saved. A missing action has its default.

```json
"shortcuts": {
  "newTab": "cmd+shift+n",
  "splitDown": null,
  "layout:6F1C2A34-0B7D-4A52-9C1E-3D5B8E7F0A11": "cmd+shift+1"
}
```

- `null` means no shortcut.
- A shortcut is `cmd`, optional `shift`, `option`, `ctrl`, and one key, joined with `+`. Reading ignores capitals and order; writing always uses this order.
- Keys: one letter, digit or sign, or `return`, `tab`, `space`, `delete`, `up`, `down`, `left`, `right`, `f1` to `f12`. The `+` key is written `plus`.
- Letters are saved without Shift: `cmd+shift+n`, not `cmd+N`.

### 5.2 What is refused

| Keys | Message |
|---|---|
| Without Cmd, so also plain letters and Ctrl+C | "A shortcut needs the Cmd key" |
| Fixed: Cmd+C, V, A, F, G, Shift+G, comma, Q | "Used by Copy" (the action's name) |
| Used by the inbox: Cmd+Return, Cmd+Delete, Cmd+O | "Used in the inbox" |
| Used by macOS: Cmd+Tab, Space, H, backtick; Cmd+Option+H, D, Esc; Cmd+Shift+3, 4, 5, Q; Cmd+Ctrl+Q; each also with Shift where macOS uses it | "Used by macOS" |

Fixed actions reach the list as actions. The inbox and macOS keys are one list of constants in `ShortcutRule`.
The app cannot see which shortcuts you changed in macOS itself. Then the key simply never reaches the app.

### 5.3 Changing one

A "Shortcuts" page in the settings window from step 6:

1. Click a shortcut. The field says "Press keys…". Esc cancels, Delete alone removes the shortcut.
2. Pressed keys go only to the field: a key monitor swallows them, as in `InboxPanel`.
3. Free: saved, and the menu changes at once.
4. Clash: "Cmd+D is used by Split Right. Use it here instead?" with **Replace** and **Cancel**. Replace gives the other action no shortcut (`null`).
5. "Reset" for one row, "Reset all" with one question. A reset that clashes asks the same way.

Menu items stay the only place that reacts to shortcuts. A held key must not open a layout ten times: ignore repeats for layouts.

### 5.4 Broken or clashing values in the file

| Problem | Result |
|---|---|
| Unreadable or refused shortcut | The default is used; one warning |
| Unknown action, or a layout that does not exist | Ignored and kept in the file |
| Two changed actions with the same shortcut | The first in list order keeps it, the other has none; one warning |
| A changed shortcut equals another action's default | The changed one wins; one warning |

## 6. Layouts

### 6.1 In the file

```json
"layouts": {
  "6F1C2A34-0B7D-4A52-9C1E-3D5B8E7F0A11": {
    "name": "Web shop",
    "root": {
      "split": "right", "size": 0.6,
      "first": { "folder": "~/code/shop", "command": "claude" },
      "second": {
        "split": "down", "size": 0.5,
        "first": { "folder": "~/code/shop", "command": "npm run dev" },
        "second": { "folder": "~/code/shop/logs" }
      }
    }
  }
}
```

- The key is the layout's id. Menus and lists sort layouts by name, then id.
- `split` is `right` or `down`, as in the menu. In the code these are `SplitAxis.vertical` and `.horizontal`.
- `size` is the share of the first part.
- `command` is optional. An empty one counts as missing.
- A folder inside home is saved with `~`, so it can work on another Mac.

| Problem | Result |
|---|---|
| `size` missing or not a number | 0.5 |
| `size` out of range | Moved into 0.1 to 0.9, the limits `PaneTree.updateRatio` already has. Make them named constants. |
| `folder` missing, not text, or not starting with `~` or `/` | Treated as a missing folder (D2) |
| `command` is not text, has a line break or control character, or is over 1,000 characters | The **whole layout** is skipped with a warning |
| The id is not a UUID, no name, a broken `root`, or more than 16 panes | The whole layout is skipped with a warning |
| More than 100 layouts | The first 100 by id count, the rest are skipped with a warning |

A skipped layout stays in the file and is never run in part.

### 6.2 Saving

**Save Layout…** saves the panes that are side by side now (`model.selectedGroup`). Other tabs are not included.

The window asks for a name and shows one row per pane: the folder (`folder(of:)`) and an **empty** command field. It never suggests what is running. Below it: "Commands are saved as plain text. Do not type passwords or keys."

Saving approves the layout, because you typed the commands (6.4). A "Layouts" page in Settings lets you rename, edit, delete, open and give a shortcut. Editing there also approves, but only if the editor shows every command in full.

### 6.3 Opening

1. Take one copy of the layout. All next steps use this copy.
2. Check its folders, off the main thread. A network folder can be slow: after 2 seconds it counts as missing.
3. Decide whether to ask (6.4).
4. Add the panes as **one new group**. In this app every pane has its own tab, so three panes make three tabs side by side. The first pane gets focus.
5. Start each shell with the normal `startSession`, so agent status works as always.
6. Send each start command as in 6.5.
7. If folders are missing, one message lists them: "Not found, opened in your home folder. The start command was not run."

The folder check in 2 is needed: SwiftTerm ignores a failed folder change, and the shell would silently start somewhere else.

### 6.4 When it asks, and what you see

**Fingerprint:** SHA-256 over the JSON list of all `[folder, command]` pairs that have a command, in pane order. Approved fingerprints are kept in `UserDefaults`, never in the settings file.

| Layout | Asks? |
|---|---|
| No commands at all | No |
| Fingerprint is approved: saved here, or you pressed Run before | No |
| Anything else: imported, edited by hand, synced, a command or its folder changed | **Yes, every time until you press Run** |

A new name, size or shortcut does not ask again. The question is the same from the menu, the palette and a shortcut.

```text
  Run the commands in "Web shop"?
  This layout was not made in this app, or it was changed.

  +------------------------------------------------------+
  | Pane 1   /Users/you/code/shop                        |
  |          claude                                      |
  | Pane 2   /Users/you/code/shop                        |
  |          npm run dev                                 |
  | Pane 3   /Users/you/code/shop/logs                   |
  |          (no command)                                |
  +------------------------------------------------------+
     [Cancel]     [Open Without Commands]     [Run Commands]
```

- Every pane is listed, with the full folder path and the **full command**. Long text wraps and the list scrolls. Nothing is cut with "…".
- Name, folder and command go through `VisibleText.show`, so invisible characters show their code.
- A pane with a missing folder says "Folder not found. The command will not run."
- If the list scrolls, Run Commands is off until the end was visible.
- **Return and Esc both mean Cancel.** Run has no plain key.
- **Cancel:** nothing opens. **Open Without Commands:** panes and folders open, nothing is typed. Neither is remembered.
- **Run Commands:** saves the fingerprint and opens. A repeated key press is ignored.

### 6.5 Running a start command

The command is typed into the normal shell, so Ctrl+C returns to a prompt and it is in the shell's history. Reuse `PromptSender.send`, the one place that pastes and presses Return.

**When?** Not at once: a question in `.zshrc` could swallow it. zsh turns on bracketed paste when its prompt is ready, and `bracketedPasteMode` in `TerminalPaneSession` already reads that.

| Situation, checked every 0.1 seconds | Result |
|---|---|
| Bracketed paste is on | Send once |
| You typed or pasted in the pane | Never send |
| The pane closed | Stop checking |
| 30 seconds passed | Never send. Message: "The shell was not ready. The start command was not run." |

**Measured on this Mac on 2026-12-31:** a plain zsh was ready after 0.05 seconds, your real login shell after **6 seconds**. So a limit of 5 seconds would fail here. Apple's old bash never turns bracketed paste on: there, start commands do not run. Your shell is zsh.

## 7. Import, export and hand edits

### 7.1 Export

"Export Settings…" writes `AppSettings.json`, the settings in use, to a file you choose. First it says: "This file contains your folder names and start commands." So it also works while the file is broken. Unknown keys and skipped entries are not exported.

### 7.2 Import

1. Choose a file. Over 1 MB, not JSON, or from a newer `version`: refuse and say why. Nothing changes.
2. Show what will change, with a tick box for each part that the file has:
   - **Look and projects:** the names of the changed settings, old and new value.
   - **Shortcuts:** each changed action, old and new.
   - **Layouts:** new and replaced ones, with every folder and command, shown as in 6.4.
   - Skipped entries, with the reason.
3. "Import" is off if nothing changes. "Cancel" changes nothing.
4. Back up `settings.json` next to it as `settings.json.backup-<date-time>`. If the backup fails, stop.
5. Save and apply. Layouts still ask on first opening.

`ClaudeSettingsFile` already has backup, time stamp and "changed since I looked" logic. Move the shared part into one function. Do not copy it.

### 7.3 Reload after a hand edit

- Watch the folder with macOS file events (`FSEvents`), 0.3 seconds after the last change. This sees both ways editors save: in place, and by swapping the file.
- If `settings.json` is a link, for example into a dotfiles folder, watch the folder of the real file.
- First `SettingsStore.flush()`, so a change made in the app a moment ago is not lost. Then read the file.
- The result equals the settings in use, and there is no `problem`: do nothing. So the app never reacts to its own save.
- Good file: `replace(with:save: false)`. Everything applies at once. Running shells are not touched.
- File deleted: keep the working settings. The next change in the app writes a new file.

**Broken file:** keep the working settings and show a bar in the main window and in Settings:

```text
  settings.json has a mistake in line 12. Your last working settings are still used.
  [Open File]   [Use Working Settings]
```

- It never steals focus. It goes away by itself when the file is good again.
- "Use Working Settings" calls `SettingsStore.startNewFile()` from step 6: the broken file is renamed and kept, then the working settings are written.
- Changes in Settings work, but are not saved while the file is broken. The bar says so.
- Broken when the app starts: there are no working settings yet, so use the defaults and show the bar.
- The line number comes from `SettingsProblem.broken(line:)` in step 6. The text says "near line 12".
- The bar shows `SettingsStore.problem`. Only the store can set that today, so 7d.1 adds one function to it, `reload()`, which does all of the above.

**You edited the file and changed something in the app at the same time:** both are kept, because the app saves only the keys it changed (step 6, 3.2). If both changed the same key, the app's value is saved.

## 8. Sub-steps

Step 6 (6.3) already moves the shell part of `WorkspaceController.swift` to `WorkspaceController+Shells.swift`. Keep both files under 300 lines.

### 7a.1 One action list

| File | Its one job |
|---|---|
| `Sources/AgentCore/Actions/ActionID.swift` | All actions with title, menu and default shortcut |
| `Sources/AgentCore/Actions/Shortcut.swift` | Reads and writes `cmd+shift+n` |
| `Sources/AgentTerminal/Menus/ActionRunner.swift` | Runs an action; replaces the functions of `AppMenuTarget` |
| `Sources/AgentTerminal/Menus/AppMenu.swift` | Builds the menus from the list |

**Tests:** `defaultShortcutsAreUnique`; `everyDefaultIsAllowed`; `shortcutReadsAndWritesTheSame`; `brokenShortcutTextIsRefused`.

- [ ] Every menu item and shortcut works as before
- [ ] Close Tab with the inbox in front closes the inbox, not a tab

### 7a.2 The palette

`Sources/AgentCore/Palette/PaletteSearch.swift` (search, order, recent ones), `Sources/AgentTerminal/Palette/PalettePanel.swift`, `PaletteView.swift`.

**Tests:** `findsWithMissingLetters`; `ignoresCapitalsAndAccents`; `startOfTitleComesFirst`; `recentComesFirst`; `emptySearchShowsAll`; `noHitIsEmpty`; `recentListStaysAtTwenty`; `veryLongSearchIsFine`.

| Do this | You should see |
|---|---|
| Cmd+Shift+P, type part of a theme name, Return | The theme changes; the terminal has focus again |
| Choose "Find" from the palette | Find opens in the terminal that had focus |
| Type the name of another tab | That tab opens |
| Press Cmd+Shift+P twice | It opens and closes |

- [ ] Works with the keyboard only, and with VoiceOver
- [ ] No terminal gets a key that was typed in the palette

### 7b Custom shortcuts

`Sources/AgentCore/Actions/ShortcutRule.swift` (allowed, clash, reading the file part), `Sources/AgentTerminal/Settings/ShortcutsPage.swift`, `ShortcutRecorder.swift`.

**First fix an existing bug:** `handleQueueKey` reacts to every Up or Down with Option, so also to Cmd+Option+Up. With an open queue list, "Focus Pane Up" also moves a prompt. Require Option alone.

**Tests:** `keysWithoutCmdAreRefused`; `macOSAndInboxKeysAreRefused`; `clashNamesTheOtherAction`; `replaceRemovesTheOther`; `resetOneAndAll`; `everyRowOf5_4`; `unknownActionsStayInTheFile`.

| Do this | You should see |
|---|---|
| Give New Tab the keys Cmd+D | "Used by Split Right"; Cancel changes nothing, Replace moves it |
| Try Ctrl+C, a plain letter and Cmd+Return | Refused with the reason |
| Use Cmd+Shift+1, and a sign from your own keyboard layout | It works, and the menu shows it |
| Press Ctrl+C, Ctrl+R and Option+Left in the shell | They work as before |
| Press a changed shortcut while Claude has focus | The action runs; Claude gets no text |
| Reset all, quit, open again | The defaults are back |

- [ ] The menu shows the new shortcut without a restart
- [ ] Keys pressed while recording do nothing else

### 7c.1 Layout rules, without UI

| File | Its one job |
|---|---|
| `Sources/AgentCore/Layouts/SavedLayout.swift` | The data, and reading it from the file |
| `Sources/AgentCore/Layouts/LayoutApproval.swift` | Fingerprint, and "ask or not" |
| `Sources/AgentCore/Layouts/StartCommandRule.swift` | Wait, send, or never send (6.5); gets the time |

`PaneTree` can only be built one split at a time with ratio 0.5. Add an `init` from a finished root, and `WorkspaceModel.addGroup`.

**Tests, written first:** `savesAndLoads`; `everyRowOf6_1`; `unknownFingerprintAsks`; `changedCommandAsksAgain`; `changedFolderAsksAgain`; `newNameOrSizeDoesNotAsk`; `movedTextBetweenFolderAndCommandAsks`; `fileCannotApproveItself`; `noCommandsNeverAsks`; `missingFolderNeverRuns`; `sendsOnlyWhenTheShellIsReady`; `typingStopsTheCommand`; `givesUpAfterThirtySeconds`; `sendsOnce`; `groupKeepsSizesAndOrder`.

- [ ] Every row of 6.1, 6.4 and 6.5 has a test
- [ ] No UI, timers, or logs with content in `AgentCore`

### 7c.2 Saving and opening

`Sources/AgentTerminal/Layouts/LayoutController.swift` (save, open, check folders), `StartCommandSender.swift` (the 0.1 second check), `RunCommandsPanel.swift` (the question), `SaveLayoutView.swift`, `Sources/AgentTerminal/Settings/LayoutsPage.swift`. All openings go through one function, `LayoutController.open`.

| Do this | You should see |
|---|---|
| Save Claude left, server and logs right; give it a shortcut; press it | All three open and start, with the saved sizes |
| Close one pane at once, before its command starts | No error; the others start |
| Type in a pane before the command starts | Your text stays; the command is not sent |
| Rename a saved folder in Finder, then open the layout | Home folder, a message, and no command |
| Change a command in the JSON by hand, then open the layout (after 7d; until then restart the app) | It asks and shows the new command |
| In the question press Return, then Esc | Both cancel; nothing opened |
| Press Open Without Commands | Panes open, nothing is typed, and it asks again next time |
| Hold the layout's shortcut | It opens once |

- [ ] No way to open a layout skips the question
- [ ] The status icons work in panes of a layout

### 7d.1 Reload and the bar

`Sources/AgentTerminal/Settings/SettingsFileWatcher.swift`, `SettingsProblemBar.swift`, and `reload()` in `SettingsStore`.

**Tests** in a temporary folder: `brokenFileKeepsTheOldSettings`; `reloadSetsAndClearsTheProblem`; `ownSaveIsIgnored`; `handEditAndUnsavedChangeAreBothKept`; `deletedFileKeepsTheSettings`.

| Do this | You should see |
|---|---|
| Change the font size in TextEdit, then in `vim` or `nano` | Both apply within a second |
| Break the JSON and save | The bar with "near line …"; everything keeps working |
| Change a setting while it is broken, then compare the file | The file is unchanged |
| Repair it | The bar goes away |
| Quit and open the app with a broken file | Defaults, the bar, and the file is unchanged |

- [ ] A hand edit never restarts a shell

### 7d.2 Import and export

`Sources/AgentCore/Settings/SettingsImport.swift` (checks and lists changes), `Sources/AgentTerminal/Settings/ImportView.swift`.

**Tests:** `importListsEveryChange`; `cancelChangesNothing`; `onlyTickedPartsChange`; `otherLayoutsStay`; `importNeverApproves`; `newerVersionIsRefused`; `tooLargeIsRefused`; `noBackupMeansNoImport`.

| Do this | You should see |
|---|---|
| Export, change theme and a shortcut, import | The list of changes, then your old settings |
| Import a layout with `echo hi` | The import shows it and nothing runs. Opening it asks. |
| Import a layout with an invisible character in the command | Its code is visible |
| Import a text file that is not JSON | Refused; nothing changed |

- [ ] The backup has the old settings
- [ ] Nothing ran during an import

**Finish:** tick step 7 in `PLAN.md`. Search the saved log for a command, a folder and a layout name from your tests: no hits.

## 9. What step 7 needs from step 6

Checked against `STEP-6-PLAN.md` section 5. Check it again against the finished code before 7b.

| # | Need | In step 6 |
|---|---|---|
| 1 | One store, passed in, and the only writer. The path is passed in, so tests use a temporary folder. | `SettingsStore`, `SettingsFile(url:)` |
| 2 | Room for `shortcuts` and `layouts` at the top level | One struct and one property each in `AppSettings` |
| 3 | Invalid JSON is an error with a line number, not "all defaults" | `SettingsFile.load()` throws `SettingsProblem` |
| 4 | Unknown keys and skipped entries stay in the file | `save` changes only keys that differ. This works because `layouts` and `shortcuts` are objects, not arrays. |
| 5 | `null` is a value, not a missing key | `JSONValue.null` |
| 6 | Apply new settings at once | `replace(with:save:)` |
| 7 | Nothing is saved over a broken file | `problem`, `startNewFile()` |
| 8 | Links stay links; a new file is `0600` | Section 3.2 there |
| 9 | List themes and pick one | `ThemeCatalog.all(in:)`, `useTheme(_:)` |
| 10 | More settings pages | One entry in the page list |

**Warnings** (5.4 and 6.1) are not part of the step 6 reader, which never fails. The `shortcuts` and `layouts` structs keep their own list of skipped entries with the reason. `json` leaves them out, so they stay untouched in the file.

Step 7 must not write its own second reader or writer.

## 10. Where this plan differs from `PLAN.md`

| `PLAN.md` | Here | Why |
|---|---|---|
| Opening a layout makes a new tab | It makes a new group, with one tab per pane | That is how `WorkspaceModel` works |
| Layouts made on this Mac run; imported ones ask | Approval by fingerprint | It also covers hand edits and synced files, and a file cannot fake it |
| Missing folder: use home and say so | Also do not run the command (D2) | The command could hit the wrong files |
| No plain letters or Ctrl+C | Cmd is always needed (D1) | Protects all terminal keys |
| A broken file keeps the last working settings | Defaults if it is already broken at the start | The app has no older copy then |
| Show the line with the problem | "Near line 12" | macOS reports a missing comma on the next line |

## 11. Open risks

1. **An approved command can still change its effect.** `npm run dev` runs what the project says today. The approval covers the text, not the project.
2. **Another program under your user account could fake an approval** in `UserDefaults`. It could also run commands itself, so this protects against files, not against bad programs.
3. **A `.zshrc` that turns on bracketed paste before the prompt** could get the command too early. Not seen here. Test with your real shell in 7c.2.
4. **Digits and signs with Shift** can behave differently in Mac menus on other keyboard layouts. Test early in 7b. If it fails, allow only letters, digits without Shift, arrows and F keys.
5. **Not checked yet:** FSEvents with your editors, and keys reaching the menu while Claude uses the enhanced keyboard mode. Both are in the hand tests.
