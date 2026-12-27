<img src="design/brand/pmdr-app-icon.svg" width="72" alt="pmdr app icon: an amber countdown arc on a dark tile">

# pmdr

**Let it go. It's kept.** · [pmdr.app](https://pmdr.app)

A thought shows up while you work: a todo, an idea, a reply you owe someone. Press a shortcut, type it, hit Return, and you're back to what you were doing. pmdr stamps the note with the minute, the session, the project and the phase, and holds on to it. Around that sits a focus timer, so there's always a session for the note to belong to.

pmdr never sorts your notes, reminds you about them, or asks you to file them. That's your agent's job. At the end of the day it reads everything you captured as clean JSON, each note pinned to the moment it happened, and can turn it into todos, follow-ups or a summary of what got done.

<p>
  <img src="design/screenshots/hero.png" width="820" alt="The pmdr capture panel mid-focus with a note being typed, the floating timer counting down, and the same note as JSON from pmdr log --json">
</p>

## How it works

1. **Pick one thing.** Start a session from the menubar, a hotkey or `pmdr start`. 25 quiet minutes on just that, then a short break.
2. **Get it out of your head.** Something comes up. <kbd>⌥⇧Space</kbd>, type, <kbd>Return</kbd>. No fields, no tags, no prompts. The panel closes and you're back in focus.
3. **Hand it to your agent.** Your agent reads the day with `pmdr log --json`. pmdr collects; what happens to the notes is up to whatever you plug in.

Terminal and menubar share one session, so you can start it in a shell, pause it with a hotkey, and glance at it in the menubar.

## Install

```sh
npm install -g @pmdr/cli
pmdr setup
```

`pmdr setup` installs the macOS menubar app, offers to launch it at login, and adds the [agent skills](#for-agents) if you have a coding agent on the machine. Every setting has a sensible default, so setup has no questions about durations or goals.

pmdr is free and MIT-licensed.

**Requirements:** Node 20.12+. The menubar app needs macOS 14 or later. Installing the agent skills needs git (on macOS, `xcode-select --install`), and the installer asks for Node 22.20+.

## For agents

pmdr is built to be driven by coding agents as much as by people. Every command is scriptable, the commands that report something take `--json`, and nothing waits on a TTY.

This repo ships [agent skills](skills) for Claude Code, and any other agent that reads `SKILL.md` files:

```sh
npx skills add arielbk/pmdr
```

- [`pmdr-cli`](skills/pmdr-cli/SKILL.md) teaches your agent to use pmdr.
- [`set-up-pmdr`](skills/set-up-pmdr/SKILL.md) asks how you work, then adds and schedules the ones below that fit.
- [`watch-my-notes`](skills/watch-my-notes/SKILL.md) gets what it can ready while you focus, and holds it until your break.
- [`plan-my-day`](skills/plan-my-day/SKILL.md) turns your recent notes into a plan for today.
- [`spot-my-patterns`](skills/spot-my-patterns/SKILL.md) reads weeks of notes and suggests what to change.

`pmdr setup` installs the first two. Say "set up pmdr for me" and your agent takes it from there.

You can also ask things like "start a pomodoro on the billing bug" or "what did I get done last week".

The more useful part is what happens to your notes afterwards. A few things an agent can do with a day of them:

- **Draft it.** "Email Sam the staging creds" becomes a reply, ready to send.
- **File it.** "Let teammates see when I'm in focus" goes to your ideas list.
- **Do it.** "Book the car service for Friday" ends up booked and on your calendar.
- **Notice patterns.** Over a few weeks of `pmdr log --json`, an agent can see that your mornings hold and your afternoons get split by whatever came up, and plan around it.

Each note in `pmdr log --json` carries what an agent needs to make sense of it:

```json
{ "text": "Ask Dana when the release is cut", "at": 1797689100000,
  "project": "api", "phase": "focus", "sessionId": "2bfbbfee-…" }
```

Two ways to plug in:

- **End of day.** `pmdr log --json --from 2026-12-19` returns every session and note in the range (inclusive, `YYYY-MM-DD`).
- **As it happens.** `pmdr watch --json` prints a line for each note as it lands, and one when your break begins, so a background agent can get things ready while you focus and hand them over when you stop.

The skills are pinned to the commit they were fetched from, so run `npx skills update pmdr-cli set-up-pmdr` after upgrading the CLI. A stale skill will confidently describe commands that no longer exist.

## The menubar app

The app lives in the menubar only, with no Dock icon. The menubar shows a ring that empties as the phase runs down, and the time left.

<p>
  <img src="design/screenshots/popover.png" width="260" alt="The pmdr menubar popover mid-focus: a dial counting down, the project name, and Pause and Stop buttons">
</p>

- **Popover.** Click the menubar item to see the dial, pick a project, and start, pause or stop. The dots at the top track your progress towards the long break.
- **Capture panel.** Summon it from anywhere, type whatever is on your mind, press Return. Today's notes are listed underneath.
- **Floating timer.** A small dial that stays above your windows. Hover over it for the countdown and controls; right-click to hide it.
- **Projects.** Rename projects, give them a colour, and archive the ones you're done with.
- **Insights.** Focus time per week, stacked by project, over 4 weeks, 12 weeks or 6 months.
- **Settings.** Durations, the cycle until the long break, sounds, automatic breaks, launch at login, and the shortcuts below.

| Shortcut | Does                                                         |
| -------- | ------------------------------------------------------------ |
| ⌥⇧Space  | Open or close the capture panel                              |
| ⌥⇧↩      | Start, pause or resume (opens the popover to pick a project) |
| ⌥⇧P      | Show or hide the floating timer                              |

All three can be changed in Settings.

<p>
  <img src="design/screenshots/insights.png" width="640" alt="The Insights window: weekly focus hours stacked by project, with a trend row per project">
</p>

## The CLI

```sh
pmdr                # set up, attach to the running session, or start one
pmdr start          # start a focus session (--project NAME)
pmdr note "..."     # capture a timestamped note against the current session
pmdr status         # current session, human-readable
pmdr status --json  # current session, for scripts, the menubar and agents
pmdr pause
pmdr resume
pmdr stop
pmdr today          # today's sessions
pmdr log            # sessions and notes over a date range (--from/--to, inclusive)
pmdr project ...    # add, rename, colour and archive projects
pmdr config ...     # durations, daily goal, sounds
pmdr watch          # stream notes and breaks as they happen (--json, --since)
pmdr serve          # serve a read-only status page on your local network
pmdr app ...        # install, update or remove the menubar app
pmdr update         # update pmdr and the menubar app
pmdr update-check   # is there a newer version? (--json)
```

Open as many terminals as you like. They all read and write the same session, and so does the menubar app.

Bare `pmdr` does the most useful of three things:

| Situation                              | What `pmdr` does                         |
| -------------------------------------- | ---------------------------------------- |
| Nothing set up yet, on a terminal      | Runs `pmdr setup`                        |
| A session is already running or paused | Attaches to it and renders the countdown |
| Anything else                          | Starts a pomodoro, like `pmdr start`     |

"Set up" means any of a completed `pmdr setup`, a `config.json`, a project, or a session you have run before, so an upgrade never drops an existing install back into onboarding.

Every command is safe to script. Without a TTY, `pmdr` and `pmdr start` start the session, print one line pointing at `pmdr status --json`, and exit instead of holding the pipe open. `pmdr setup` is the only command that needs an interactive terminal; without one it prints the non-interactive equivalents (`pmdr app install`, `pmdr app login --enable`, `npx -y skills add arielbk/pmdr -g -s pmdr-cli set-up-pmdr -y`).

`pmdr serve` listens on port `7777` by default (`--port` to change it). Open `http://<machine-name>.local:<port>` from another device on the same network to see the live status.

## What pmdr sends

Your notes, projects and sessions stay on your machine. pmdr contacts a server for one thing: once a day it asks `pmdr.app` whether there is a newer version. That request is counted, which is how we know roughly how many people use pmdr. This is all of it:

```json
{ "version": "0.7.0", "os": "darwin", "from": "app", "firstThisWeek": true, "firstThisMonth": false }
```

- **No install ID.** Your machine works out whether this is its first check of the week or month, so active installs can be counted without telling one from another. The IP address isn't stored or passed on.
- **You're told first.** The first command you run in a terminal says that checks happen, and nothing is sent before that.
- **Scripts and agents don't trigger it.** Only commands you type in a terminal and the menubar app do. A script that wants to know can run `pmdr update-check --json`.
- **Turn it off** with `pmdr config set updateCheck off`, in the app under Settings → General, or by setting `DO_NOT_TRACK=1`. Then pmdr never contacts the server.

The code is [`update-check.ts`](apps/cli/src/update-check.ts) on your side and [`version.js`](apps/site/worker/version.js) on ours, which passes the count to PostHog in the EU. Commands that fetch something you asked for, like `pmdr setup` adding the agent skills, use the network too.

## Integrations

Status displays read `pmdr status --json`: a status bar, prompt or widget polls the command (or watches `~/.local/state/pmdr/state.json`) and renders from the payload. Agents and scripts that want to know when something happens follow `pmdr watch --json`. There is no daemon and no socket. For tmux it is one line:

```tmux
set -g status-right '#(pmdr status)'
```

[INTEGRATIONS.md](INTEGRATIONS.md) covers the payload fields, the drift-free rendering rule, when to poll, the `pmdr watch` stream, and a fuller tmux setup.

## Managing the menubar app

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

### Upgrading

```sh
pmdr update
npx skills update pmdr-cli set-up-pmdr
```

`pmdr update` updates the CLI with whatever installed it (npm, pnpm or bun), then the menubar app if you have it, reopening it if it was running. The app's **Update** button does the same. If pmdr was installed another way, it changes nothing and prints the command to run.

On 0.8.0 or earlier there is no `pmdr update` yet, so do the two halves yourself this once:

```sh
npm install -g @pmdr/cli@latest
pmdr app install
```

Coming from `@arielbk/pmdr` (0.4.0 and earlier)? The package moved. Swap it once; your state in `~/.local/state/pmdr/` stays where it is:

```sh
npm uninstall -g @arielbk/pmdr && npm install -g @pmdr/cli
```

## Where this is going

pmdr's job stays the same: collect, never get in the way, and be easy to plug into. What's being explored next:

- **A day view.** The day's sessions on a timeline with each note pinned where it happened.
- **Agent access over MCP**, for agents that don't shell out.
- **macOS Focus**, so a pmdr session can quiet your notifications.
- **An iPhone companion** for capturing away from the desk.
- **Shareable focus status.** Let teammates see that you're heads-down. Presence only, never notes.

## Contributing

[CONTRIBUTING.md](CONTRIBUTING.md) covers the repo layout, building the CLI and the menubar app, and cutting a release.

## License

MIT, see [LICENSE](apps/cli/LICENSE).
