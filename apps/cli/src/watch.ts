/**
 * The event stream behind `pmdr watch`.
 *
 * Strictly read-only. pmdr advances an expired timer lazily, whenever some
 * command checks it, so nothing on disk changes at the moment focus runs out.
 * The watcher works that moment out itself from `state.json` and never calls the
 * store helpers, because most of them advance the timer as they read.
 */
import { closeSync, fstatSync, openSync, readFileSync, readSync } from "node:fs";
import { join } from "node:path";
import { parseLocalDate } from "./date-range.js";
import {
  deriveState,
  STALE_BREAK_THRESHOLD_MS,
  type CompletionRecord,
  type NoteRecord,
  type StateRecord,
} from "./state.js";

const UNASSIGNED_PROJECT = "(unassigned)";

export type WatchEvent =
  /** `project` and `phase` are "" when no timer was running, as in `pmdr log`. */
  | { type: "note"; at: number; text: string; project: string; phase: string }
  /** A focus block started. */
  | { type: "focus"; at: number; project: string }
  /** A focus block ran out, whether or not the break timer is ever started. */
  | { type: "break"; at: number; project: string }
  /** Focus was stopped early, or a break ended. */
  | { type: "idle"; at: number };

type Phase =
  | { kind: "idle"; at: number }
  | {
      kind: "focus" | "break";
      at: number;
      project: string;
      /** Identifies the session across reads. */
      key: string;
      id?: string;
      /** When this phase ends if nobody touches it; null when it has no known end. */
      endsAt: number | null;
    };

type ActivePhase = Exclude<Phase, { kind: "idle" }>;

function nominalEnd(file: StateRecord): number {
  return file.startedAt + file.durationMs + file.accumulatedPauseMs;
}

function breakPhase(file: StateRecord, at: number, endsAt: number): ActivePhase {
  return {
    kind: "break",
    at,
    project: file.project ?? UNASSIGNED_PROJECT,
    key: file.id ?? String(at),
    id: file.id,
    endsAt,
  };
}

/** What the timer is doing at `now`, including changes nobody has written yet. */
function observe(file: StateRecord | null, now: number): Phase {
  if (!file) return { kind: "idle", at: now };
  const end = nominalEnd(file);
  let phase: ActivePhase;

  if (file.phase === "break") {
    // Once focus is done its break waits, paused, and is given up on after an hour.
    const endsAt =
      file.pausedAt === null ? end : file.pausedAt + STALE_BREAK_THRESHOLD_MS;
    phase = breakPhase(file, file.startedAt, endsAt);
  } else if (deriveState({ file, now }).kind === "expired") {
    phase = breakPhase(file, end, end + STALE_BREAK_THRESHOLD_MS);
  } else {
    return {
      kind: "focus",
      at: file.startedAt,
      project: file.project ?? UNASSIGNED_PROJECT,
      key: file.id ?? String(file.startedAt),
      id: file.id,
      endsAt: file.pausedAt === null ? end : null,
    };
  }
  return phase.endsAt !== null && phase.endsAt <= now
    ? { kind: "idle", at: phase.endsAt }
    : phase;
}

function toEvent(phase: Phase): WatchEvent {
  return phase.kind === "idle"
    ? { type: "idle", at: phase.at }
    : { type: phase.kind, at: phase.at, project: phase.project };
}

/** Parse complete JSONL rows, skipping any that are not objects. */
function parseRows<T>(raw: string): Partial<T>[] {
  const rows: Partial<T>[] = [];
  for (const line of raw.split("\n")) {
    try {
      const row: unknown = JSON.parse(line);
      if (row && typeof row === "object") rows.push(row as Partial<T>);
    } catch {
      // blank or corrupt
    }
  }
  return rows;
}

/** Follows notes.jsonl by byte offset, so replay and live share one position. */
function createNoteTail(path: string) {
  let offset = 0;
  let inode: number | null = null;
  let newestAt = -Infinity;

  /** Notes completed since the last call; a trailing partial line waits. */
  return function read(): NoteRecord[] {
    let fd: number;
    try {
      fd = openSync(path, "r");
    } catch {
      return []; // not there yet
    }
    try {
      const { size, ino } = fstatSync(fd);
      // Rewritten or replaced: start over, dropping what has already been seen.
      const replaced = (inode !== null && ino !== inode) || size < offset;
      if (replaced) offset = 0;
      inode = ino;
      if (size === offset) return [];

      const buffer = Buffer.alloc(size - offset);
      const bytes = readSync(fd, buffer, 0, buffer.length, offset);
      const complete = buffer.subarray(0, bytes).lastIndexOf(0x0a) + 1;
      offset += complete;

      const seenAt = newestAt;
      const notes = parseRows<NoteRecord>(buffer.toString("utf8", 0, complete)).filter(
        (n): n is NoteRecord =>
          typeof n.text === "string" &&
          typeof n.at === "number" &&
          (!replaced || n.at > seenAt),
      );
      for (const n of notes) newestAt = Math.max(newestAt, n.at);
      return notes;
    } finally {
      closeSync(fd);
    }
  };
}

function toNoteEvent(n: NoteRecord): WatchEvent {
  return {
    type: "note",
    at: n.at,
    text: n.text,
    project: n.project ?? "",
    phase: n.phase ?? "",
  };
}

/** Slot notes into the timer's own sequence by time. */
function mergeByTime(notes: WatchEvent[], timer: WatchEvent[]): WatchEvent[] {
  const merged: WatchEvent[] = [];
  let next = 0;
  for (const event of timer) {
    while (next < notes.length && notes[next]!.at < event.at) {
      merged.push(notes[next++]!);
    }
    merged.push(event);
  }
  return [...merged, ...notes.slice(next)];
}

export function createWatcher(opts: {
  stateDir: string;
  now: () => number;
  /** Replay notes saved after this moment (epoch ms). */
  since?: number;
}) {
  const stateFile = join(opts.stateDir, "state.json");
  const completionsFile = join(opts.stateDir, "completions.jsonl");
  const readNewNotes = createNoteTail(join(opts.stateDir, "notes.jsonl"));

  // Taken now, so anything that lands before `start()` still counts as new.
  const { since } = opts;
  const existing = readNewNotes();
  const replay = since === undefined ? [] : existing.filter((n) => n.at > since);

  let current: Phase | null = null;
  let lastFile: StateRecord | null = null;
  let missingSince: number | null = null;

  /** The timer record, null when there is none, undefined when unreadable. */
  function readStateFile(): StateRecord | null | undefined {
    try {
      const file = JSON.parse(readFileSync(stateFile, "utf8")) as StateRecord | null;
      return typeof file?.startedAt === "number" ? file : undefined;
    } catch (e) {
      return (e as NodeJS.ErrnoException).code === "ENOENT" ? null : undefined;
    }
  }

  /** The break line for a focus block that ran out without us seeing its break. */
  function missedBreak(focus: ActivePhase, file: StateRecord | null): WatchEvent | null {
    if (file && file.id === focus.id) {
      const project = file.project ?? UNASSIGNED_PROJECT;
      if (file.phase === "break") return { type: "break", at: file.startedAt, project };
      if (file.startedAt === focus.at) return { type: "break", at: nominalEnd(file), project };
    }
    let raw: string;
    try {
      raw = readFileSync(completionsFile, "utf8");
    } catch {
      return null;
    }
    const done = parseRows<CompletionRecord>(raw).find((c) =>
      focus.id ? c.id === focus.id : !c.id && (c.completedAt ?? 0) > focus.at,
    );
    return typeof done?.completedAt === "number"
      ? { type: "break", at: done.completedAt, project: done.project ?? focus.project }
      : null;
  }

  function readTimer(): WatchEvent[] {
    const now = opts.now();
    const read = readStateFile();

    let idleAt = now;
    if (read === null && current !== null && current.kind !== "idle") {
      // `start --force` clears the file just before writing the new session, so
      // believe it is gone only when it is still gone on the next look.
      if (missingSince === null) {
        missingSince = now;
        return [];
      }
      idleAt = missingSince;
      // A break may have run out before someone cleared it.
      if (current.kind === "break" && current.endsAt !== null) {
        idleAt = Math.min(idleAt, current.endsAt);
      }
    }
    missingSince = null;

    // Mid-write: carry on from the last good read, or wait for a first one.
    if (read === undefined && current === null) return [];
    const file = read === undefined ? lastFile : read;
    lastFile = file;

    const previous = current;
    const next: Phase = file ? observe(file, now) : { kind: "idle", at: idleAt };
    // The clock stepped back past the end of a block whose break was already sent.
    if (
      previous?.kind === "break" &&
      next.kind === "focus" &&
      next.id === previous.id &&
      next.endsAt === previous.at
    ) {
      return [];
    }
    current = next;

    if (previous === null) return [toEvent(next)];
    if (next.kind === "idle" && previous.kind === "idle") return [];
    if (
      next.kind !== "idle" &&
      previous.kind === next.kind &&
      previous.key === next.key
    ) {
      return [];
    }

    const events: WatchEvent[] = [];
    if (previous.kind === "focus") {
      const ownBreak = next.kind === "break" && next.id === previous.id;
      const missed = ownBreak ? null : missedBreak(previous, file);
      if (missed) {
        events.push(missed);
        // Slept through the break too: it lapsed after an hour, not when we looked.
        if (next.kind === "idle") {
          next.at = Math.min(next.at, missed.at + STALE_BREAK_THRESHOLD_MS);
        }
      }
    }
    events.push(toEvent(next));
    return events;
  }

  return {
    /** Replayed notes, then one line for what the timer is doing now. */
    start(): WatchEvent[] {
      const notes = [...replay, ...readNewNotes()].map(toNoteEvent);
      return [...notes, ...readTimer()];
    },
    /** Everything that happened since the last call, oldest first. */
    poll(): WatchEvent[] {
      // Notes first: `pmdr note` advances the timer before it appends, so any
      // timer change a note reflects is on disk by the time we read the state.
      const notes = readNewNotes().map(toNoteEvent);
      return mergeByTime(notes, readTimer());
    },
  };
}

const DATE_TIME_RE =
  /^(\d{4}-\d{2}-\d{2})T\d{2}:\d{2}(:\d{2}(\.\d+)?)?(Z|[+-]\d{2}:\d{2})?$/;

/** Parse `--since` into epoch ms, or throw a message fit for stderr. */
export function parseSince(input: string): number {
  // Exactly 13 digits, so epoch seconds are an error rather than 1970.
  if (/^\d{13}$/.test(input)) return Number(input);
  const day = parseLocalDate(input);
  if (day !== null) return day;
  const match = DATE_TIME_RE.exec(input);
  if (match && parseLocalDate(match[1]!) !== null) {
    const at = Date.parse(input);
    if (!Number.isNaN(at)) return at;
  }
  throw new Error(
    `Invalid --since time "${input}" — expected epoch milliseconds, YYYY-MM-DD or YYYY-MM-DDTHH:MM`,
  );
}

/** One readable line; the JSON form is the contract, this one may change. */
export function formatEvent(event: WatchEvent): string {
  const d = new Date(event.at);
  const time = `${d.getHours()}:${String(d.getMinutes()).padStart(2, "0")}`;
  const parts = [`${time}  ${event.type.padEnd(5)}`];
  if (event.type === "note") parts.push(event.text.replace(/\s+/g, " "));
  if (event.type !== "idle" && event.project) parts.push(`[${event.project}]`);
  return parts.join("  ").trimEnd();
}
