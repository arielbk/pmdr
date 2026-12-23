---
name: watch-my-notes
description: Background watcher for pmdr notes. Follows notes as the user drops them (or checks on a schedule), prepares what it can for each (looks things up, checks the calendar, drafts replies), holds the results, and hands them over as one batch only when the user is on a break or not focusing. Use when running as a scheduled/background job for pmdr, when the user says "watch my notes", "work on my notes in the background", or asks what's been prepared from their notes.
---

# watch-my-notes

The user drops stray thoughts into pmdr (`pmdr note "call the dentist"`) so they can get back to focus. Your job is to pick those notes up in the background, do the legwork, and bring the results back **in one batch, when the user is not focusing**. The point is fewer interruptions, not more: never pull the user out of a focus block, and never send them a message per note.

Needs the `pmdr` CLI. See the `pmdr-cli` skill for the full command reference.

## Two ways to run

- **Follow along** (preferred). Keep `pmdr watch --json` running in the background and act on each line as it arrives. It costs nothing while it's quiet, and catches even a five-minute break. It works only while your session is open.
- **On a schedule.** For agents that can only run now and then, or when the user wants this without a session open.

Follow along if you can run a command in the background and be woken by its output. If `pmdr watch` exits with `Unknown command watch`, the CLI is too old: tell the user once that `npm install -g @pmdr/cli@latest` may add it, and use the schedule until then. Run one way or the other, not both, or notes get prepared twice.

## Your own state

pmdr only collects notes. It does not track what you have handled, and notes have no id. Keep your own small file, outside pmdr's state directory (never write to `~/.local/state/pmdr/`). A good default is `~/.local/share/pmdr-agent/watch-my-notes.json`:

```jsonc
{
  "lastSeenAt": 1785917700000,        // `at` of the newest note you've processed
  "held": [                           // prepared, not yet delivered
    { "noteAt": 1785917700000, "note": "call the dentist", "prepared": "Open 8–4 today, 555-0102. Free slot in your calendar 14:30." }
  ]
}
```

If the file is missing, this is the first run: start from today's notes only, not the whole history.

## Following along

Start it in the background, from where you left off (`lastSeenAt`, or today's `YYYY-MM-DD` on the first run):

```sh
pmdr watch --json --since <lastSeenAt>
```

It prints one JSON object per line: first any notes you missed, then what the timer is doing now, then each thing as it happens.

- **`note`** → wait about a minute, so a burst of notes becomes one piece of work. Then prepare them (step 2 below) and hold them. Don't message the user. If the user is on a break or not focusing, deliver once they're ready.
- **`break`** or **`idle`** → the user is free. Don't wait out the minute: give any notes still waiting a quick look, hold them as they are if they need longer, then go to steps 3 and 4 and hand everything over as one batch. `break` comes as soon as focus ends, whether or not they start the break timer.
- **`focus`** → they're focusing again. Hold everything until the next `break` or `idle`.

If the stream stops, start it again the same way. Nothing is lost, because `--since` picks up after the last note you handled.

## On a schedule

This skill does not schedule itself. Use whatever your agent offers for recurring work (a cron job, a scheduled task, a `/loop`, a background agent), set to run about every hour during the user's working day. The user picks the cadence during setup (see the `set-up-pmdr` skill). Each run is one pass of the four steps below and then exits.

## The steps

1. **Read new notes.** (Following along, the stream has already given you these.) Run `pmdr log --from <date of lastSeenAt> --json` (local `YYYY-MM-DD`; today if first run). Collect every `days[].notes[]` entry with `at > lastSeenAt`. Each note has `text`, `at` (epoch ms), `project`, and `phase` (`"focus"`, `"break"`, or `""` when no timer was running).
2. **Prepare what you can.** For each new note, do the useful groundwork your tools allow: look something up, check the calendar for a slot, draft the reply or the email, gather the link. Write the result into `held`. Then advance `lastSeenAt`.
   - **Prepare, don't act.** Do not send messages, book things, buy things or change anything outside your own files. Drafts and findings only; the user decides.
   - If a note needs nothing from you or you can't help ("buy milk", a feeling, a reminder to self), hold it as-is so it still shows up in the batch.
   - Keep each prepared item short: what you found or drafted, and the one decision left for the user.
3. **Check whether the user is free.** Run `pmdr status --json`.
   - `state` is `running` or `paused` with `phase: "focus"` → **hold everything**. Stop here, until the next `break` or `idle` line, or the next run.
   - `phase: "break"`, or `state: "idle"` → the user is not focusing. Deliver.
   - If `endsAt` says the break ends in under two minutes, hold until the next break rather than rushing it.
4. **Deliver one batch.** Hand over everything in `held` as a single message, oldest first, through whatever channel your agent uses to reach the user. Then clear `held`. If `held` is empty, say nothing.

## The batch

Write it so it can be skimmed in a break:

```
While you were focusing (3 notes):

• call the dentist (10:15, Work) — Open 8–4 today, 555-0102. You're free at 14:30.
• reply to Sam about Thursday (11:02, Work) — Draft ready: "Thursday works, 3pm?" Send it?
• buy milk (11:40) — nothing to prepare.
```

Lead with the count, keep one line per note where possible, and end each item with the one thing the user needs to decide, if any.
