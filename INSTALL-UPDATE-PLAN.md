# Install and update plan: one command to install, updates from `main`

**Status on 2027-01-01: built. Not yet published or tried with a real release.** `AGENTS.md` still applies in full.
Build one step (U1 to U5) at a time and do its test before the next one.

## 1. Goal

- Anyone with a Mac pastes one command and has the app. No Xcode, Swift or Git needed.
- A push to `main` that passes the tests reaches every installed app.

```bash
curl -fsSL https://raw.githubusercontent.com/vatsal-patel-matlab/agent-terminal/main/scripts/install.sh | bash
```

## 2. Decisions

| # | Question | Answer |
|---|---|---|
| E1 | Where do people download from? | **Leaning to B, not confirmed:** make this repo public. The other choice, A, is a separate public repo with only the finished app. It keeps the code private but needs an access key, and builds use the account's paid allowance. |
| E2 | What makes a new version? | Proposed: every push to `main` that passes the tests. Unfinished work stays on another branch. |
| E3 | When does an update go in? | Proposed: only on a click on "Restart to update", or when the user quits. Never by itself, because a restart stops running agents. |
| E4 | Apple Developer account ($99 a year)? | Proposed: not now. See section 6. |

## 3. How it works

```text
push to main -> GitHub: test -> build -> publish release -> app sees it -> downloads -> "Restart to update"
                         fails: stop, nobody gets it
```

- **Version:** `0.1.<GitHub run number>`. It only goes up, and nobody has to edit a file.
- **Release files:** `AgentTerminal.zip` and `AgentTerminal.zip.sha256`.
- **One installer:** the same `install.sh` does the first install and the update. The app carries its own copy, so an update never runs a freshly downloaded script.

## 4. Safety rules

1. No restart without a click. If agents are running, the question says how many.
2. The old app stays until the new one is unpacked and checked. If anything fails, the old app is put back.
3. An update is refused if its checksum, app identifier or signature seal is wrong, or if its version is not newer.
4. Downloads use HTTPS and only this repo's releases. The check sends no user or project details.
5. The installer never uses `sudo` and never touches `~/.claude` or the app's settings.
6. Copies outside an Applications folder, such as `dist/`, never update themselves.
7. The release job runs only for `main`, never for pull requests from other people.

**Limit:** the checksum finds broken downloads, not a stolen GitHub account. Whoever can push to `main` can put code on every user's Mac. Two-step login on GitHub is a must.

## 5. Steps

### U1. Make the repo safe to publish

- [x] Search the whole Git history for passwords, keys and private details. Stop and tell the user if anything is found.
- [x] Tell the user which name and email the commits show.
- [x] User picks a licence. Without one, others may read the code but have no clear right to use it.
- [x] Add a short `README.md`: what it is, the install command, how to remove it.

**Test:** the search result is shown to the user before anything becomes public.

### U2. Build for every Mac

- [x] `build-app.sh` takes the version from outside (default `0.1.0`) and can build for Intel and Apple Silicon in one app.
- [x] `.github/workflows/release.yml`: run tests, build, zip, checksum, publish. Use Swift 6.1.2, as here.

**Check first:** which GitHub Mac machine has Swift 6.1.2, and whether the build for both chips works with SwiftTerm 1.21.0.
**Test:** the release app lists both `x86_64` and `arm64`. A push with a failing test, on a trial branch, publishes nothing.

### U3. Install command

- [x] `scripts/install.sh`: check macOS 14 or later, download, check, put in `/Applications` (or `~/Applications` if that is not writable), open.
- [x] If the app is open, ask the user to quit it. Never close it for them.

**Test:** fresh install, install over an old copy, no internet, broken zip, app open. Tests use a temporary folder.

### U4. Make it public

- [ ] User says yes to this exact step. Then change the repo to public.
- [ ] Run the install command on a Mac that is not logged in to GitHub.

### U5. Updates inside the app

- [x] `AgentCore/Updates/`: is this version newer, may this copy update itself. Fully tested, including broken answers.
- [x] `AgentTerminal/Updates/`: check at start and every 6 hours, download off the main thread.
- [x] Small "Restart to update" button, and "Check for Updates…" in the app menu. No pop-ups.
- [x] Setting to turn automatic checks off.
- [x] Restart goes through the existing quit path in `AppDelegate`, so shells and waiting requests are closed properly.

**Test:** a real update from one published version to the next. Offline, GitHub down and a broken download leave the old app working.

## 6. Known limits

- **First install must be by the command.** A copy downloaded in a browser shows a macOS security warning without an Apple account.
- **macOS may ask for folder permissions again after an update,** because the app has no fixed Apple signature. An Apple Developer account should fix both.
- **Apple Silicon can't be tested on this Intel Mac.** Someone with an M1 or later has to try it.
- **Copies given out before U5 don't update themselves.** They need the install command once more.
- **Making the repo private again** breaks installs and updates, and does not take back copies people made.

**Not in this plan:** Homebrew, App Store, beta versions, going back to an older version from the app, Windows or Linux.

## 7. Time

About 30 to 45 minutes of Claude's time, mostly waiting for builds and tests. More if the first GitHub build needs fixes.

**User:** say yes to U4, pick a licence, click "Restart to update" once, and find someone with an Apple Silicon Mac.
