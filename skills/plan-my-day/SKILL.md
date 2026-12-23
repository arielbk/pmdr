---
name: plan-my-day
description: Turns the user's recent pmdr notes and focus history into a plan for today — what to do, in what order, sized in pomodoros. Use when the user says "plan my day", "what should I do today", "turn yesterday's notes into a plan", or as a scheduled morning job for pmdr.
---

# plan-my-day

The user drops stray thoughts into pmdr throughout the day. In the morning, turn those notes into a short, realistic plan for today.

Needs the `pmdr` CLI. See the `pmdr-cli` skill for the full command reference.

## Gather

1. **Notes since the last working day.** "Yesterday" means the last day with activity, so Monday looks back to Friday. Run `pmdr log --from <that date> --json` and take every `days[].notes[]` entry. Say which range you used ("notes from Fri 2026-08-07 to now").
2. **What already happened.** In the same payload, `groups` shows the focus blocks completed per project. A note dropped during a focus block on a project (`phase: "focus"`, `project`) usually belongs to that project.
3. **Capacity.** `pmdr status --json` gives `todayFocusBlocks` (already done today). A realistic day is usually 6–10 pomodoros. If the user's history shows a typical number, use that instead.
4. **Calendar, if you have it.** Meetings take capacity. Leave them out of the plan if you can't see a calendar, and say so.
5. **If `watch-my-notes` is running**, some notes may already have prepared work held in `~/.local/share/pmdr-agent/watch-my-notes.json`. Use it rather than redoing it.

## Plan

- **Sort the notes.** Things to do today, things to schedule later, things to drop or just acknowledge. Many notes are not tasks ("felt scattered after lunch"); don't turn them into chores.
- **Size the tasks.** Give each task an estimate in pomodoros (25 min each). Small errands (a call, a reply) go together in one "errands" block rather than each taking a pomodoro.
- **Order it.** Deep project work in the user's best focus hours (morning, unless their history says otherwise), errands batched into breaks or one block, meetings as fixed points.
- **Fit capacity.** If it doesn't fit, say what got cut and why. Don't pack the day.

## Output

Short and scannable:

```
Today — 7 pomodoros planned, 2 meetings

Morning
  1. pmdr: finish skill docs ×3
  2. Errands block ×1 — call dentist, reply to Sam, renew parking

Afternoon (after 14:00 standup)
  3. Site: hero demo fixes ×2
  4. Review PR #41 ×1

Later this week: book flights (noted Tue), ask Ana about the budget
Dropped: "look into that font" — say if you want it back
```

Don't start timers unless the user asks. If they do, use `pmdr start --project "<name>" --no-interactive --detach`.
