# Step 6: Look and feel (detailed plan)

This file replaces the short "Step 6" text in `PLAN.md` while step 6 is built. `AGENTS.md` still applies in full.
Build one sub-step at a time and do its test before the next one.

## Decisions needed from you

| # | Question | Recommendation |
|---|---|---|
| D1 | What does the app look like before you change anything? | **Exactly like today.** Today's colours become the theme "Midnight". "Follow the Mac" is off until you turn it on. |
| D2 | macOS has no official "blur strength". Is on/off enough? | **Yes:** a blur switch and an opacity slider. A strength slider would need private macOS functions, which can break with an update. |
| D3 | Which status icon styles? | **Two: "Bars" (today) and "Symbols"** (Mac symbols such as a tick and a pause sign). Plain coloured dots are out: `AGENTS.md` forbids showing status by colour alone. |
| D4 | A split can hold panes from two projects. Where does it go in the sidebar? | **It stays together,** under the project of its first pane. The other pane still shows its own project colour. |
| D5 | Should new projects get a colour automatically? | **No.** A project has no colour until you pick one, so colours always mean something. |
| D6 | `Theme` is used directly in 13 files. May it stay one shared place that changes, although `AGENTS.md` says "no hidden globals"? | **Yes, as the one exception,** written by one function only. Passing colours into every view changes far more code for the same result. |

## 1. Goal

You can change how the app looks while your agents keep running. Nothing restarts, and the choice is still there tomorrow.

**Not in step 6** (this is step 7): palette, custom shortcuts, layouts, import and export, reloading after an edit by hand.
**Not in version 1:** background pictures, a theme per tab, ligature switches, downloading themes.

## 2. Rules

1. **A bad settings file never crashes the app and is never overwritten.**
2. One bad value affects only itself. Everything else in the file still counts.
3. Changing the look never restarts a shell and never sends text to a pane.
4. Views read settings. Only `SettingsStore` changes and saves them.
5. Logs may contain key names and counts, never folder paths or file contents.

## 3. The settings file

`~/.config/agent-terminal/settings.json`. The app creates the folder and the file at the first change, not at the first start.

```json
{
  "version": 1,
  "theme": { "followMac": false, "fixed": "midnight", "dark": "midnight", "light": "paper" },
  "font": { "name": "", "size": 13, "lineSpacing": 1.15 },
  "window": { "opacity": 1, "blur": false, "tabs": "top", "sidebarWidth": 220 },
  "status": { "icons": "bars", "motion": true, "colors": { "done": "#4FD8A4" } },
  "projects": { "/Users/me/code/shop": { "color": "#FF8E99", "icon": "cart" } },
  "themes": { "my-theme": { "name": "My theme", "isDark": true, "background": "#0B0D12" } }
}
```

| Key | Default | Allowed |
|---|---|---|
| `version` | 1 | 1. Missing counts as 1. |
| `theme.followMac` | false | true, false |
| `theme.fixed` | `midnight` | id of a theme |
| `theme.dark`, `theme.light` | `midnight`, `paper` | id of a dark / a light theme |
| `font.name` | `""` (the Mac's own fixed-width font) | name of an installed fixed-width font family |
| `font.size` | 13 | 9 to 28 |
| `font.lineSpacing` | 1.15 | 1.0 to 1.6. Below 1.0 letters are cut off. |
| `window.opacity` | 1 | 0.5 to 1 |
| `window.blur` | false | Has an effect only below opacity 1 |
| `window.tabs` | `top` | `top`, `sidebar` |
| `window.sidebarWidth` | 220 | 160 to 360 |
| `status.icons` | `bars` | `bars`, `symbols` |
| `status.motion` | true | The Mac's "Reduce motion" always wins |
| `status.colors.*` | from the theme | `ready`, `working`, `permission`, `question`, `done`, `failed`, each `#RRGGBB` |
| `projects.<folder>.color` | none | `#RRGGBB` |
| `projects.<folder>.icon` | none | name of a Mac symbol; the window offers about 24 |
| `themes.<id>.*` | from "Midnight" or "Paper", by `isDark` | see 4.1 |

### 3.1 Broken input

| Problem | What happens |
|---|---|
| Key missing, wrong type, or unknown word | Default for that key only. `true` is not a number and `1` is not true. |
| Number out of range | Moved to the nearest limit |
| Bad colour | That one colour comes from the default |
| Theme does not exist | `midnight`, or `paper` for `theme.light` |
| Font not installed | The Mac's font is shown; the name stays in the file, so it works again on a Mac that has it |
| Symbol does not exist | No icon |
| Unknown key | Ignored and kept |
| Not JSON, or not an object | All defaults. The app works and changes apply, but **nothing is saved**. The settings window says so, with the line number. |
| `version` above 1 | Known keys are read, **nothing is saved**, and the window says why |
| Cannot be read or written | Same: works, and says it is not saved |

The line number comes from `NSJSONSerializationErrorIndex` of `JSONSerialization`: count the line ends before it. For a missing comma it points at the next line, so write "near line 12". An empty file has no line number.

For the "nothing is saved" cases the window has "Show in Finder". For a broken file it also has "Start a new file": `SettingsStore.startNewFile()` renames the old one to `settings.json.broken-<date>`, then saves the settings in use. If the rename fails, nothing is written.

### 3.2 Saving

1. Wait 0.5 seconds after the last change. On quit, save at once and wait for it.
2. Off the main thread, read the file **again**. If it is broken now, stop (3.1).
3. Change only the keys whose value the app changed. So unknown keys, edits made by hand meanwhile, and bad values you never touched all stay.
4. Follow a symbolic link (people keep settings in a dotfiles folder), write with `.atomic`, keep the file's permissions. `ClaudeSettingsFile.apply` already does it this way; share that part, do not copy it.
5. If there is no file (first change, or somebody deleted it), write **all** settings, readable only by the user (`0600`).
6. Did a hand edit and the app change the same key? The app's value is saved. All other hand edits stay.

**Use `JSONEncoder`, not `JSONSerialization`.** Checked on this Mac: `JSONSerialization` writes 1.15 as `1.1499999999999999`, `JSONEncoder` writes `1.15`. The app sorts keys, so a hand-made order is lost.

## 4. How it looks

### 4.1 Themes

A theme has `name`, `isDark`, `background`, `text`, `mutedText`, `accent`, `cursor`, `selection`, 16 terminal colours in `ansi`, and the status colours. Lines, hover and the selected tab are white or black with low opacity, chosen by `isDark`.

**One `background` for window and terminal,** as today. The transparency in 4.3 depends on it.

| Id | Name | Background | Text | Muted | Accent |
|---|---|---|---|---|---|
| `midnight` | Midnight (today) | `0B0D12` | `D5DAE6` | `7F889C` | `8B9CFF` |
| `graphite` | Graphite | `1C1C1E` | `E4E4E7` | `98989F` | `6CB6FF` |
| `paper` | Paper | `FAF6EE` | `3A342B` | `756B5C` | `9A4A1C` |
| `daylight` | Daylight | `FFFFFF` | `1F2430` | `667085` | `3B5BDB` |

The contrast of these is calculated: text at least 11, muted at least 4.9, accent at least 5.7. Status colours for light themes: working `1D5FD1`, permission `9A5B00`, question `7A3FC4`, done `0F7A52`, failed `C62F45` (at least 5.0 on Paper). Choose the other colours in 6.2; a test checks them.

**Hard to read:** text on background below 4.5 shows a warning with the number. It warns, it does not forbid.

**Follow the Mac:** set `NSApp.appearance = nil` and watch `NSApp.effectiveAppearance`. For a fixed theme set `NSApp.appearance` to `.darkAqua` or `.aqua`. This also covers dialogs and the inbox. Remove the fixed `window.appearance` in `AppDelegate`.

### 4.2 What SwiftTerm 1.21.0 can do

Read in `.build/checkouts/SwiftTerm`:

| Need | Function | Note |
|---|---|---|
| 16 colours | `installColors(_:)` | Also redraws. Call it **last**: setting text or background colour alone does not redraw. |
| Text, background | `nativeForegroundColor`, `nativeBackgroundColor` | Old text changes too, unless a program chose an exact colour |
| Cursor | `caretColor`, `caretTextColor` | Set both. Otherwise the letter under the cursor takes the background's transparency. |
| Selection | `selectedTextBackgroundColor` | |
| Font | `font` | Finds bold and italic itself. Clears the selection. |
| Line spacing | `lineSpacing` | |
| Transparency | `backgroundOpacity` | Works on the default background only; text stays solid |

**What it cannot do, and the choice:**

| Problem | Choice |
|---|---|
| Setting `font` and `lineSpacing` each resizes the terminal, so Claude redraws | Set only what changed. Use steppers for both, not sliders. |
| Programs may change text and background colour themselves | The next theme change wins. No extra code. |
| A program that swaps text and background for the whole screen (rare; `vim` flashing) gets see-through text while transparency is on | Accept it. It ends when the program swaps back. |
| Claude Code picks its own colours. A dark Claude theme on a light terminal is hard to read. | The app cannot change that. A light theme shows one line in the settings: "In Claude, run `/theme` and choose auto." Claude's docs say auto detects the terminal's background. |

### 4.3 Transparency and blur

Two half-clear layers on top of each other look darker, so **only one view paints the background**:

- New `BackdropView` behind everything: the theme background at the chosen opacity, and below that an `NSVisualEffectView` (`.behindWindow`) if blur is on.
- Below opacity 1: `window.isOpaque = false`, window colour clear, `PaneChromeView` paints no background, and terminals get `backgroundOpacity = 0`.
- At opacity 1 everything is solid, as today. No blur view exists, so nobody pays for it.
- `QueueListView` lies over the terminal's area and stays solid.
- With "Reduce transparency" on, opacity counts as 1. Watch `NSWorkspace.accessibilityDisplayOptionsDidChangeNotification`; the same notice covers "Reduce motion".

### 4.4 Projects

- **A project is** the nearest folder upwards that contains `.git` (a folder, or a file as in worktrees). Without one it is the current folder.
- **Its colour and icon** come from the closest entry in `projects`: the project folder itself or the nearest folder above it. `/code/shop` does not match `/code/shop-old`.
- **Shown as** a 3-point stripe on the left edge of the pane, and the icon in the project colour on the tab. Without an icon, the tab has a small stripe. The pane's border keeps its meaning: focus and status.
- **When it updates:** a shell does not say when you use `cd`. So one timer asks every 2 seconds while the window is visible, and also when a tab opens. Asking for the folder is cheap; the search for `.git` runs off the main thread and only when the folder changed.

### 4.5 Sidebar

```text
| (o o o)          +  |
| SHOP                |
|  ⏸ Login page   2m  |
|  ▮ Tests        3   |
| BLOG                |
|  ✓ New post         |
```

- The same tabs as `TabButton`: status, title, queue count, close, rename, drag. One more thing: how long an agent waits, only for waiting and asking. VoiceOver reads it.
- Projects appear in the order of their first tab. Splits keep their shared outline (D4).
- **Cmd+1 to Cmd+9 and "Move Tab" follow the order you see.** In the sidebar that can differ from `WorkspaceModel.tabs`, so one function gives the visible order to both.
- Drag to reorder inside a project, or onto a pane to split. A tab cannot be dropped into another project, because its folder decides that.
- The right edge can be dragged. New tab and split buttons are at the top.

### 4.6 The settings window

Cmd+, opens one window. Pages: **Look** (theme, follow the Mac, opacity, blur, tabs), **Font**, **Status**, **Projects**, **My themes**. Every change applies at once to all panes; that is the preview. Each page has "Reset this page". Every control has a label and works from the keyboard.

**My themes:** "Copy" makes `themes.<id>` from any theme, and only copies can be edited, renamed or deleted. Deleting the theme in use goes back to the default.

## 5. What step 7 can rely on

All in `Sources/AgentCore/Settings/`, without AppKit.

```swift
public enum JSONValue: Codable, Equatable, Sendable       // object, array, string, number, bool, null

public struct AppSettings: Equatable, Sendable {
    public static let defaults: AppSettings
    public var theme, font, window, status, projects, themes   // one struct or dictionary per key in section 3
    public init(json: JSONValue)      // never fails; section 3.1
    public var json: JSONValue        // every known key, including defaults, and "version"
}

public struct SettingsFile: Sendable {
    public init(url: URL)
    public func load() throws -> AppSettings?      // nil: no file. Throws SettingsProblem.
    public func save(_ new: AppSettings, changedFrom old: AppSettings) throws   // section 3.2
}

public enum SettingsProblem: Error, Equatable, Sendable {
    case broken(line: Int?), newerVersion, cannotRead, cannotWrite
}

@MainActor @Observable public final class SettingsStore {
    public private(set) var settings: AppSettings
    public private(set) var problem: SettingsProblem?          // not nil: nothing is saved
    public let file: SettingsFile
    public var onChange: ((_ old: AppSettings, _ new: AppSettings) -> Void)?
    public func update(_ change: (inout AppSettings) -> Void)  // change, tell everyone, save soon
    public func replace(with new: AppSettings, save: Bool)     // a whole new value
    public func flush()                                        // save now and wait
    public func startNewFile()                                 // section 3.1
}
```

- **Applying a whole new value:** `replace(with:save:)`. With `save: true` it goes to the file like any change (import). With `save: false` the value counts as already saved (the file was edited by hand), and `problem` is cleared. Both call `onChange` once, and everything on screen follows. If the new file is broken, do not call it: the old settings stay.
- **Adding a section,** for example `shortcuts` or `layouts`: add one tolerant struct with `init(json:)` and `json`, and one property in `AppSettings`. `SettingsFile`, `SettingsStore` and `version` do not change. Step 7 owns the names and contents of its keys.
- **Use objects with ids, not arrays,** for lists of things, as `projects` and `themes` do. Objects are merged key by key. An array is always replaced as a whole.
- **Unknown keys** stay in the file at every level of an object, because `save` changes only keys whose value differs between `old` and `new`. A known entry that is gone from `new` is removed. They are not part of `AppSettings`, so an export made from `AppSettings.json` does not contain them.
- **Themes to list:** `ThemeCatalog.all(in: settings)` gives the built-in themes and yours, with id and name. `AppSettings.useTheme(_ id:)` picks one and turns "Follow the Mac" off.
- **Settings pages** are one list. A new page is one entry and one file.
- **`onChange` has one listener,** `AppDelegate`, which passes it on, as it does for `AgentStore`. SwiftUI views observe the store directly.

## 6. Sub-steps

### 6.1 Check the risky parts first (throwaway)

A small app outside the repo with SwiftTerm 1.21.0: a clear window, blur, `backgroundOpacity = 0`, and real Claude in `~/Desktop/agent-test`.

- [ ] Text is solid and leaves no traces while scrolling
- [ ] Scrolling long output with blur feels as fast as without (this is an Intel Mac)
- [ ] Theme, font and spacing change while Claude works: nothing restarts, and the text is laid out again
- [ ] Claude with `/theme` auto is readable on Paper; write down if it follows a change by itself or only after a restart
- [ ] **If blur is slow or leaves traces:** stop and tell the user. The fallback is no transparency.

### 6.2 The rules, without UI

| File in `Sources/AgentCore/Settings/` | Its one job |
|---|---|
| `JSONValue.swift` | JSON as a Swift value, and changing only the keys that differ |
| `AppSettings.swift` | The sections, defaults, limits, reading and writing |
| `SettingsFile.swift` | Load and safe save |
| `SettingsStore.swift` | The one value everybody reads; waits before saving |
| `ThemeColors.swift` | A theme, colours from `#RRGGBB`, contrast |
| `ThemeCatalog.swift` | The four built-in themes, plus yours; which theme is active now |
| `Projects/ProjectFinder.swift` (in `AgentCore`) | Folder to project, folder to its closest entry. Gets "does this path exist" passed in. |

The safe write moves out of `ClaudeSettingsFile` into one shared function. Its existing tests must pass unchanged.

**Tests, written first, in temporary folders only:** `emptyObjectGivesDefaults`; `eachBadValueFallsBackAlone`; `numbersAreLimited`; `trueIsNotANumber`; `unknownKeysSurviveASave`; `editsByHandSurviveASave`; `badValuesYouDidNotTouchStay`; `removedEntriesLeaveTheFile`; `brokenFileIsNeverWritten`; `lineNumberIsRight` (also with emoji before the mistake); `emptyFileOnDiskIsBroken`; `deletedFileIsWrittenInFull`; `newFileIsPrivate`; `startNewFileKeepsTheOldOne`; `newerVersionIsNeverWritten`; `savesThroughASymbolicLink`; `manyChangesSaveOnce` with a fake delay; `flushSavesNow`; `replaceWithoutSaveWritesNothing`; `builtInThemesAreReadable` (text 4.5, status and `ansi` 1 to 6 at least 3); `activeThemeFollowsTheMac`; `closestProjectWins`; `similarFolderNamesDoNotMatch`; `gitFileCountsAsProject`.

- [ ] Every row of 3.1 has a test
- [ ] No AppKit in `AgentCore`, and no real `~/.config` in a test

### 6.3 Colours and fonts change live

- `WorkspaceController.swift` has 302 lines and the limit is 300. **First** move the shell part (`startSession` to `folder(of:)`) into `WorkspaceController+Shells.swift`, without changing behaviour.
- `Settings/Theme.swift`: `Theme.text` and the others read from one current theme. Shapes such as `paneRadius` stay fixed. One function, `LookController.apply`, sets it and then updates everything.
- New `Settings/LookController.swift`: turns settings into colours and font, follows the Mac, and updates the window, all `sessions` (also in hidden tabs) and all views.
- A small protocol `Themed` with `applyTheme()` for views that store a colour. One function walks the view tree. Needed in `PaneChromeView`, `PaneLayoutView`, `TabStripView`, `StripIconButton`, `TabButton`, `StatusIconView`, `QueueBarView`, `QueueListView`, `QueueComposerView`. `TabButton.update` and `StatusIconView.update` skip equal values, so they must not skip here.
- `AgentTerminalView` gets `apply(theme:font:lineSpacing:opacity:)` in the order of 4.2. Its `init` uses the same function.
- The inbox redraws when the store changes.

- [ ] With no settings file, the app looks exactly as before
- [ ] Changing the theme in the test file and restarting shows all four themes, with no dark leftovers in a light one

### 6.4 The settings window, opacity and blur

Files: `Settings/SettingsWindow.swift`, `SettingsView.swift`, one file per page, `BackdropView.swift`; "Settings…" (Cmd+,) in `AppMenu`. **Show a picture of the window before building it.**

- **Fix first:** "Close Tab" (Cmd+W) always closes a terminal tab, also when another window is in front. With the settings in front it must close the settings. The inbox gets the same fix, in `AppMenuTarget.closeTab`.
- Fonts: `NSFontManager.availableFontNames(with: .fixedPitchFontMask)`, grouped by family, with "Mac default" first. This Mac has only five: Andale Mono, Courier New, Menlo, Monaco, PT Mono.

- [ ] Every change is visible at once in all panes, also in tabs you open later
- [ ] A broken file shows the message, and the file is unchanged after ten changes and a quit
- [ ] Everything works with the keyboard only

### 6.5 Status icons

`StatusMark` gets the style and the colours. Symbols: `circle`, `circle.dotted`, `pause.circle.fill`, `questionmark.circle.fill`, `checkmark.circle.fill`, `exclamationmark.triangle.fill` (all exist here). In the menu bar they stay one colour. Motion off stops the wave and the drawn tick.

- [ ] Both styles are right on tabs, pane headers, the menu bar and its list
- [ ] Each status is recognisable without colour

### 6.6 Projects

New `Workspace/ProjectTracker.swift`: the timer, and the project of each pane (4.4). It is the only place that keeps it. The page "Projects" lists open projects and saved ones, with eight colours, a free colour, and the symbols. The tab's right-click menu has "Project colour and icon…".

- [ ] `cd` into another project changes stripe and tab within about 2 seconds
- [ ] Typing stays fast with eight panes open
- [ ] Closing a pane removes it from the tracker

### 6.7 Sidebar

- **First** split up `TabStripView` (265 lines): the code for the red, yellow and green buttons goes to `Layout/WindowButtons.swift`, because the sidebar needs it too.
- `AgentStore` gets the time passed in, and `AgentSummary` gets `since`, by the same rule as `order`. The text "2m" comes from the inbox's `wait(_:)`: move it to `AgentCore` and use it in both.
- `AgentCore/SidebarSections.swift`: groups and projects in, sections and visible tab order out. **Tests:** `projectsInOrderOfFirstTab`; `splitStaysTogether`; `noTabIsLostOrDoubled`; `shortcutsFollowTheVisibleOrder`; `sinceSurvivesPermissionToQuestion`.
- `Layout/SidebarView.swift` shows it with `TabButton`. `TabStripViewDelegate` becomes `TabListDelegate`, shared by both. `WorkspaceController.attach` can switch between them while running.

- [ ] Switching five times: same tabs, same shells, same splits, and the keyboard stays in the terminal
- [ ] The window buttons are in the right place in both, also after full screen

### 6.8 Your own themes

The page "My themes" (4.6), with `ColorPicker` for each colour and the contrast warning.

- [ ] Copy, edit, rename, delete and restart work; a built-in theme cannot be changed

### 6.9 Final check

| Do this | You should see |
|---|---|
| Change theme, font and opacity while Claude works in two tabs | Every pane updates at once; nothing restarts |
| Blur on, then "Reduce transparency" on in the Mac's settings | The window turns solid, and clear again after |
| "Follow the Mac", then switch the Mac to light | App, inbox and dialogs change |
| Every page on Paper, and the inbox and queue | Everything is readable |
| Two projects, two colours, in one split | Each pane shows its own |
| Sidebar: Cmd+1 to Cmd+9, drag, rename, close | It follows what you see |
| Change something and quit within half a second | It is saved |
| Add an unknown key by hand while the app runs, then change the font | Your key is still there |
| Put a `{` too many into the file, start the app | A message; the file is unchanged |
| Settings in front, press Cmd+W | Only the settings close |
| Delete the settings file and restart | Looks like today |

**Finish:** `swift test` passes, no new warnings, tick step 6 in `PLAN.md`, search the log for a folder name: no hits.

## 7. Open risks

1. **Blur can be slow on an Intel Mac,** above all in full screen. 6.1 decides.
2. **Not everything follows a theme.** Exact colours that a program printed stay as they were.
3. **Claude may not notice a theme change while it runs.** The docs do not say how it detects it.
4. **The project of a pane can be up to 2 seconds late,** and it is the shell's folder. If Claude itself works in another folder, the app does not see it.
5. **Saving sorts the keys** of a file you arranged by hand.
6. **An edit by hand is not visible in the running app until step 7,** but it is not lost.

## 8. Where this plan differs from `PLAN.md`

- "Limit numbers to safe ranges" and "Warn if the text is hard to read" now have exact numbers.
- "Tab bar or sidebar" comes last, because it needs projects and the wait time.
- Blur is on/off, not a strength (D2).
- Themes have one background for window and terminal (4.1).
- A broken file is protected already in step 6. Step 7 adds the reload.
- New: the Cmd+W fix, and `since` in `AgentStore`, which has only an order today and no time.
- `Theme` as a shared, changing place is an exception to `AGENTS.md` (D6).
