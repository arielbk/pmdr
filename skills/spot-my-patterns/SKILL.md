---
name: spot-my-patterns
description: Reads weeks of pmdr history — notes stamped with time and what they interrupted, focus blocks, abandoned timers — to find patterns in how the user works (split afternoons, a meeting that wrecks the next hour, a project that always gets interrupted) and suggests concrete schedule changes. Use when the user asks "what are my patterns", "when do I get interrupted", "how can I focus better", "review my week/month", or as a weekly scheduled job for pmdr.
---

# spot-my-patterns

Each pmdr note is stamped with **when** it happened and **what it interrupted** (the project and phase). Over weeks, that shows how the user's time actually goes. Your job is to find a few real patterns and suggest changes they can try. Notes are about the user's time and attention, not a to-do list.

Needs the `pmdr` CLI. See the `pmdr-cli` skill for the full command reference.

## Gather

1. **Window.** Default to the last 4 weeks. Resolve the dates yourself and state them ("2026-07-13 to 2026-08-09"). Run `pmdr log --from <start> --to <end> --json`.
2. **Interruptions.** Read `~/.local/state/pmdr/events.jsonl` (read only) for `stop` (abandoned blocks) and `pause`/`resume` within blocks. See `EVENT-LOG.md` in the `pmdr-cli` skill for how to join events to completions.
3. **Enough data?** With fewer than about 10 working days or 30 focus blocks, say patterns may not be reliable yet, report what you see, and suggest checking back later.

## Look for

- **Interruption hot spots.** Notes with `phase: "focus"` are thoughts that broke into a focus block. Group them by hour of day and weekday. Clusters are the finding ("most interruptions land 14:00–16:00").
- **Split afternoons or mornings.** Short runs of focus blocks with gaps between them, compared to long unbroken runs at other times.
- **Fragile projects.** Projects with many abandoned blocks, many pauses, or many focus-phase notes per completed block.
- **Recurring themes.** The same kind of note coming back (email, Slack, a person's name, "hungry"). These point at something to batch or schedule.
- **Best hours.** When the most blocks finish without a pause or a note.
- **Breaks.** Notes in `phase: "break"` are fine. Skipped breaks (focus blocks back to back with notes piling up) are worth a mention.

Only report a pattern when the data shows it clearly. Give the numbers behind each one.

## Output

Three to five findings, each with one suggestion the user can try for a week:

```
Your last 4 weeks (2026-07-13 to 2026-08-09) — 74 focus blocks, 61 notes

1. Afternoons are split. After 14:00 you average 1.3 blocks in a row, against 3.1 in the morning.
   Most afternoon notes are about Slack (14 of 22).
   → Try: check Slack once at 14:00 on a break, then start a block with notifications off.

2. Thursday is your best day: 9 blocks on average, almost no abandoned blocks.
   → Try: keep Thursdays clear of meetings for the hardest project.
```

Don't lecture and don't grade the user. Suggest; they decide.
