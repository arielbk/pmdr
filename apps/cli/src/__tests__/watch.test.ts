import { describe, it, expect, beforeEach, afterEach } from "vitest";
import {
  appendFileSync,
  mkdtempSync,
  readdirSync,
  readFileSync,
  renameSync,
  rmSync,
  unlinkSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { createStateModule, STALE_BREAK_THRESHOLD_MS } from "../state.js";
import { createConfigModule } from "../config.js";
import { createWatcher, formatEvent, parseSince } from "../watch.js";
import { addNote } from "../commands/note.js";
import { initTimer } from "../commands/start.js";
import { pauseTimer } from "../commands/pause.js";
import { resumeTimer } from "../commands/resume.js";
import { stopTimer } from "../commands/stop.js";

const T0 = 1_797_812_000_000;
const MIN = 60_000;

describe("createWatcher", () => {
  let dir: string;
  let now: number;
  let store: ReturnType<typeof createStateModule>;

  beforeEach(() => {
    dir = mkdtempSync(join(tmpdir(), "pmdr-watch-"));
    now = T0;
    store = createStateModule(dir, {
      config: createConfigModule(join(dir, "config")),
    });
  });

  afterEach(() => {
    rmSync(dir, { recursive: true, force: true });
  });

  const watcher = (since?: number, stateDir = dir) =>
    createWatcher({ stateDir, now: () => now, since });
  const start = (id: string, project = "Work", force = false) =>
    initTimer({ store, durationMs: 25 * MIN, now, project, id, force });
  const note = (text: string) => addNote({ store, text, now });
  const stateFile = () => join(dir, "state.json");
  const notesFile = () => join(dir, "notes.jsonl");

  describe("at startup", () => {
    it("says idle when there is no timer, even with no state directory", () => {
      const w = watcher(undefined, join(dir, "missing"));
      expect(w.start()).toEqual([{ type: "idle", at: T0 }]);
      expect(w.poll()).toEqual([]);
    });

    it("says what the timer is doing, dated from when it began", () => {
      start("a");
      now += 5 * MIN;
      expect(watcher().start()).toEqual([{ type: "focus", at: T0, project: "Work" }]);
    });

    it("says break when focus ran out before the watcher started", () => {
      start("a");
      now += 26 * MIN;
      expect(watcher().start()).toEqual([
        { type: "break", at: T0 + 25 * MIN, project: "Work" },
      ]);
    });

    it("does not print existing notes without --since", () => {
      note("old");
      expect(watcher().start()).toEqual([{ type: "idle", at: T0 }]);
    });

    it("waits for a readable state file rather than guessing", () => {
      writeFileSync(stateFile(), '{"startedAt":17');
      const w = watcher();
      expect(w.start()).toEqual([]);
      unlinkSync(stateFile());
      start("a");
      expect(w.poll()).toEqual([{ type: "focus", at: T0, project: "Work" }]);
    });
  });

  describe("notes", () => {
    it("gives each of five quick notes its own line, once", () => {
      start("a");
      const w = watcher();
      w.start();
      for (let i = 1; i <= 5; i++) {
        now += 10;
        note(`note ${i}`);
      }
      const events = w.poll();
      expect(events.map((e) => (e.type === "note" ? e.text : e.type))).toEqual([
        "note 1", "note 2", "note 3", "note 4", "note 5",
      ]);
      expect(events[0]).toEqual({
        type: "note", at: T0 + 10, text: "note 1", project: "Work", phase: "focus",
      });
      expect(w.poll()).toEqual([]);
    });

    it("keeps project and phase as empty strings when nothing is running", () => {
      const w = watcher();
      w.start();
      note("idle thought");
      expect(w.poll()).toEqual([
        { type: "note", at: T0, text: "idle thought", project: "", phase: "" },
      ]);
    });

    it("holds a half-written line, multi-byte text included, until it is whole", () => {
      const w = watcher();
      w.start();
      const line = Buffer.from(
        JSON.stringify({ text: "café ☕", at: T0, sessionId: "", project: "", phase: "" }) + "\n",
      );
      const cut = line.indexOf(Buffer.from("☕")) + 1;
      appendFileSync(notesFile(), line.subarray(0, cut));
      expect(w.poll()).toEqual([]);
      appendFileSync(notesFile(), line.subarray(cut));
      expect(w.poll()).toMatchObject([{ type: "note", text: "café ☕" }]);
    });

    it("sends a line that was half-written when the watcher started", () => {
      note("before");
      const line = JSON.stringify({ text: "during", at: T0, project: "", phase: "" }) + "\n";
      appendFileSync(notesFile(), line.slice(0, 12));
      const w = watcher();
      w.start();
      appendFileSync(notesFile(), line.slice(12));
      expect(w.poll()).toMatchObject([{ text: "during" }]);
    });

    it("skips a corrupt line without losing the ones around it", () => {
      const w = watcher();
      w.start();
      note("one");
      appendFileSync(notesFile(), "not json\nnull\n{}\n");
      note("two");
      expect(w.poll()).toMatchObject([{ text: "one" }, { text: "two" }]);
    });

    it("does not repeat notes when the file is rewritten", () => {
      const w = watcher();
      w.start();
      for (const text of ["one", "two"]) {
        now += 1;
        note(text);
      }
      w.poll();
      const kept = readFileSync(notesFile(), "utf8").split("\n")[1]! + "\n";
      writeFileSync(join(dir, "edited"), kept);
      renameSync(join(dir, "edited"), notesFile());
      now += 1;
      note("three");
      expect(w.poll()).toMatchObject([{ text: "three" }]);
      expect(w.poll()).toEqual([]);
    });
  });

  describe("--since", () => {
    it("replays later notes, then the current state, then carries on live", () => {
      note("too old");
      now += 1;
      start("a");
      note("missed");
      const w = watcher(T0);
      note("landed in between");
      expect(w.start()).toEqual([
        { type: "note", at: T0 + 1, text: "missed", project: "Work", phase: "focus" },
        { type: "note", at: T0 + 1, text: "landed in between", project: "Work", phase: "focus" },
        { type: "focus", at: T0 + 1, project: "Work" },
      ]);
      note("live");
      expect(w.poll()).toMatchObject([{ text: "live" }]);
    });

    it("does not replay past breaks", () => {
      store.appendCompletion({ completedAt: T0 + 5, durationMs: MIN, project: "Work", id: "x" });
      now += MIN;
      expect(watcher(T0).start()).toEqual([{ type: "idle", at: now }]);
    });
  });

  describe("the timer", () => {
    it("sends break when focus runs out with nothing else running", () => {
      start("a");
      const w = watcher();
      w.start();
      now = T0 + 25 * MIN - 1;
      expect(w.poll()).toEqual([]);
      now += 1;
      expect(w.poll()).toEqual([{ type: "break", at: T0 + 25 * MIN, project: "Work" }]);
      expect(w.poll()).toEqual([]);
    });

    it("sends one break whoever advances the timer, and none when it is started", () => {
      start("a");
      const w = watcher();
      w.start();
      now = T0 + 25 * MIN;
      store.advancePhaseIfExpired(now);
      expect(w.poll()).toEqual([{ type: "break", at: T0 + 25 * MIN, project: "Work" }]);
      now += MIN;
      resumeTimer({ store, now });
      expect(w.poll()).toEqual([]);
      now += 5 * MIN;
      expect(w.poll()).toEqual([{ type: "idle", at: T0 + 31 * MIN }]);
    });

    it("sends one break when the timer is advanced after the watcher noticed", () => {
      start("a");
      const w = watcher();
      w.start();
      now = T0 + 25 * MIN;
      expect(w.poll()).toHaveLength(1);
      now += 1_000;
      store.advancePhaseIfExpired(now);
      expect(w.poll()).toEqual([]);
    });

    it("handles a session with no id the same way", () => {
      store.writeState({
        startedAt: T0, durationMs: MIN, pausedAt: null, accumulatedPauseMs: 0,
      });
      const w = watcher();
      expect(w.start()).toEqual([{ type: "focus", at: T0, project: "(unassigned)" }]);
      now += MIN;
      expect(w.poll()).toHaveLength(1);
      store.advancePhaseIfExpired(now);
      expect(w.poll()).toEqual([]);
    });

    it("still sends the break if it was cleared before the watcher looked", () => {
      start("a");
      const w = watcher();
      w.start();
      now = T0 + 25 * MIN;
      store.advancePhaseIfExpired(now);
      stopTimer({ store, now });
      w.poll();
      expect(w.poll()).toEqual([
        { type: "break", at: T0 + 25 * MIN, project: "Work" },
        { type: "idle", at: now },
      ]);
    });

    it("still sends the break if the next focus started before the watcher looked", () => {
      start("a");
      const w = watcher();
      w.start();
      now = T0 + 25 * MIN + 100;
      start("b", "Other", true);
      expect(w.poll()).toEqual([
        { type: "break", at: T0 + 25 * MIN, project: "Work" },
        { type: "focus", at: now, project: "Other" },
      ]);
    });

    it("moves the end with pauses, silently", () => {
      start("a");
      const w = watcher();
      w.start();
      now = T0 + 10 * MIN;
      pauseTimer({ store, now });
      expect(w.poll()).toEqual([]);
      now = T0 + 40 * MIN;
      expect(w.poll()).toEqual([]);
      resumeTimer({ store, now });
      expect(w.poll()).toEqual([]);
      now = T0 + 55 * MIN - 1;
      expect(w.poll()).toEqual([]);
      now += 1;
      expect(w.poll()).toEqual([{ type: "break", at: T0 + 55 * MIN, project: "Work" }]);
    });

    it("follows a changed duration and project", () => {
      start("a");
      const w = watcher();
      w.start();
      store.writeState({ ...store.readState()!, durationMs: 30 * MIN, project: "Other" });
      now = T0 + 25 * MIN;
      expect(w.poll()).toEqual([]);
      now = T0 + 30 * MIN;
      expect(w.poll()).toEqual([{ type: "break", at: T0 + 30 * MIN, project: "Other" }]);
    });

    it("sends idle, not break, when focus is stopped early", () => {
      start("a");
      const w = watcher();
      w.start();
      now += MIN;
      stopTimer({ store, now });
      expect(w.poll()).toEqual([]);
      now += 500;
      expect(w.poll()).toEqual([{ type: "idle", at: T0 + MIN }]);
    });

    it("does not call the gap inside a forced restart idle", () => {
      start("a");
      const w = watcher();
      w.start();
      store.clearState();
      expect(w.poll()).toEqual([]);
      now += MIN;
      start("b");
      expect(w.poll()).toEqual([{ type: "focus", at: T0 + MIN, project: "Work" }]);
    });

    it("keeps to the last good read while the state file is half-written", () => {
      start("a");
      const w = watcher();
      w.start();
      writeFileSync(stateFile(), '{"startedAt":');
      expect(w.poll()).toEqual([]);
      expect(w.poll()).toEqual([]);
      now = T0 + 25 * MIN;
      expect(w.poll()).toHaveLength(1);
    });

    it("ends an untouched break after an hour, as the CLI does", () => {
      start("a");
      const w = watcher();
      w.start();
      now = T0 + 25 * MIN;
      w.poll();
      now += STALE_BREAK_THRESHOLD_MS + 1;
      expect(w.poll()).toEqual([
        { type: "idle", at: T0 + 25 * MIN + STALE_BREAK_THRESHOLD_MS },
      ]);
    });

    it("sends both lines after sleeping through the whole break", () => {
      start("a");
      const w = watcher();
      w.start();
      now = T0 + 300 * MIN;
      expect(w.poll()).toEqual([
        { type: "break", at: T0 + 25 * MIN, project: "Work" },
        { type: "idle", at: T0 + 25 * MIN + STALE_BREAK_THRESHOLD_MS },
      ]);
    });

    it("dates idle the same when something else cleared the break on waking", () => {
      start("a");
      const w = watcher();
      w.start();
      now = T0 + 300 * MIN;
      store.advancePhaseIfExpired(now);
      expect(w.poll()).toEqual([]); // gone; confirmed on the next look
      now += 500;
      expect(w.poll()).toEqual([
        { type: "break", at: T0 + 25 * MIN, project: "Work" },
        { type: "idle", at: T0 + 25 * MIN + STALE_BREAK_THRESHOLD_MS },
      ]);
    });

    it.each(["a", undefined])("sends one break if the clock steps back (id %s)", (id) => {
      store.writeState({
        startedAt: T0,
        durationMs: 25 * MIN,
        pausedAt: null,
        accumulatedPauseMs: 0,
        project: "Work",
        phase: "focus",
        ...(id ? { id } : {}),
      });
      const w = watcher();
      w.start();
      now = T0 + 25 * MIN + 100;
      expect(w.poll()).toMatchObject([{ type: "break" }]);
      now -= 300;
      expect(w.poll()).toEqual([]);
      now += 500;
      expect(w.poll()).toEqual([]);
    });

    it("puts notes and timer changes from one poll in the order they happened", () => {
      start("a");
      const w = watcher();
      w.start();
      now = T0 + 25 * MIN - 5;
      note("last thought");
      now += 10;
      note("on the break");
      expect(w.poll()).toMatchObject([
        { type: "note", phase: "focus" },
        { type: "break" },
        { type: "note", phase: "break" },
      ]);
    });
  });

  it("never writes anything", () => {
    start("a");
    note("one");
    const snapshot = () =>
      readdirSync(dir).map((f) => [f, readFileSync(join(dir, f), "utf8")]);
    const before = snapshot();
    const w = watcher(0);
    w.start();
    for (const minutes of [5, 25, 40, 90, 300]) {
      now = T0 + minutes * MIN;
      w.poll();
    }
    expect(snapshot()).toEqual(before);
  });
});

describe("parseSince", () => {
  it("accepts epoch milliseconds, a date, and a date-time", () => {
    expect(parseSince("1797812112459")).toBe(1_797_812_112_459);
    expect(parseSince("2026-12-20")).toBe(new Date(2026, 11, 20).getTime());
    expect(parseSince("2026-12-20T09:30")).toBe(new Date(2026, 11, 20, 9, 30).getTime());
    expect(parseSince("2026-12-20T09:30:00Z")).toBe(Date.UTC(2026, 11, 20, 9, 30));
  });

  it.each(["", "yesterday", "1797812112", "-5", "2026-02-31", "2026-02-31T10:00", "2026-12-20T25:00"])(
    "rejects %j, naming the flag",
    (value) => {
      expect(() => parseSince(value)).toThrow(`Invalid --since time "${value}"`);
    },
  );
});

describe("formatEvent", () => {
  const at = new Date(2026, 11, 23, 9, 5).getTime();

  it("prints one readable line per event", () => {
    expect(
      formatEvent({ type: "note", at, text: "Call\nthe dentist", project: "Work", phase: "focus" }),
    ).toBe("9:05  note   Call the dentist  [Work]");
    expect(formatEvent({ type: "note", at, text: "Milk", project: "", phase: "" })).toBe(
      "9:05  note   Milk",
    );
    expect(formatEvent({ type: "break", at, project: "Work" })).toBe("9:05  break  [Work]");
    expect(formatEvent({ type: "idle", at })).toBe("9:05  idle");
  });
});
