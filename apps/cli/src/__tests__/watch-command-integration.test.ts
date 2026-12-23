import { describe, it, expect, beforeAll, beforeEach, afterEach } from "vitest";
import { spawn, spawnSync, type ChildProcess } from "node:child_process";
import { existsSync, mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { ensureCliBuilt } from "./helpers/built-cli.js";

describe("pmdr watch", () => {
  let cli: string;
  let home: string;
  let child: ChildProcess | undefined;

  beforeAll(() => {
    cli = ensureCliBuilt();
  });

  beforeEach(() => {
    home = mkdtempSync(join(tmpdir(), "pmdr-cli-watch-"));
  });

  afterEach(() => {
    child?.kill("SIGKILL");
    child = undefined;
    rmSync(home, { recursive: true, force: true });
  });

  const run = (...args: string[]) =>
    spawnSync(process.execPath, [cli, ...args], {
      env: { HOME: home },
      encoding: "utf8",
      timeout: 15_000,
    });

  function watch(...args: string[]) {
    child = spawn(process.execPath, [cli, "watch", ...args], {
      env: { HOME: home },
      stdio: ["ignore", "pipe", "pipe"],
    });
    let out = "";
    const arrivedAt: number[] = []; // one per line
    child.stdout!.on("data", (chunk) => {
      out += chunk;
      while (arrivedAt.length < lines().length) arrivedAt.push(Date.now());
    });
    const exited = new Promise<number | null>((resolve) => child!.on("exit", resolve));
    const lines = () => out.split("\n").filter(Boolean);
    const waitForLines = async (count: number) => {
      const deadline = Date.now() + 10_000;
      while (lines().length < count && Date.now() < deadline) {
        await new Promise((r) => setTimeout(r, 20));
      }
      return lines();
    };
    return { child, exited, waitForLines, arrivedAt };
  }

  it("streams five quick notes and the break as JSON lines, then exits 0 on Ctrl+C", async () => {
    const w = watch("--json");
    await w.waitForLines(1);
    // Before the timer, so a slow machine can't still be adding notes when it ends.
    for (let i = 1; i <= 5; i++) run("note", `note ${i}`);
    run("start", "--duration", "3s", "--project", "Work");

    const events = (await w.waitForLines(8)).map((l) => JSON.parse(l));

    expect(events.filter((e) => e.type === "note").map((e) => e.text)).toEqual([
      "note 1", "note 2", "note 3", "note 4", "note 5",
    ]);
    expect(events.slice(-2).map((e) => e.type)).toEqual(["focus", "break"]);
    expect(w.arrivedAt[7]! - events[7].at).toBeLessThan(2_000);
    // The watcher noticed by itself, and left logging it to the CLI.
    expect(existsSync(join(home, ".local/state/pmdr/completions.jsonl"))).toBe(false);

    w.child.kill("SIGINT");
    expect(await w.exited).toBe(0);
  }, 30_000);

  it("exits 0 when the reader goes away", async () => {
    const w = watch("--json");
    await w.waitForLines(1);
    w.child.stdout!.destroy();
    run("note", "nobody is listening");
    expect(await w.exited).toBe(0);
  }, 30_000);

  it.each([["--since", "yesterday"], ["--since="], ["--since"]])(
    "rejects a bad time without writing to stdout: %s %s",
    (...args) => {
      const result = run("watch", "--json", ...args);
      expect(result.status).toBe(1);
      expect(result.stdout).toBe("");
      expect(result.stderr).toContain("--since");
      expect(result.stderr).not.toContain("    at ");
    },
  );
});
