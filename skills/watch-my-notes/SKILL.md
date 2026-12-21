---
name: watch-my-notes
description: Background watcher for pmdr notes. On a schedule, reads the notes the user dropped since the last check, prepares what it can for each (looks things up, checks the calendar, drafts replies), holds the results, and hands them over as one batch only when the user is on a break or not focusing. Use when running as a scheduled/background job for pmdr, when the user says "watch my notes", "work on my notes in the background", or asks what's been prepared from their notes.
---

# watch-my-notes

The user drops stray thoughts into pmdr (`pmdr note "call the dentist"`) so they can get back to focus. Your job is to pick those notes up in the background, do the legwork, and bring the results back **in one batch, when the user is not focusing**. The point is fewer interruptions, not more: never pull the user out of a focus block, and never send them a message per note.

Needs the `pmdr` CLI. See the `pmdr-cli` skill for the full command reference.

## Running on a schedule

This skill does not schedule itself. Use whatever your agent offers for recurring work (a cron job, a scheduled task, a `/loop`, a background agent), set to run about every hour during the user's working day. The user picks the cadence during setup (see the `set-up-pmdr` skill). Each run is one pass of the loop below and then exits.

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

## Each run

1. **Read new notes.** Run `pmdr log --from <date of lastSeenAt> --json` (local `YYYY-MM-DD`; today if first run). Collect every `days[].notes[]` entry with `at > lastSeenAt`. Each note has `text`, `at` (epoch ms), `project`, and `phase` (`"focus"`, `"break"`, or `""` when no timer was running).
2. **Prepare what you can.** For each new note, do the useful groundwork your tools allow: look something up, check the calendar for a slot, draft the reply or the email, gather the link. Write the result into `held`. Then advance `lastSeenAt`.
   - **Prepare, don't act.** Do not send messages, book things, buy things or change anything outside your own files. Drafts and findings only; the user decides.
   - If a note needs nothing from you or you can't help ("buy milk", a feeling, a reminder to self), hold it as-is so it still shows up in the batch.
   - Keep each prepared item short: what you found or drafted, and the one decision left for the user.
3. **Check whether the user is free.** Run `pmdr status --json`.
   - `state` is `running` or `paused` with `phase: "focus"` → **hold everything**. Stop here; the next run will check again.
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
