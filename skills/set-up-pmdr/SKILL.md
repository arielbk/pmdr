---
name: set-up-pmdr
description: Sets pmdr up for how the user works — asks a few questions about their day, installs the pmdr agent skills that fit (watch-my-notes, plan-my-day, spot-my-patterns), and schedules them with whatever the agent offers. Use when the user says "set up pmdr for me", "configure pmdr", "what can my agent do with pmdr", or has just installed pmdr and wants agent help.
---

# set-up-pmdr

pmdr collects the user's stray thoughts, stamped with what they were focusing on. Agents decide what to do with them. This skill sets that up to fit the user's workflow. It is a short conversation, not a form.

## 1. Check pmdr

Run `pmdr --version`. If it's missing, tell the user to install it (`npm install -g @pmdr/cli`, then `pmdr setup`) and stop. Make sure the `pmdr-cli` skill is installed too: it's the command reference the other skills rely on.

## 2. Ask how they work

Ask in plain words, a few questions at a time. Skip anything you already know.

- **Background help.** "When you drop a note mid-focus, should I work on it in the background and bring it back on your next break?" → `watch-my-notes`. If yes: how to reach them (this chat, a message, a file they open), and how it should run. Offer following along first: you pick up each note as it lands and hand everything over when focus ends. Say plainly that this works only while your session is open. If you can only run on a schedule, or they want it to work with no session open, check on a schedule instead, and ask how often (default hourly) and their working hours.
- **Morning plan.** "Want a plan each morning built from yesterday's notes?" → `plan-my-day`. If yes: what time, and is there a calendar you can read.
- **Patterns.** "Want a weekly look at when you get interrupted and what to change?" → `spot-my-patterns`. If yes: which day.

Fewer is better. If they're unsure, start with one and add more later.

## 3. Install what they chose

From the pmdr repo, one skill at a time:

```sh
npx -y skills add arielbk/pmdr -g -s <skill-name> -y
```

Install only what they said yes to. This needs git. If it's missing, ask the user to install it first (on macOS, `xcode-select --install`).

## 4. Start it or schedule it

**`watch-my-notes`, following along:** start it now, in this session, as that skill describes. It needs `pmdr watch`, which older CLIs don't have: they exit with `Unknown command watch`. If so, offer to update (`npm install -g @pmdr/cli@latest`), and if it still isn't there, use the hourly check for now. Tell the user it stops when this session closes, and that saying "watch my notes" in a new one picks up where it left off.

**Everything else, on a schedule:** use whatever your agent offers for recurring work: a cron job, a scheduled task, a `/loop`, a background agent. Set up each chosen skill at the cadence the user picked.

The job has to run on this computer. An agent scheduled in the cloud can't see the `pmdr` command or its data, so don't use one here. Once a job is set up, run it once the way the schedule will and check that it worked. Tell the user that a run with nobody watching can stall on a permission prompt, and offer to allow the commands it needs ahead of time.

If your agent can't run anything on a schedule, say so and offer the manual version ("say 'plan my day' each morning").

## 5. Make it theirs

Tell the user the skills are plain text and they can change them, or ask you to write a new one. Anything built on `pmdr log --json` (notes and focus history) and `pmdr status --json` (focus or break, right now) works the same way.

Finish with a short summary: what's installed, when each runs (or that it runs while this session is open), and how to turn it off.
