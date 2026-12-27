import { describe, expect, it } from "vitest";
import { detectCliInstall } from "../cli-install.js";
import type { CliInstall } from "../cli-install.js";
import { formatUpdateResult, runUpdate } from "../updater.js";
import type { ExecResult, UpdateDeps } from "../updater.js";

const at = (root: string, writable = true) =>
  detectCliInstall({ root, entry: root, exists: () => true, writable: () => writable });
const NPM = at("/n/lib/node_modules/@pmdr/cli");
const PNPM = at("/p/pnpm/global/5/.pnpm/x/node_modules/@pmdr/cli");

function harness(answers: Record<string, Partial<ExecResult>>, deps: Partial<UpdateDeps>) {
  const calls: { line: string; detached: boolean }[] = [];
  const run = runUpdate({
    current: "0.8.0",
    latest: "0.9.0",
    install: NPM,
    self: { command: "self", args: [] },
    isMac: true,
    say: () => {},
    exec: async ({ command, args }, options) => {
      const line = [command, ...args].join(" ");
      calls.push({ line, detached: options?.detached === true });
      const key = Object.keys(answers).find((k) => line.includes(k));
      return { code: 0, stdout: "", detail: "", ...(key ? answers[key] : {}) };
    },
    ...deps,
  });
  return { calls, run, lines: () => calls.map((c) => c.line) };
}

const stale = (running: boolean) => ({
  stdout: JSON.stringify({
    install: "stale",
    installedVersion: "0.8.0",
    bundledVersion: "0.9.0",
    running,
  }),
});

describe("runUpdate", () => {
  it("restarts a running app from the updated CLI, in a process of its own", async () => {
    const { calls, run } = harness(
      { "--version": { stdout: "0.9.0\n" }, "app status": stale(true) },
      {},
    );
    expect(await run).toMatchObject({ ok: true, version: "0.9.0", app: { to: "0.9.0" } });
    expect(calls.at(-1)).toEqual({ line: "/n/bin/pmdr app install", detached: true });
  });

  it("doesn't open an app that wasn't running", async () => {
    const { run, lines } = harness(
      { "--version": { stdout: "0.9.0" }, "app status": stale(false) },
      {},
    );
    await run;
    expect(lines().at(-1)).toBe("/n/bin/pmdr app install --no-launch");
  });

  it("asks pnpm where the updated command is", async () => {
    const { run, lines } = harness(
      {
        "pnpm bin -g": { stdout: "/p/pnpm/bin\n" },
        "--version": { stdout: "0.9.0" },
        "app status": { stdout: '{"install":"absent"}' },
      },
      { install: PNPM },
    );
    expect(await run).toMatchObject({ ok: true, cli: { to: "0.9.0" } });
    expect(lines()).toContain("/p/pnpm/bin/pmdr --version");
  });

  it("skips the package manager when already on the latest", async () => {
    const { run, lines } = harness({ "app status": stale(true) }, { latest: "0.8.0" });
    expect(await run).toMatchObject({ ok: true, cli: null, app: { from: "0.8.0" } });
    expect(lines()).toEqual(["self app status --json", "self app install"]);
  });

  it("doesn't claim an update that didn't arrive", async () => {
    const { run } = harness({ "--version": { stdout: "0.8.0" } }, {});
    expect(await run).toMatchObject({
      ok: false,
      cli: null,
      message: expect.stringContaining("instead of 0.9.0"),
    });
  });

  it("changes nothing when it can't be sure how, or isn't allowed", async () => {
    const unknown: CliInstall = { kind: "unknown", manualCommand: "npm i" };
    for (const install of [unknown, at("/usr/local/lib/node_modules/@pmdr/cli", false)]) {
      const { run, calls } = harness({}, { install });
      const result = await run;
      expect(result.ok).toBe(false);
      expect(formatUpdateResult(result)).toContain("Run this instead:");
      expect(calls).toEqual([]);
    }
  });

  it("updates only the app of a linked copy", async () => {
    const { run, lines } = harness(
      { "app status": stale(false) },
      { install: { kind: "linked", root: "/repo" } },
    );
    expect(await run).toMatchObject({
      ok: true,
      app: { to: "0.9.0" },
      message: expect.stringContaining("/repo"),
    });
    expect(lines()[0]).toBe("self app status --json");
  });

  it("says the CLI made it when only the app failed", async () => {
    const { run } = harness(
      {
        "--version": { stdout: "0.9.0" },
        "app status": stale(true),
        "app install": { code: 1, detail: "disk full" },
      },
      {},
    );
    const text = formatUpdateResult(await run);
    expect(text).toContain("pmdr is now 0.9.0.");
    expect(text).toContain("disk full");
    expect(text).toContain("pmdr app install");
  });
});
