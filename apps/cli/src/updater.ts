import { spawn } from "node:child_process";
import { delimiter, dirname, join } from "node:path";
import { compareVersions } from "./app-status.js";
import type { CliInstall, Invocation } from "./cli-install.js";

export interface ExecResult {
  /** Null when the program could not be started or was killed. */
  code: number | null;
  stdout: string;
  /** What to tell someone when it failed. */
  detail: string;
}

export interface ExecOptions {
  /** Let the person see its output as it goes, when there is a terminal. */
  show?: boolean;
  /** Keep going even if pmdr itself is stopped. */
  detached?: boolean;
}

export type Exec = (
  invocation: Invocation,
  options?: ExecOptions,
) => Promise<ExecResult>;

export interface UpdateDeps {
  current: string;
  install: CliInstall;
  /** Runs this same copy of pmdr. */
  self: Invocation;
  /** Null when it isn't known, because checks are off or the server is away. */
  latest: string | null;
  isMac: boolean;
  exec: Exec;
  say: (line: string) => void;
}

export interface VersionChange {
  from: string;
  to: string;
}

export interface UpdateResult {
  ok: boolean;
  /** What changed. Null for a half that was already current, or isn't there. */
  cli: VersionChange | null;
  app: VersionChange | null;
  /** The CLI's version now. */
  version: string;
  /** Why it stopped, or why the CLI was left alone. */
  message: string | null;
  /** What to run by hand instead, when there is something. */
  command: string | null;
}

/**
 * Updates the CLI through whatever installed it, then the menubar app from the
 * zip the updated CLI carries. The app is only touched if it is installed, and
 * only restarted if it was running.
 */
export async function runUpdate(deps: UpdateDeps): Promise<UpdateResult> {
  const { current, install, latest, exec, say } = deps;
  const result: UpdateResult = {
    ok: true,
    cli: null,
    app: null,
    version: current,
    message: null,
    command: null,
  };
  const stop = (message: string, command: string | null): UpdateResult => ({
    ...result,
    ok: false,
    message,
    command,
  });

  let pmdr = deps.self;
  const mayBeBehind = latest === null || compareVersions(latest, current) > 0;

  if (mayBeBehind && install.kind === "linked") {
    result.message = `The CLI is linked to ${install.root}. Pull and rebuild there to update it.`;
  } else if (mayBeBehind && install.kind === "unknown") {
    return stop(
      "Couldn't tell how pmdr was installed, so it can't update itself.",
      install.manualCommand,
    );
  } else if (mayBeBehind && install.kind === "managed") {
    if (install.blocked) return stop(install.blocked, install.manualCommand);

    say(
      latest
        ? `Updating pmdr ${current} to ${latest} with ${install.manager}…`
        : `Asking ${install.manager} for the latest pmdr…`,
    );
    const installed = await exec(install.update, { show: true });
    if (installed.code !== 0) {
      return stop(
        `${install.manager} couldn't update pmdr. ${installed.detail}`.trim(),
        install.manualCommand,
      );
    }

    const launcher = await findLauncher(install, exec);
    const now = launcher && (await versionOf(launcher, exec));
    if (!launcher || !now) {
      return stop(
        `${install.manager} finished, but the updated pmdr couldn't be found.`,
        install.manualCommand,
      );
    }
    result.version = now;
    if (compareVersions(now, current) !== 0) {
      result.cli = { from: current, to: now };
    }
    // For example a registry mirror or a minimum release age holding it back.
    if (latest && compareVersions(now, latest) < 0) {
      return stop(
        `${install.manager} finished, but installed ${now} instead of ${latest}. The new version may not have reached it yet; try again later.`,
        install.manualCommand,
      );
    }
    pmdr = launcher;
  }

  if (!deps.isMac) return result;
  return updateApp(result, pmdr, exec, say);
}

/**
 * Goes through the updated `pmdr`, not this process: the new app is in the new
 * package, which this process was started before.
 */
async function updateApp(
  result: UpdateResult,
  pmdr: Invocation,
  exec: Exec,
  say: (line: string) => void,
): Promise<UpdateResult> {
  const command = "pmdr app install";
  const fail = (message: string): UpdateResult => ({
    ...result,
    ok: false,
    message,
    command,
  });

  const asked = await exec(withArgs(pmdr, ["app", "status", "--json"]));
  const status = parseAppStatus(asked);
  if (!status) return fail("Couldn't check the menubar app.");
  if (status.install !== "stale") return result;

  const { installedVersion: from, bundledVersion: to } = status;
  say(`Updating the menubar app ${from} to ${to}…`);
  const installed = await exec(
    withArgs(pmdr, ["app", "install", ...(status.running ? [] : ["--no-launch"])]),
    // The app may be what started this. It quits partway through, and launchd
    // may then stop everything the app started, so the swap stands alone.
    { detached: true },
  );
  if (installed.code !== 0) {
    return fail(`The menubar app couldn't be updated. ${installed.detail}`.trim());
  }
  return { ...result, app: { from, to } };
}

function withArgs(invocation: Invocation, args: string[]): Invocation {
  return { ...invocation, args: [...invocation.args, ...args] };
}

async function findLauncher(
  install: Extract<CliInstall, { kind: "managed" }>,
  exec: Exec,
): Promise<Invocation | null> {
  if ("path" in install.launcher) {
    return { command: install.launcher.path, args: [] };
  }
  const { code, stdout } = await exec(install.launcher.binDir);
  const dir = stdout.trim();
  return code === 0 && dir ? { command: join(dir, "pmdr"), args: [] } : null;
}

async function versionOf(pmdr: Invocation, exec: Exec): Promise<string | null> {
  const { code, stdout } = await exec(withArgs(pmdr, ["--version"]));
  return code === 0 ? (stdout.match(/\d+\.\d+\.\d+/)?.[0] ?? null) : null;
}

interface InstalledAppStatus {
  install: string;
  installedVersion: string;
  bundledVersion: string;
  running: boolean;
}

function parseAppStatus({ code, stdout }: ExecResult): InstalledAppStatus | null {
  if (code !== 0) return null;
  try {
    const parsed = JSON.parse(stdout) as InstalledAppStatus;
    return typeof parsed.install === "string" ? parsed : null;
  } catch {
    return null;
  }
}

export function formatUpdateResult(result: UpdateResult): string {
  const lines: string[] = [];
  if (result.cli) lines.push(`pmdr is now ${result.cli.to}.`);
  if (result.app) lines.push(`The menubar app is now ${result.app.to}.`);
  if (result.message) lines.push(result.message);
  if (result.command) lines.push(`Run this instead:\n  ${result.command}`);
  return lines.length > 0
    ? lines.join("\n")
    : `pmdr ${result.version} is up to date.`;
}

const DETAIL_LINES = 8;

export function createExec(env: NodeJS.ProcessEnv = process.env): Exec {
  // npm, pnpm and pmdr's own launcher all look for `node` on PATH. The menubar
  // app may have started us with a PATH that doesn't have it.
  const path = [env.PATH, dirname(process.execPath)]
    .filter(Boolean)
    .join(delimiter);

  return ({ command, args }, options = {}) =>
    new Promise((done) => {
      const inherit = options.show === true && process.stderr.isTTY === true;
      const child = spawn(command, args, {
        env: { ...env, PATH: path },
        detached: options.detached === true,
        // Everything shown goes to stderr, so `--json` stays readable.
        stdio: inherit ? ["ignore", 2, 2] : ["ignore", "pipe", "pipe"],
      });
      let stdout = "";
      let stderr = "";
      child.stdout?.on("data", (chunk) => (stdout += chunk));
      child.stderr?.on("data", (chunk) => (stderr += chunk));
      child.on("error", (error) =>
        done({ code: null, stdout, detail: error.message }),
      );
      child.on("close", (code) =>
        done({
          code,
          stdout,
          detail: stderr.trim().split("\n").slice(-DETAIL_LINES).join("\n"),
        }),
      );
    });
}
