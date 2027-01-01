# Agent Terminal

A Mac terminal for running several Claude Code agents at once. It shows which agent needs you and lets you answer without hunting for the tab.

Needs macOS 14 or later. It is an independent project, not made by Anthropic.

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
| `agent-terminal version` | Shows the installed version |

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
