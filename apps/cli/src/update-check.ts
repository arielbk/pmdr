import {
  mkdirSync,
  readFileSync,
  renameSync,
  writeFileSync,
} from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";
import { compareVersions } from "./app-status.js";
import type { AppInstallState } from "./app-status.js";
import type { CliInstall } from "./cli-install.js";
import { defaultConfigDir } from "./config.js";

/**
 * The update check: the only time pmdr contacts a server by itself.
 *
 * At most once a day it asks pmdr.app for the latest version, and that request
 * is counted. `CheckPayload` is everything it sends. There is no install ID:
 * the machine says whether this is its first check of the week or month, so
 * active installs can be counted without recognising anyone.
 *
 * Nothing is sent before someone has been told (`TOLD_MESSAGE`), when
 * `updateCheck` is off in the config, or when `DO_NOT_TRACK` is set.
 */
export interface CheckPayload {
  version: string;
  os: string;
  from: CheckSource;
  firstThisWeek: boolean;
  firstThisMonth: boolean;
}

/** Which of the two asked: a terminal command or the menubar app. */
export type CheckSource = "cli" | "app";

export const UPDATE_CHECK_FILE = "update-check.json";
const DEFAULT_URL = "https://pmdr.app/api/version";
const TIMEOUT_MS = 5_000;
const RETRY_AFTER_MS = 60 * 60_000;
const VERSION = /^\d+\.\d+\.\d+$/;

export const TOLD_MESSAGE = [
  "pmdr now checks for updates once a day. The check is counted anonymously: it",
  "sends the version, your OS and whether it's the first this week or month.",
  "Turn it off with `pmdr config set updateCheck off`.",
  "Details: https://github.com/arielbk/pmdr#what-pmdr-sends",
].join("\n");

/** What this machine remembers between checks. Days are UTC, `YYYY-MM-DD`. */
export interface UpdateCheckState {
  /** When `TOLD_MESSAGE` was shown. Nothing is counted before this is set. */
  toldAt?: number;
  attemptedAt?: number;
  /** The day of the last counted check. */
  countedOn?: string;
  checkedAt?: number;
  latest?: string;
  /** The day the update notice was last shown in a terminal. */
  noticedOn?: string;
  /** The day the installed app was last compared with the CLI. */
  appComparedOn?: string;
}

export function createUpdateCheckStore(
  stateDir: string = join(homedir(), ".local", "state", "pmdr"),
) {
  const file = join(stateDir, UPDATE_CHECK_FILE);

  function read(): UpdateCheckState {
    let raw: unknown;
    try {
      raw = JSON.parse(readFileSync(file, "utf8"));
    } catch {
      return {};
    }
    if (!raw || typeof raw !== "object" || Array.isArray(raw)) return {};
    const {
      toldAt,
      attemptedAt,
      countedOn,
      checkedAt,
      latest,
      noticedOn,
      appComparedOn,
    } = raw as Record<string, unknown>;
    const num = (v: unknown) => (typeof v === "number" ? v : undefined);
    const day = (v: unknown) =>
      typeof v === "string" && /^\d{4}-\d{2}-\d{2}$/.test(v) ? v : undefined;
    return {
      toldAt: num(toldAt),
      attemptedAt: num(attemptedAt),
      countedOn: day(countedOn),
      checkedAt: num(checkedAt),
      latest:
        typeof latest === "string" && VERSION.test(latest) ? latest : undefined,
      noticedOn: day(noticedOn),
      appComparedOn: day(appComparedOn),
    };
  }

  return {
    read,
    update(changes: UpdateCheckState): void {
      mkdirSync(stateDir, { recursive: true });
      const tmpFile = `${file}.${process.pid}.tmp`;
      const next = { ...read(), ...changes };
      writeFileSync(tmpFile, `${JSON.stringify(next, null, 2)}\n`, "utf8");
      renameSync(tmpFile, file);
    },
  };
}

type Store = ReturnType<typeof createUpdateCheckStore>;

export function utcDay(now: number): string {
  return new Date(now).toISOString().slice(0, 10);
}

/** The Monday of the week `day` falls in, so two days compare by week. */
function weekOf(day: string): string {
  const at = Date.parse(`${day}T00:00:00Z`);
  const sinceMonday = (new Date(at).getUTCDay() + 6) % 7;
  return utcDay(at - sinceMonday * 86_400_000);
}

export function firstChecks(
  countedOn: string | undefined,
  today: string,
): Pick<CheckPayload, "firstThisWeek" | "firstThisMonth"> {
  return {
    firstThisWeek:
      countedOn === undefined || weekOf(countedOn) !== weekOf(today),
    firstThisMonth:
      countedOn === undefined || countedOn.slice(0, 7) !== today.slice(0, 7),
  };
}

/** Due once a day, and no more than once an hour while checks are failing. */
export function isCheckDue(state: UpdateCheckState, now: number): boolean {
  if (state.toldAt === undefined) return false;
  if (state.countedOn === utcDay(now)) return false;
  // `abs`, so a clock that was once set ahead doesn't stop checks for good.
  return (
    state.attemptedAt === undefined ||
    Math.abs(now - state.attemptedAt) >= RETRY_AFTER_MS
  );
}

/** Off in the config, or by the cross-tool `DO_NOT_TRACK` convention. */
export function isUpdateCheckEnabled(
  configDir: string = defaultConfigDir(),
  env: NodeJS.ProcessEnv = process.env,
): boolean {
  const dnt = env.DO_NOT_TRACK?.trim().toLowerCase();
  if (dnt && dnt !== "0" && dnt !== "false") return false;
  let text: string;
  try {
    text = readFileSync(join(configDir, "config.json"), "utf8");
  } catch (error) {
    return (error as NodeJS.ErrnoException).code === "ENOENT";
  }
  try {
    const value = (JSON.parse(text) as { updateCheck?: unknown } | null)
      ?.updateCheck;
    return value === undefined || value === true;
  } catch {
    // Unreadable, so it might say no. Not checking is the safe reading.
    return false;
  }
}

export interface UpdateReport {
  enabled: boolean;
  current: string;
  latest: string | null;
  updateAvailable: boolean;
  /** Epoch ms of the last answer from the server. */
  checkedAt: number | null;
}

export interface UpdateCheckDeps {
  store: Store;
  current: string;
  enabled: boolean;
  now: number;
  os?: string;
  url?: string;
  fetch?: typeof fetch;
}

function report(deps: UpdateCheckDeps): UpdateReport {
  const { latest, checkedAt } = deps.enabled ? deps.store.read() : {};
  return {
    enabled: deps.enabled,
    current: deps.current,
    latest: latest ?? null,
    updateAvailable:
      latest !== undefined && compareVersions(latest, deps.current) > 0,
    checkedAt: checkedAt ?? null,
  };
}

/**
 * Asks the server for the latest version and remembers the answer. With
 * `ifDue`, only when a check is due; otherwise the last answer is reported.
 * Throws when the server can't be reached.
 */
export async function checkForUpdate(
  options: { ifDue: boolean; from: CheckSource },
  deps: UpdateCheckDeps,
): Promise<UpdateReport> {
  if (!deps.enabled) return report(deps);

  const state = deps.store.read();
  if (options.ifDue && !isCheckDue(state, deps.now)) return report(deps);

  const today = utcDay(deps.now);
  const counted = state.toldAt !== undefined && state.countedOn !== today;
  const payload: CheckPayload = {
    version: deps.current,
    os: deps.os ?? process.platform,
    from: options.from,
    ...firstChecks(state.countedOn, today),
  };

  // Written first, so the app and a terminal don't both check at once.
  deps.store.update({ attemptedAt: deps.now });
  const res = await (deps.fetch ?? fetch)(
    deps.url ?? process.env.PMDR_UPDATE_URL ?? DEFAULT_URL,
    {
      // A GET only asks. It is never counted.
      ...(counted
        ? {
            method: "POST",
            headers: { "content-type": "application/json" },
            body: JSON.stringify(payload),
          }
        : { method: "GET" }),
      signal: AbortSignal.timeout(TIMEOUT_MS),
    },
  );
  if (!res.ok) throw new Error(`the server answered ${res.status}`);
  const { latest } = (await res.json()) as { latest?: unknown };
  if (typeof latest !== "string" || !VERSION.test(latest)) {
    throw new Error("the server sent no version");
  }

  deps.store.update({
    latest,
    checkedAt: deps.now,
    ...(counted ? { countedOn: today } : {}),
  });
  return report(deps);
}

export interface AvailableUpdate {
  /** The version `command` gets you to. */
  version: string;
  command: string;
  /** Whether that is `pmdr update`, which the menubar app can run itself. */
  automatic: boolean;
  /** The sentence shown in a terminal. */
  notice: string;
}

const UPDATE_COMMAND = "pmdr update";

/**
 * What there is to update on this machine: the CLI, or a menubar app older
 * than the one the CLI carries (someone updated only the first half).
 */
export function findUpdate(inputs: {
  current: string;
  latest: string | null;
  install: CliInstall;
  app: AppInstallState | null;
}): AvailableUpdate | null {
  const { current, latest, install, app } = inputs;

  // A linked copy is updated in its repo, so there is nothing to offer here.
  if (
    latest !== null &&
    install.kind !== "linked" &&
    compareVersions(latest, current) > 0
  ) {
    const automatic = install.kind === "managed" && install.blocked === null;
    const manual = app?.installedVersion
      ? `${install.manualCommand} && pmdr app install`
      : install.manualCommand;
    const command = automatic ? UPDATE_COMMAND : manual;
    return {
      version: latest,
      command,
      automatic,
      notice: `pmdr ${latest} is available (you have ${current}). ${
        automatic ? `Run \`${command}\`.` : `Update with:\n  ${command}`
      }`,
    };
  }

  if (app?.install === "stale" && app.bundledVersion !== null) {
    return {
      version: app.bundledVersion,
      command: UPDATE_COMMAND,
      automatic: true,
      notice: `The menubar app is still ${app.installedVersion}; ${app.bundledVersion} is ready to install. Run \`${UPDATE_COMMAND}\`.`,
    };
  }
  return null;
}

export interface CommandStartInputs {
  isTty: boolean;
  rawArgs: string[];
  enabled: boolean;
  state: UpdateCheckState;
  current: string;
  now: number;
}

export interface CommandStartPlan {
  /** Say that checks happen. No check runs on the same command. */
  tell: boolean;
  /** Mention a newer CLI, at most once a day. */
  notice: boolean;
  /** See whether the app is behind the CLI, at most once a day. */
  compareApp: boolean;
  /** Start a check in the background. */
  check: boolean;
}

const NOTHING: CommandStartPlan = {
  tell: false,
  notice: false,
  compareApp: false,
  check: false,
};
const QUIET_FLAGS = new Set(["-h", "--help", "-v", "--version"]);

/**
 * What to do about updates as a command starts. Pure, because a stray line in
 * a script's or agent's output is the failure that matters here: anything not
 * typed by a person at a terminal gets nothing, and triggers nothing.
 */
export function planCommandStart(inputs: CommandStartInputs): CommandStartPlan {
  const { rawArgs, state, now } = inputs;
  if (!inputs.isTty || !inputs.enabled) return NOTHING;
  if (
    rawArgs.some(
      (arg) =>
        QUIET_FLAGS.has(arg) || arg === "--json" || arg.startsWith("--json="),
    )
  ) {
    return NOTHING;
  }
  if (state.toldAt === undefined) return { ...NOTHING, tell: true };
  // These do their own checking and reporting.
  if (rawArgs[0] === "update-check" || rawArgs[0] === "update") return NOTHING;

  const today = utcDay(now);
  const mayNotice = state.noticedOn !== today;
  const isNewer =
    state.latest !== undefined &&
    compareVersions(state.latest, inputs.current) > 0;
  return {
    tell: false,
    notice: mayNotice && isNewer,
    compareApp:
      mayNotice &&
      state.appComparedOn !== today &&
      // Already about the app.
      rawArgs[0] !== "app" &&
      rawArgs[0] !== "setup",
    check: isCheckDue(state, now),
  };
}
