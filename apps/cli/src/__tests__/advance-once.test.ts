import { describe, it, expect, beforeEach, afterEach } from "vitest";
import { spawn } from "node:child_process";
import {
  chmodSync,
  existsSync,
  mkdirSync,
  mkdtempSync,
  rmSync,
  utimesSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { createStateModule } from "../state.js";
import { ensureCliBuilt } from "./helpers/built-cli.js";

describe("an expired focus block is logged once", () => {
  let home: string;
  let stateDir: string;
  let store: ReturnType<typeof createStateModule>;

  beforeEach(() => {
    home = mkdtempSync(join(tmpdir(), "pmdr-advance-"));
    stateDir = join(home, ".local", "state", "pmdr");
    mkdirSync(stateDir, { recursive: true });
    store = createStateModule(stateDir);
  });

  afterEach(() => {
    rmSync(home, { recursive: true, force: true });
  });

  function writeExpiredFocus(id: string): void {
    store.writeState({
      startedAt: Date.now() - 61_000,
      durationMs: 60_000,
      pausedAt: null,
      accumulatedPauseMs: 0,
      project: "Work",
      phase: "focus",
      id,
    });
  }

  it("when many processes check the timer at the same moment", async () => {
    const cli = ensureCliBuilt();
    for (let round = 0; round < 5; round++) {
      const id = `round-${round}`;
      writeExpiredFocus(id);
      await Promise.all(
        Array.from(
          { length: 10 },
          () =>
            new Promise((resolve) =>
              spawn(process.execPath, [cli, "status", "--json"], {
                env: { HOME: home },
                stdio: "ignore",
              }).on("exit", resolve),
            ),
        ),
      );
      expect(store.readCompletions().filter((c) => c.id === id)).toHaveLength(1);
      expect(store.readState()?.phase).toBe("break");
    }
  }, 60_000);

  it("when an earlier advance logged it but never wrote the break", () => {
    writeExpiredFocus("cut-short");
    store.appendCompletion({
      completedAt: Date.now() - 1_000,
      durationMs: 60_000,
      project: "Work",
      id: "cut-short",
    });

    store.advancePhaseIfExpired(Date.now());

    expect(store.readCompletions()).toHaveLength(1);
    expect(store.readState()?.phase).toBe("break");
  });

  it("and a lock left behind by a crash does not wedge the timer", () => {
    writeExpiredFocus("after-crash");
    const lock = join(stateDir, "advance.lock");
    writeFileSync(lock, "");
    utimesSync(lock, new Date(0), new Date(0));

    store.advancePhaseIfExpired(Date.now());

    expect(store.readCompletions()).toHaveLength(1);
    expect(existsSync(lock)).toBe(false);
  });

  it.skipIf(process.getuid?.() === 0)(
    "and a finished break still reads where the state directory is read-only",
    () => {
      const now = Date.now();
      store.writeState({
        startedAt: now - 61_000,
        durationMs: 60_000,
        pausedAt: null,
        accumulatedPauseMs: 0,
        project: "Work",
        phase: "break",
        id: "sandboxed",
      });
      chmodSync(stateDir, 0o555);
      try {
        expect(() => store.advancePhaseIfExpired(now)).not.toThrow();
      } finally {
        chmodSync(stateDir, 0o755);
      }
    },
  );
});
