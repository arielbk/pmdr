import { mkdtempSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import {
  checkForUpdate,
  createUpdateCheckStore,
  firstChecks,
  isCheckDue,
  isUpdateCheckEnabled,
  planCommandStart,
  updateNotice,
  type UpdateCheckState,
} from "../update-check.js";

const NOW = Date.parse("2026-12-26T12:00:00Z"); // a Saturday
const HOUR = 60 * 60_000;
const freshDir = () => mkdtempSync(join(tmpdir(), "pmdr-update-"));

function harness(
  state: UpdateCheckState = {},
  answer: () => Response = () => Response.json({ latest: "0.8.0" }),
) {
  const store = createUpdateCheckStore(freshDir());
  store.update(state);
  const requests: { method?: string; body?: unknown }[] = [];
  const run = (
    options: { ifDue?: boolean; from?: "cli" | "app"; now?: number; enabled?: boolean } = {},
  ) =>
    checkForUpdate(
      { ifDue: options.ifDue ?? true, from: options.from ?? "cli" },
      {
        store,
        current: "0.7.0",
        enabled: options.enabled ?? true,
        now: options.now ?? NOW,
        os: "darwin",
        fetch: async (_url, init) => {
          requests.push({
            method: init?.method,
            body: init?.body ? JSON.parse(init.body as string) : undefined,
          });
          return answer();
        },
      },
    );
  return { store, requests, run };
}

describe("what a check sends", () => {
  it("sends the documented fields and nothing else", async () => {
    const { requests, run } = harness({ toldAt: 1 });

    const report = await run({ from: "app" });

    expect(requests).toEqual([
      {
        method: "POST",
        body: {
          version: "0.7.0",
          os: "darwin",
          from: "app",
          firstThisWeek: true,
          firstThisMonth: true,
        },
      },
    ]);
    expect(report).toMatchObject({ latest: "0.8.0", updateAvailable: true });
  });

  it("sends nothing when switched off", async () => {
    const { requests, run } = harness({ toldAt: 1, latest: "0.8.0" });

    for (const ifDue of [true, false]) {
      expect(await run({ ifDue, enabled: false })).toMatchObject({
        enabled: false,
        updateAvailable: false,
      });
    }
    expect(requests).toEqual([]);
  });

  it("sends nothing by itself before the person has been told", async () => {
    const { requests, run } = harness();

    await run();
    expect(requests).toEqual([]);

    // Asked for by name: it only asks, and is not counted.
    await run({ ifDue: false });
    expect(requests).toEqual([{ method: "GET", body: undefined }]);
  });
});

describe("once a day", () => {
  it("counts one check a day, whoever asks", async () => {
    const { requests, run } = harness({ toldAt: 1 });

    await run({ from: "app" });
    await run({ from: "cli", now: NOW + 2 * HOUR });
    expect(requests).toHaveLength(1);

    // Asking by name still gets a fresh answer, without a second count.
    await run({ ifDue: false, now: NOW + 3 * HOUR });
    expect(requests.map((r) => r.method)).toEqual(["POST", "GET"]);

    await run({ now: NOW + 24 * HOUR });
    expect(requests.at(-1)).toMatchObject({
      method: "POST",
      body: { firstThisWeek: false, firstThisMonth: false },
    });
  });

  it("retries a failed check an hour later, still as the first of the week", async () => {
    let up = false;
    const { store, requests, run } = harness({ toldAt: 1 }, () =>
      up ? Response.json({ latest: "0.8.0" }) : new Response("", { status: 502 }),
    );

    await expect(run()).rejects.toThrow("502");
    expect(store.read().countedOn).toBeUndefined();
    await run({ now: NOW + HOUR / 2 });
    expect(requests).toHaveLength(1);

    up = true;
    await run({ now: NOW + HOUR });
    expect(requests.at(-1)?.body).toMatchObject({ firstThisWeek: true });
  });

  it("refuses an answer that is not a version", async () => {
    const { store, run } = harness({ toldAt: 1 }, () =>
      Response.json({ latest: "\u001b[31mrm -rf" }),
    );
    await expect(run()).rejects.toThrow("no version");
    expect(store.read().latest).toBeUndefined();
  });

  it("recovers from a clock that was once set ahead", () => {
    expect(isCheckDue({ toldAt: 1, attemptedAt: NOW + 999 * HOUR }, NOW)).toBe(true);
  });
});

describe("first check of the week and month", () => {
  it.each([
    // last counted, today, week, month
    [undefined, "2026-12-26", true, true],
    ["2026-12-25", "2026-12-26", false, false],
    ["2026-12-20", "2026-12-21", true, false], // Sunday to Monday
    ["2026-12-31", "2027-01-01", false, true], // same week, new month and year
    ["2025-12-26", "2026-12-26", true, true],
  ])("%s then %s", (last, today, firstThisWeek, firstThisMonth) => {
    expect(firstChecks(last, today)).toEqual({ firstThisWeek, firstThisMonth });
  });
});

describe("switching it off", () => {
  const withConfig = (text: string) => {
    const dir = freshDir();
    writeFileSync(join(dir, "config.json"), text, "utf8");
    return dir;
  };

  it("is on without a config, and follows updateCheck", () => {
    expect(isUpdateCheckEnabled(freshDir(), {})).toBe(true);
    expect(isUpdateCheckEnabled(withConfig('{"dailyGoal":4}'), {})).toBe(true);
    expect(isUpdateCheckEnabled(withConfig('{"updateCheck":false}'), {})).toBe(false);
  });

  it("reads a broken config or value as off", () => {
    expect(isUpdateCheckEnabled(withConfig("{"), {})).toBe(false);
    expect(isUpdateCheckEnabled(withConfig('{"updateCheck":"off"}'), {})).toBe(false);
  });

  it("honours DO_NOT_TRACK", () => {
    const dir = freshDir();
    expect(isUpdateCheckEnabled(dir, { DO_NOT_TRACK: "1" })).toBe(false);
    expect(isUpdateCheckEnabled(dir, { DO_NOT_TRACK: "true" })).toBe(false);
    expect(isUpdateCheckEnabled(dir, { DO_NOT_TRACK: "0" })).toBe(true);
  });
});

describe("what a command does as it starts", () => {
  const plan = (overrides: Partial<Parameters<typeof planCommandStart>[0]> = {}) =>
    planCommandStart({
      isTty: true,
      rawArgs: ["start"],
      enabled: true,
      state: { toldAt: 1, latest: "0.8.0" },
      current: "0.7.0",
      now: NOW,
      ...overrides,
    });
  const nothing = { tell: false, notice: null, check: false };

  it("tells first, and does not check on that same command", () => {
    expect(plan({ state: {} })).toEqual({ ...nothing, tell: true });
  });

  it("mentions a newer version once a day", () => {
    expect(plan().notice).toBe("0.8.0");
    expect(
      plan({ state: { toldAt: 1, latest: "0.8.0", noticedOn: "2026-12-26" } }).notice,
    ).toBeNull();
    expect(plan({ current: "0.8.0" }).notice).toBeNull();
  });

  it("does nothing for scripts, agents, --json, help or when off", () => {
    expect(plan({ isTty: false })).toEqual(nothing);
    expect(plan({ enabled: false, state: {} })).toEqual(nothing);
    for (const flag of ["--json", "--help", "-h", "--version"]) {
      expect(plan({ rawArgs: ["status", flag] })).toEqual(nothing);
    }
  });
});

it("only suggests updating the menubar app when it is installed", () => {
  expect(updateNotice("0.8.0", "0.7.0", true)).toContain("&& pmdr app install");
  expect(updateNotice("0.8.0", "0.7.0", false)).not.toContain("app install");
});
