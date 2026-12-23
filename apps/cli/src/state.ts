import {
  readFileSync,
  writeFileSync,
  unlinkSync,
  mkdirSync,
  appendFileSync,
  renameSync,
  openSync,
  closeSync,
  statSync,
} from "node:fs";
import { homedir, tmpdir } from "node:os";
import { join } from "node:path";
import { randomBytes } from "node:crypto";
import { createConfigModule } from "./config.js";

export interface StateRecord {
  startedAt: number;
  durationMs: number;
  pausedAt: number | null;
  accumulatedPauseMs: number;
  project?: string;
  phase?: "focus" | "break";
  completedFocusBlocks?: number;
  id?: string;
}

/** A pending (born-paused) break left untouched longer than this is treated as abandoned. */
export const STALE_BREAK_THRESHOLD_MS = 60 * 60 * 1000; // 1 hour

/** An advance takes milliseconds, so a lock older than this was left by a crash. */
const ADVANCE_LOCK_STALE_MS = 2_000;

function sleepSync(ms: number): void {
  Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, ms);
}

type ConfigReader = Pick<
  ReturnType<typeof createConfigModule>,
  "readEffectiveConfig"
>;

function computeBreakDurationMs(
  todayFocusCount: number,
  config: ConfigReader,
): number {
  const effective = config.readEffectiveConfig();
  return todayFocusCount % effective.longBreakEvery === 0
    ? effective.longBreakMinutes * 60_000
    : effective.shortBreakMinutes * 60_000;
}

function isSameDay(tsA: number, tsB: number): boolean {
  const a = new Date(tsA);
  const b = new Date(tsB);
  return (
    a.getFullYear() === b.getFullYear() &&
    a.getMonth() === b.getMonth() &&
    a.getDate() === b.getDate()
  );
}

export type DerivedKind = "idle" | "running" | "paused" | "expired";

export interface DerivedState {
  kind: DerivedKind;
  remainingMs: number;
  /**
   * Absolute epoch ms at which the current phase ends — the value a consumer
   * counts down against on its own clock. `null` while paused (there is no
   * end moment until the timer resumes) and when idle/expired.
   */
  endsAt: number | null;
}

export interface CompletionRecord {
  completedAt: number;
  durationMs: number;
  project?: string;
  id?: string;
}

export type CompletionWrite = {
  completedAt: number;
  durationMs: number;
  project: string;
  id?: string;
};

export type EventType = "start" | "stop" | "pause" | "resume";

export interface EventRecord {
  type: EventType;
  at: number;
  id: string;
  project?: string;
}

export interface NoteRecord {
  text: string;
  at: number;
  /** Stamped from the live session at capture; empty string when idle. */
  sessionId: string;
  project: string;
  phase: string;
}

export function deriveState({
  file,
  now,
}: {
  file: StateRecord | null;
  now: number;
}): DerivedState {
  if (!file) return { kind: "idle", remainingMs: 0, endsAt: null };

  const nominalEndMs = file.startedAt + file.durationMs + file.accumulatedPauseMs;

  if (file.pausedAt !== null) {
    const remainingMs = Math.max(0, nominalEndMs - file.pausedAt);
    return { kind: "paused", remainingMs, endsAt: null };
  }

  const remainingMs = nominalEndMs - now;
  if (remainingMs <= 0) return { kind: "expired", remainingMs: 0, endsAt: null };
  return { kind: "running", remainingMs, endsAt: nominalEndMs };
}

export function createStateModule(
  stateDir: string,
  options: { config?: ConfigReader } = {},
) {
  const stateFile = join(stateDir, "state.json");
  const completionsFile = join(stateDir, "completions.jsonl");
  const eventsFile = join(stateDir, "events.jsonl");
  const notesFile = join(stateDir, "notes.jsonl");
  const advanceLockFile = join(stateDir, "advance.lock");
  const config = options.config ?? createConfigModule();

  function appendEvent(event: EventRecord): void {
    mkdirSync(stateDir, { recursive: true });
    const row: EventRecord = {
      type: event.type,
      at: event.at,
      id: event.id,
      ...(event.project !== undefined ? { project: event.project } : {}),
    };
    appendFileSync(eventsFile, JSON.stringify(row) + "\n", "utf8");
  }

  function readEvents(): EventRecord[] {
    try {
      const raw = readFileSync(eventsFile, "utf8");
      return raw
        .trim()
        .split("\n")
        .filter(Boolean)
        .map((line) => JSON.parse(line) as EventRecord);
    } catch {
      return [];
    }
  }

  function appendNote(note: NoteRecord): void {
    mkdirSync(stateDir, { recursive: true });
    appendFileSync(notesFile, JSON.stringify(note) + "\n", "utf8");
  }

  function readNotes(): NoteRecord[] {
    try {
      const raw = readFileSync(notesFile, "utf8");
      return raw
        .trim()
        .split("\n")
        .filter(Boolean)
        .map((line) => JSON.parse(line) as NoteRecord);
    } catch {
      return [];
    }
  }

  function readState(): StateRecord | null {
    try {
      const raw = readFileSync(stateFile, "utf8");
      return JSON.parse(raw) as StateRecord;
    } catch {
      return null;
    }
  }

  function writeState(s: StateRecord): void {
    mkdirSync(stateDir, { recursive: true });
    // Atomic write: write to temp file then rename to avoid partial reads
    const tmp = join(
      tmpdir(),
      `pmdr-state-${randomBytes(6).toString("hex")}.json`,
    );
    writeFileSync(tmp, JSON.stringify(s), "utf8");
    renameSync(tmp, stateFile);
  }

  function clearState(): void {
    try {
      unlinkSync(stateFile);
    } catch {
      // already clear — not an error
    }
  }

  function readCompletions(): CompletionRecord[] {
    try {
      const raw = readFileSync(completionsFile, "utf8");
      return raw
        .trim()
        .split("\n")
        .filter(Boolean)
        .map((line) => JSON.parse(line) as CompletionRecord);
    } catch {
      return [];
    }
  }

  function appendCompletion(record: CompletionWrite): void {
    mkdirSync(stateDir, { recursive: true });
    const line = JSON.stringify(record) + "\n";
    appendFileSync(completionsFile, line, "utf8");
  }

  function countTodayFocusBlocks(now: number): number {
    const completions = readCompletions();
    return completions.filter((c) => isSameDay(c.completedAt, now)).length;
  }

  function finalizeIfExpired(now: number): void {
    const file = readState();
    if (!file) return;

    const derived = deriveState({ file, now });
    if (derived.kind !== "expired") return;

    const completedAt =
      file.startedAt + file.durationMs + file.accumulatedPauseMs;
    appendCompletion({
      completedAt,
      durationMs: file.durationMs,
      project: file.project ?? "(unassigned)",
      ...(file.id ? { id: file.id } : {}),
    });
    clearState();
  }

  function needsAdvance(now: number): boolean {
    const file = readState();
    if (!file) return false;
    const staleBreak =
      file.phase === "break" &&
      file.pausedAt !== null &&
      now - file.pausedAt > STALE_BREAK_THRESHOLD_MS;
    return staleBreak || deriveState({ file, now }).kind === "expired";
  }

  /**
   * Run `fn` while holding the advance lock. Several processes (the menubar app,
   * a status bar, an agent) notice an expired timer at the same moment, and
   * without this each of them could log the same completion.
   */
  function withAdvanceLock(fn: () => void): void {
    while (true) {
      try {
        closeSync(openSync(advanceLockFile, "wx"));
        break;
      } catch (e) {
        const code = (e as NodeJS.ErrnoException).code ?? "";
        // Can't write here, as in an agent's sandbox. Go on without the lock:
        // clearing a finished break quietly does nothing, and status still reads.
        if (["EACCES", "EPERM", "EROFS"].includes(code)) return fn();
        if (code !== "EEXIST") throw e;
      }
      try {
        const age = Math.abs(Date.now() - statSync(advanceLockFile).mtimeMs);
        if (age > ADVANCE_LOCK_STALE_MS) {
          unlinkSync(advanceLockFile);
          continue;
        }
      } catch (e) {
        if ((e as NodeJS.ErrnoException).code !== "ENOENT") throw e;
        continue; // released in the meantime
      }
      sleepSync(5);
    }
    try {
      fn();
    } finally {
      try {
        unlinkSync(advanceLockFile);
      } catch {
        // already gone
      }
    }
  }

  function advancePhaseIfExpired(now: number): void {
    // The usual case has nothing to do, and takes no lock.
    if (!needsAdvance(now)) return;
    withAdvanceLock(() => advancePhase(now));
  }

  function advancePhase(now: number): void {
    while (true) {
      const file = readState();
      if (!file) return;

      // Stale-break expiry: a pending (born-paused) break whose pausedAt is more
      // than one hour old is treated as abandoned → expire to idle silently.
      if (
        file.phase === "break" &&
        file.pausedAt !== null &&
        now - file.pausedAt > STALE_BREAK_THRESHOLD_MS
      ) {
        clearState();
        return;
      }

      const derived = deriveState({ file, now });
      if (derived.kind !== "expired") return;

      const completedAt = file.startedAt + file.durationMs + file.accumulatedPauseMs;
      const phase = file.phase ?? "focus";
      const completedFocusBlocks = file.completedFocusBlocks ?? 0;

      if (phase === "focus") {
        // Already logged if a previous advance was cut short before writing the break.
        const alreadyLogged =
          file.id !== undefined && readCompletions().some((c) => c.id === file.id);
        if (!alreadyLogged) {
          appendCompletion({
            completedAt,
            durationMs: file.durationMs,
            project: file.project ?? "(unassigned)",
            ...(file.id ? { id: file.id } : {}),
          });
        }
        // Key off today's total completion count (now includes this new entry)
        // rather than the state-file counter which resets on every fresh start.
        const todayCount = countTodayFocusBlocks(completedAt);
        const newCompletedFocusBlocks = completedFocusBlocks + 1;
        // Break is born paused at the focus completion moment: it waits at full
        // duration until the user explicitly starts (resumes) it. A paused phase
        // never derives as "expired", so the loop below terminates without
        // advancing the pending break.
        writeState({
          startedAt: completedAt,
          durationMs: computeBreakDurationMs(todayCount, config),
          pausedAt: completedAt,
          accumulatedPauseMs: 0,
          project: file.project,
          phase: "break",
          completedFocusBlocks: newCompletedFocusBlocks,
          ...(file.id ? { id: file.id } : {}),
        });
        // loop re-reads: the pending break derives as "paused", so we return
      } else {
        // break expired → return to idle, no completion logged
        clearState();
        return;
      }
    }
  }

  function rewriteCompletionProject(oldName: string, newName: string): void {
    const completions = readCompletions();
    const oldNorm = oldName.trim().toLowerCase();
    const newTrimmed = newName.trim();
    const updated = completions.map((c) => {
      if ((c.project ?? "").toLowerCase() === oldNorm) {
        return { ...c, project: newTrimmed };
      }
      return c;
    });
    mkdirSync(stateDir, { recursive: true });
    const tmp = join(
      tmpdir(),
      `pmdr-completions-${randomBytes(6).toString("hex")}.jsonl`,
    );
    const content = updated.map((c) => JSON.stringify(c)).join("\n");
    writeFileSync(tmp, content.length > 0 ? content + "\n" : "", "utf8");
    renameSync(tmp, completionsFile);
  }

  function readToday(now: number): Record<string, CompletionRecord[]> {
    advancePhaseIfExpired(now);
    const all = readCompletions();
    const nowD = new Date(now);
    const todayEntries = all.filter((c) => {
      const d = new Date(c.completedAt);
      return (
        d.getFullYear() === nowD.getFullYear() &&
        d.getMonth() === nowD.getMonth() &&
        d.getDate() === nowD.getDate()
      );
    });
    const groups: Record<string, CompletionRecord[]> = {};
    for (const entry of todayEntries) {
      const key = entry.project ?? "(unassigned)";
      if (!groups[key]) groups[key] = [];
      groups[key]!.push(entry);
    }
    return groups;
  }

  return {
    readState,
    writeState,
    clearState,
    readCompletions,
    appendCompletion,
    finalizeIfExpired,
    advancePhaseIfExpired,
    countTodayFocusBlocks,
    readToday,
    rewriteCompletionProject,
    appendEvent,
    readEvents,
    appendNote,
    readNotes,
  };
}

const _prod = createStateModule(join(homedir(), ".local", "state", "pmdr"));

export const readState = (): StateRecord | null => _prod.readState();
export const writeState = (s: StateRecord): void => _prod.writeState(s);
export const clearState = (): void => _prod.clearState();
export const readCompletions = (): CompletionRecord[] => _prod.readCompletions();
export const appendCompletion = (r: CompletionWrite): void =>
  _prod.appendCompletion(r);
export const readToday = (now: number): Record<string, CompletionRecord[]> =>
  _prod.readToday(now);
export const finalizeIfExpired = (now: number): void =>
  _prod.finalizeIfExpired(now);
export const advancePhaseIfExpired = (now: number): void =>
  _prod.advancePhaseIfExpired(now);
export const rewriteCompletionProject = (oldName: string, newName: string): void =>
  _prod.rewriteCompletionProject(oldName, newName);
export const countTodayFocusBlocks = (now: number): number =>
  _prod.countTodayFocusBlocks(now);
export const appendEvent = (e: EventRecord): void => _prod.appendEvent(e);
export const readEvents = (): EventRecord[] => _prod.readEvents();
export const appendNote = (n: NoteRecord): void => _prod.appendNote(n);
export const readNotes = (): NoteRecord[] => _prod.readNotes();
