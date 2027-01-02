# Agent Terminal

A Mac terminal for running several Claude Code agents at once. It shows which agent needs you and lets you answer without hunting for the tab.

Needs macOS 13 or later, like Claude Code itself. It is an independent project, not made by Anthropic.

## Install

```bash
curl -fsSL https://raw.githubusercontent.com/vatsal-patel-matlab/agent-terminal/main/scripts/install.sh | bash
```

This puts the app in `/Applications` and opens it. It never uses `sudo`. Use this command and not a browser download: the app has no Apple certificate, so macOS warns about browser copies.

## The command

The installer also adds `agent-terminal`:

| Command | What it does |
|---|---|
| `agent-terminal` | Opens the app |
| `agent-terminal FOLDER` | Opens a new tab in that folder, such as `agent-terminal .` |
| `agent-terminal update` | Installs the newest version (quit the app first) |
| `agent-terminal whats-new` | Lists what is new in each version |
| `agent-terminal browser` | Uses the browser of the app, if Claude may use it in Settings |
| `agent-terminal version` | Shows the installed version |

## Several Claude accounts

Do you start Claude with more than one command, such as `claude`, `claude-b` and `claude-work`? The app finds them by itself, in the aliases, functions and scripts of your shell and in the `~/.claude-…` folders. A new one shows up without any setting:

```bash
alias claude-work='CLAUDE_CONFIG_DIR=~/.claude-work claude'
```

- **Connect:** choose **Agent Terminal > Connect Claude Code…** and tick the accounts. Each has its own settings file and its own backup.
- **Choose:** **Shell > Open Claude Account**, or the account menu in **New Agent Task**. The app remembers your last choice, and **⇧⌘C** opens it in a new tab.

## Your tabs after a restart

After you quit, update or restart, the app opens your tabs again, with their splits, sizes, names and folders. A folder that is gone becomes your home folder, and the app says so.

Claude does not start by itself. A tab where it was open shows **Resume Claude** (**⌥⌘C**), which goes on with the same conversation in the same account. The app saves no terminal text, prompts or commands. To turn this off: **Agent Terminal > Settings… > Open my tabs again when the app starts**.

## Layouts

Save a set of splits that you use often, and open it in one step. **Shell > Layouts > Save Layout…** asks for a name and, if you like, a start command for each terminal, such as `claude` or `npm run dev`. A saved layout is in the same menu. It opens as new tabs and runs its commands. Below the saved ones are ready arrangements, such as two columns or a grid, that open empty terminals in the folder of this tab. If a folder is missing, that terminal opens in your home folder and its command does not run.

## Browser

The app has a browser of its own. It is off, so you can go on with your normal one. To use it, open **Agent Terminal > Settings…** (**⌘,**):

- **Show a browser in the app:** open it with the globe button at the top right, **⇧⌘B**, or the **Browser** tab beside Changes, also on the Agents page. There is one browser for the whole app.
- **Let Claude use it:** ask Claude to "test this in the browser". It can open, read, click, fill in, take screenshots and see console errors, one agent at a time. It can then also use the sites where you are logged in there, so this is a separate switch.

If you update from an older version, choose **Agent Terminal > Update Claude Connection…** once before you let Claude use it, and restart open Claude sessions.

## Command palette

Click **Search** at the top right, or press **⇧⌘P**, and type what you want to do, such as `split` or `inbox`. It finds every menu command and every open tab by name, also when you leave letters out. The arrow keys choose, Return runs and Esc closes. What you used last comes first. Tab switches between everything and only chats.

Press **⌘/** to see every keyboard shortcut on one page, with a search. Click the keys of a command there to change them. It is also in **Settings > Keyboard Shortcuts** and in the Help menu.

## Look

**Agent Terminal > Settings… > Appearance** has four themes (Dark, Midnight, Light and Paper), and copies of them that you can edit. It can follow the light and dark of your Mac. The font, line spacing, cursor, opacity and a background image are there too. In the View menu:

- **Sidebar** (**⌃⌘S**): your projects with their tabs. Drag a tab to move it.
- **Focus Mode** (**⌥⌘F**): only the terminal you are in. The others of this tab keep running.
- **Zen Mode** (**⌃⌘Z**): one agent in full screen and nothing else. A small button tells you when another one needs you.
- **Compact Mode** (**⌃⌘C**): less space, so more fits.
- **Mini-map** (**⌃⌘M**): the whole terminal in small, beside its text.
- **Notification History** (**⇧⌘H**): the notifications since the app started, with a search.

## Text size

**⌘+** and **⌘-** make the text bigger and smaller in all terminals at once, and **⌥⌘0** makes it normal again. The app remembers the size. **⌃⌘=**, **⌃⌘-** and **⌃⌘0** do the same for only the terminal you are in, until it closes. You can also set it in **Agent Terminal > Settings…**.

## Context and limits

The app shows how full the context of each agent is, in the Git bar under its terminal and on the Agents page. Under the list of agents it also shows how much of the 5-hour and 7-day limits each Claude account has used, and when they reset. A warning sign appears from 80% of the context and 90% of a limit. Limits appear only for a Claude subscription, after the first answer.

Claude tells these numbers only to its status line, so **Connect Claude Code…** also changes `statusLine` in your Claude settings:

- **You have a status line:** it goes on as before. Our command runs around it and gives the app a copy of its input.
- **You have none:** you get one that shows how full the context is, only inside this app.

**Disconnect Claude Code…** puts your own status line back. If you update from an older version, choose **Agent Terminal > Update Claude Connection…** once.

## Find an old chat

Press **⇧⌘F** to find any old Claude chat by the words in it, and Return to open it again in its project folder. The command palette (**⇧⌘P**) finds chats too, from three letters on. Your chats are only read, and their text is kept in memory and never saved anywhere else.

## Continue when the usage limit resets

When an agent stops at the usage limit, press **Continue at 05:00** under its terminal or on the Agents page. About a minute after the limit resets, the app sends "continue" to that agent, once. You can cancel it any time before. **View > Continue All When the Limit Resets** does this for every stopped agent. Keep the app open: the plans are not kept when you quit.

## Small things that help every day

- **Close an agent:** on the Agents page, point at an agent and click its **×**, or press **Close…** at the top right. With the arrow keys, choose one and press Delete. The app asks first, and the files stay.
- **Reopen a closed tab:** **⇧⌘T** opens it again in the same folder, and offers to resume Claude if it was open there. The app remembers the last 10 until you quit.
- **Saved prompts:** save what you ask often with **Shell > Saved Prompts > Save Prompt…**. Choose one there or in the command palette to send it to the agent in front. If Claude is busy, it goes to that agent's queue.
- **Send to several agents:** **⇧⌘E** sends one prompt to all the agents that you tick. It never answers an open permission request or question.
- **Copy Claude's last answer:** **⇧⌘L** copies the whole answer as plain text.
- **Open a file from the terminal:** **⌘-click** a path such as `Sources/App.swift:42`. Text files open, in Cursor or VS Code at that line if you have one of them. Everything else is only shown in Finder, so a click never runs anything.
- **Edit a line like in other Mac apps:** **⌘⌫** deletes it, **⌘←** and **⌘→** go to its start and end, and **⌥←** and **⌥→** move by a word.
- **Jump to the agent that needs you from any app:** **⌃⌥⌘A**. You can turn it off in Settings.
- **Dock icon:** shows how many agents wait for you.
- **Your Mac stays awake** while an agent works. The screen can still turn off, and closing the lid still puts it to sleep. You can turn this off in Settings.
- **Resume Claude chats automatically:** off until you turn it on in Settings, under Tabs. Claude then opens again in your restored tabs when the app starts. Nothing is sent to it.

## Update

When there is a new version, the button at the top right says **Update**. Click it to see what is new, then choose **Restart and Update** or **Update When I Quit**. The app never restarts by itself. When the app is closed, `agent-terminal update` does the same.

## Remove

Choose **Agent Terminal > Disconnect Claude Code…** first, so its hooks leave your Claude settings. Then quit the app and run:

```bash
rm "$(which agent-terminal)"
rm -rf /Applications/AgentTerminal.app
```

## Build it yourself

Needs Swift 6.1 or later.

```bash
swift test
./scripts/build-app.sh
open dist/AgentTerminal.app
```

## New versions

Every push to `main` that changes more than documents is tested, built and published. The commit titles since the last version become the "What's new" list, so write them for the people who use the app. Start a title with `Internal:` to leave it out.
