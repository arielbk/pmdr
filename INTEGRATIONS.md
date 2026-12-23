# Integrating with pmdr

There are two ways in, and neither needs a daemon or a socket:

- **`pmdr status --json`** says what the timer is doing now. A status bar,
  prompt, or widget polls it (or watches the state file) and renders from the
  payload. Everything needed to draw a drift-free countdown is in it.
- **`pmdr watch --json`** prints a line when something happens: a note, the end
  of a focus block, the start of the next. Use it to react rather than to
  display. See [Following along](#following-along).

## Coding agents

This repo ships [agent skills](https://github.com/vercel-labs/skills). The one at
[`skills/pmdr-cli/`](skills/pmdr-cli/SKILL.md) teaches Claude Code (and any
other agent that reads `SKILL.md` files) to drive the timer for you — "start a
pomodoro on the billing bug", "what did I get done last week".

```sh
npx skills add arielbk/pmdr
```

`pmdr-cli` documents the non-interactive contract an agent needs and would
otherwise get wrong: `--json` on every read command, `--project NAME --detach` on
`start`, the inclusive date semantics of `pmdr log`, the `pmdr watch` stream, and
how to back-date a session someone started before they thought to time it.

`pmdr setup` offers to install it for you, along with
[`set-up-pmdr`](skills/set-up-pmdr/SKILL.md), when it finds Claude Code, Codex or
a `~/.agents` directory. For any other agent it prints the command above.

**Keep them in step with the CLI.** The skills are pinned to the commit they were
fetched from, so upgrading `@pmdr/cli` does not update them — and a stale
skill will confidently tell an agent about commands that no longer exist. After
a CLI upgrade:

```sh
npx skills update pmdr-cli set-up-pmdr
```

## tmux

`pmdr status` already prints a status-bar-ready one-liner, so the whole
integration is one line in `.tmux.conf`:

```tmux
set -g status-right '#(pmdr status)'
set -g status-interval 5
```

`status-interval` is how often tmux re-runs the command, in seconds; 5 keeps the
countdown within a second or so of true and keeps expired phases advancing
promptly. It is also your reaction time to your own actions: tmux caches the
command's output between ticks, so a pause or resume does not reach the status
bar until the next one. Dropping to 1 fixes that at the cost of a process per
second — but it does not make the countdown itself smoother, since tmux redraws
on its own schedule and the display is never finer-grained than
`status-interval`.

To keep a cheap interval and still react instantly, force the redraw yourself
when you act. `refresh-client -S` re-runs the `#()` command immediately,
whatever `status-interval` is set to:

```sh
pmdr() {
  command pmdr "$@"
  rc=$?
  tmux refresh-client -S 2>/dev/null
  return $rc
}
```

Put that in your shell rc. Keep the `return $rc` — `pmdr` exits non-zero to say
things (`status` on an idle timer, for one), and a wrapper that ends on the
`tmux` call reports that call's result instead, quietly breaking any script or
agent branching on it.

That wrapper only fires for actions you take **through the shell**. The menubar
app and the `pmdr serve` web page write `state.json` directly, so a pause from
either leaves the status bar waiting for the next tick as before. If that is how
you drive the timer, either accept the lag, drop `status-interval` to 1, or
watch the file and push the redraw from there — the same `fswatch` loop as
[When to poll](#when-to-poll), with `refresh-client -S` in place of the status
read:

```sh
fswatch -o ~/.local/state/pmdr/state.json | while read -r _; do
  tmux refresh-client -S 2>/dev/null
done
```

That covers every writer at once, which the wrapper cannot, at the cost of a
process to keep alive. The countdown keeps ticking on the slow interval,
where it costs nothing, and start, pause, resume, and stop land on the status
bar as soon as the command returns.

When the timer is idle the command prints `idle`; use the `--json` form below if
you would rather show nothing.

For your own format, go through `--json` and `jq`. Quoting this inline in
`.tmux.conf` is miserable, so put it in a script — `~/.config/tmux/pmdr.sh`:

```sh
#!/bin/sh
pmdr status --json | jq -r '
  if .state == "idle" then ""
  else
    (.remainingMs / 1000 | floor) as $s
    | "\(if .phase == "focus" then "🍅" else "☕" end) "
      + "\($s / 60 | floor):\("00" + ($s % 60 | tostring) | .[-2:])"
      + (if .state == "paused" then " ⏸" else "" end)
  end'
```

```tmux
set -g status-right '#(~/.config/tmux/pmdr.sh)'
```

Note the branch on `.state` — idle has no `phase` or `remainingMs` to read, and
`endsAt` is `null` while paused. Rendering from `remainingMs` is correct here
because tmux re-runs the command every `status-interval` seconds rather than
ticking a clock of its own; a consumer that does tick should use `endsAt` and
the render rule below.

## The payload

Running or paused:

```json
{
  "state": "running",
  "remainingMs": 1289413,
  "endsAt": 1754750041000,
  "duration": 1500000,
  "startedAt": 1754748541000,
  "phase": "focus",
  "completedFocusBlocks": 0,
  "todayFocusBlocks": 2,
  "longBreakEvery": 4,
  "project": "pmdr"
}
```

| Field                  | Meaning                                                                |
| ---------------------- | ---------------------------------------------------------------------- |
| `state`                | `"running"`, `"paused"`, or `"idle"`                                   |
| `remainingMs`          | Milliseconds left in this phase. Authoritative and frozen while paused |
| `endsAt`               | Epoch ms when this phase ends — `null` while paused                    |
| `duration`             | Nominal length of this phase in ms                                     |
| `startedAt`            | Epoch ms the phase started                                             |
| `phase`                | `"focus"` or `"break"`                                                 |
| `completedFocusBlocks` | Focus blocks completed in the current long-break cycle                 |
| `todayFocusBlocks`     | Focus blocks completed today                                           |
| `longBreakEvery`       | Focus blocks per long break                                            |
| `project`              | Assigned project, omitted when there is none                           |

When no session is running the payload is exactly:

```json
{ "state": "idle" }
```

No other keys — not even `endsAt`. Branch on `state` before reading anything
else.

`endsAt` is not something you can compute yourself. `startedAt + duration` is
wrong for any session that has been paused, because the pause time pushes the
end out; `endsAt` accounts for it.

## Rendering

```
running → display  endsAt - now
paused  → display  remainingMs   (frozen; endsAt is null)
idle    → display  nothing
```

That is the whole rule. Tick on your own clock against the absolute `endsAt`
and the displayed second can never drift, replay, or skip, however long ago you
last polled. Do not decrement `remainingMs` locally between polls — that is a
second clock, and the moment it disagrees with the payload the display jumps.
While paused, `remainingMs` is the frozen truth and there is nothing to tick.

If your consumer runs on a different machine than the CLI, its clock may be
skewed relative to pmdr's. Derive the offset from the payload once —
`(endsAt - remainingMs) - <the local time you received it>` — and render
against the corrected clock, which is both drift-free and skew-immune.

## When to poll

You only need a fresh payload when something you cannot predict has happened.
Two triggers cover everything:

1. **Local expiry.** You know the exact moment the phase ends — it is `endsAt`.
   Re-poll then to pick up the next phase. Between now and then, nothing about
   the countdown needs the CLI.
2. **`state.json` changed.** Every session lives in
   `~/.local/state/pmdr/state.json`. A start, pause, resume, stop, or project
   change rewrites it, and nothing else can change the timer.

A fixed low-frequency poll (say every 5 seconds, tmux's default
`status-interval` territory) is a fine stand-in for both, and it has a useful
side effect: pmdr advances an expired phase lazily, on read, so a polling
consumer also keeps focus→break transitions timely for everyone.

For near-instant reaction without a poll loop, watch the file — `fswatch` on
macOS, `inotifywait` on Linux — and run `pmdr status --json` on change:

```sh
fswatch -o ~/.local/state/pmdr/state.json | while read -r _; do
  pmdr status --json
done
```

That gets you push semantics with no daemon on either side.

## Following along

`pmdr watch --json` runs until you stop it and prints one JSON object per line:

```json
{"type":"focus","at":1797811200000,"project":"Proposal"}
{"type":"note","at":1797812112459,"text":"Call the dentist back","project":"Proposal","phase":"focus"}
{"type":"break","at":1797812700000,"project":"Proposal"}
{"type":"idle","at":1797813050000}
```

| `type`  | Sent when                                                                  | Other fields               |
| ------- | -------------------------------------------------------------------------- | -------------------------- |
| `note`  | A note is saved                                                            | `text`, `project`, `phase` |
| `focus` | A focus block starts                                                       | `project`                  |
| `break` | A focus block runs out, even if the break timer is never started           | `project`                  |
| `idle`  | Focus is stopped early, or a break ends, is stopped, or waits over an hour | none                       |

- `at` is epoch ms for when it happened, which can be earlier than when the line
  is printed (after the computer wakes, for example). Lines normally arrive
  within a second.
- Every field listed for a type is always there. On a note, `project` and
  `phase` are `""` when no timer was running; on a `focus` or `break`, a session
  without a project says `"(unassigned)"`. Ignore types and fields you don't
  know, since more may be added.
- **The first timer line is the current state**, so you know where you are
  joining: a `focus`, `break` or `idle` dated from when it began (`idle` is dated
  from when you started watching). Lines after it are changes.
- Each focus block that runs out gets one `break`. Starting the break timer does
  not send another. Pausing and resuming send nothing: a paused focus block is
  still a focus block.
- `--since <time>` first replays the notes saved after that time, then prints the
  current state and carries on live. Pass the `at` of the last note you handled
  and a restart misses none. It takes epoch ms, `YYYY-MM-DD`, or
  `YYYY-MM-DDTHH:MM`, local unless it has an offset. Only notes are replayed.
- A bad `--since` exits 1 with the reason on stderr and nothing on stdout. Ctrl+C
  exits 0. If the reader goes away, `watch` exits 0 the next time it has a line
  to print.

Without `--json` the lines are for reading, and their format may change.

`watch` only reads. It never advances the timer or logs a session, so it is safe
to run as many as you like alongside the menubar app.

## No daemon, deliberately

pmdr will not grow a background process, a socket, an event bus, or exec hooks
to serve integrations. The files plus commands that read them are enough:
`endsAt` makes the countdown predictable without a push channel, and
`pmdr watch` covers the moments that aren't. `watch` is an ordinary command that
lives as long as whatever started it, and nothing depends on it running. A daemon would add a lifecycle to
supervise, a second source of truth to keep in sync, and a failure mode where
your status bar is stale because something crashed hours ago. This is settled —
integrations should build on the two commands above.
