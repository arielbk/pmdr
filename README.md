# pmdr

<p align="center">
  <img src="design/brand/pmdr-app-icon.svg" width="144" alt="pmdr app icon: an amber countdown arc on a dark tile">
</p>

A pomodoro timer for people who live in the terminal, and for the agents working next to them. One session, many ways to drive it: start it from a shell, pause it with a hotkey, glance at it in the menubar, jot a thought down mid-focus without breaking flow, and let your coding agent ask what you have been working on.

<p align="center">
  <img src="design/screenshots/popover.png" width="300" alt="The pmdr menubar popover mid-focus: a dial counting down, the project name, and Pause and Stop buttons">
</p>

## Install

```sh
npm install -g @arielbk/pmdr
pmdr setup
```

`pmdr setup` installs the macOS menubar app, offers to launch it at login, and adds the [agent skill](#for-agents) if you have a coding agent on the machine. Every setting already has a sensible default, so setup has no questions about durations or goals.

**Requirements:** Node 18+. The menubar app needs macOS 14 or later.

### Upgrading

```sh
npm install -g @arielbk/pmdr@latest
pmdr app install          # move the menubar app to the version the CLI ships
npx skills update pmdr-cli
```

`pmdr app status` tells you whether the installed app is up to date.

## The menubar app

The app lives in the menubar only, with no Dock icon. The menubar shows a ring that empties as the phase runs down, and the time left.

- **Popover.** Click the menubar item to see the dial, pick a project, and start, pause or stop. The dots at the top track your progress towards the long break.
- **Floating timer.** A small dial that stays above your windows. Hover over it for the countdown and controls; right-click to hide it.
- **Notes.** Summon the capture panel from anywhere, type whatever is on your mind, and press Return. It is stamped with the time and the current session. pmdr only collects; reading notes back is your agent's job.
- **Projects.** Rename projects, give them a colour, and archive the ones you are done with.
- **Insights.** Focus time per week, stacked by project, over 4 weeks, 12 weeks or 6 months.
- **Settings.** Durations, the cycle until the long break, sounds, automatic breaks, launch at login, and the shortcuts below.

<p align="center">
  <img src="design/screenshots/notes.png" width="480" alt="The note capture panel with two of today's notes listed underneath">
</p>

<p align="center">
  <img src="design/screenshots/insights.png" width="640" alt="The Insights window: weekly focus hours stacked by project, with a trend row per project">
</p>

| Shortcut | Does                                                         |
| -------- | ------------------------------------------------------------ |
| ⌥⌘↩      | Start, pause or resume (opens the popover to pick a project) |
| ⌃⌥⌘N     | Open or close the note capture panel                         |
| ⌃⌥⌘P     | Show or hide the floating timer                              |

All three can be changed in Settings.

## The CLI

```sh
pmdr                # set up, attach to the running session, or start one
pmdr start          # start a focus session (--project NAME)
pmdr status         # current session, human-readable
pmdr status --json  # current session, for scripts, the menubar and agents
pmdr pause
pmdr resume
pmdr stop
pmdr note "..."     # capture a timestamped note against the current session
pmdr today          # today's sessions
pmdr log            # sessions and notes over a date range (--from/--to, inclusive)
pmdr project ...    # add, rename, colour and archive projects
pmdr config ...     # durations, daily goal, sounds
pmdr serve          # serve a read-only status page on your local network
pmdr app ...        # install, update or remove the menubar app
```

Open as many terminals as you like. They all read and write the same session, and so does the menubar app.

Bare `pmdr` does the most useful of three things:

| Situation                              | What `pmdr` does                         |
| -------------------------------------- | ---------------------------------------- |
| Nothing set up yet, on a terminal      | Runs `pmdr setup`                        |
| A session is already running or paused | Attaches to it and renders the countdown |
| Anything else                          | Starts a pomodoro, like `pmdr start`     |

"Set up" means any of a completed `pmdr setup`, a `config.json`, a project, or a session you have run before, so an upgrade never drops an existing install back into onboarding.

Every command is safe to script. Without a TTY, `pmdr` and `pmdr start` start the session, print one line pointing at `pmdr status --json`, and exit instead of holding the pipe open. `pmdr setup` is the only command that needs an interactive terminal; without one it prints the non-interactive equivalents (`pmdr app install`, `pmdr app login --enable`, `npx skills add arielbk/pmdr`).

`pmdr serve` listens on port `7777` by default (`--port` to change it). Open `http://<machine-name>.local:<port>` from another device on the same network to see the live status.

## For agents

pmdr is built to be driven by coding agents as much as by people. This repo ships an [agent skill](skills/pmdr-cli/SKILL.md) that teaches Claude Code, and any other agent that reads `SKILL.md` files, to drive the timer: "start a pomodoro on the billing bug", "what did I get done last week", "what did I note down during that session".

```sh
npx skills add arielbk/pmdr
```

The skill is pinned to the commit it was fetched from, so run `npx skills update pmdr-cli` after upgrading the CLI. A stale skill will confidently describe commands that no longer exist.

## Integrations

`pmdr status --json` is the whole integration surface. There is no daemon and no socket: a status bar, prompt or widget polls the command (or watches `~/.local/state/pmdr/state.json`) and renders from the payload. For tmux it is one line:

```tmux
set -g status-right '#(pmdr status)'
```

[INTEGRATIONS.md](INTEGRATIONS.md) covers the payload fields, the drift-free rendering rule, when to poll, and a fuller tmux setup.

## The menubar app from the CLI

The npm package ships the built menubar app, so one global install carries both:

```sh
pmdr app status           # installed? running? up to date?
pmdr app status --json    # the same, machine-readable
pmdr app install          # extract the bundled app to ~/Applications and launch it
pmdr app login --enable   # launch the app at login
pmdr app login --disable  # stop launching it at login
pmdr app uninstall        # remove the app and its launch-at-login item
```

`pmdr app login --enable` writes a `dev.pmdr.menubar` LaunchAgent to `~/Library/LaunchAgents`; the app's own Settings toggle goes through the same command. It takes effect at your next login.

If you skipped `pmdr setup`, the first time you run plain `pmdr` in an interactive terminal with the app missing or out of date, it offers to install it. Decline once and it never asks again. The offer never appears without a TTY or for `--json` invocations, so scripts and agents are never blocked by it.

Everything is per-user, so nothing needs `sudo`. `pmdr app install` is idempotent: it only replaces an older app, quits it first, and swaps the new one in atomically. These commands are macOS only.

## Contributing

[CONTRIBUTING.md](CONTRIBUTING.md) covers the repo layout, building the CLI and the menubar app, and cutting a release.

## License

MIT, see [LICENSE](apps/cli/LICENSE).
