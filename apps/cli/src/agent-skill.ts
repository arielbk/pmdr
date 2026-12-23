import { spawnSync } from "node:child_process";
import { existsSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";

/** The command reference: teaches an agent to drive this CLI. */
export const SKILL_NAME = "pmdr-cli";

/** Answers "set up pmdr for me": asks how someone works, then adds what fits. */
export const SETUP_SKILL_NAME = "set-up-pmdr";

/**
 * What setup installs, by folder name in an agent's skills directory. Only the
 * two that everything else hangs off: the rest of the repo's skills are for
 * `set-up-pmdr` to add once it knows what someone wants.
 */
export const SETUP_SKILLS = [SKILL_NAME, SETUP_SKILL_NAME];

/** Where `skills add` fetches it from — this repo, under `skills/`. */
export const SKILL_SOURCE = "arielbk/pmdr";

/**
 * The command to put in front of a human — in the README, and in setup's own
 * prompt. Deliberately the short interactive form: someone typing it themselves
 * should get the installer's own agent picker, not our opinion about scope.
 */
export const SKILL_ADD_HINT = `npx skills add ${SKILL_SOURCE}`;

/** The same install with nothing to answer, for where there is no terminal. */
export const SKILL_ADD_SCRIPT_HINT = `npx ${skillAddArgs().join(" ")}`;

/** The command that re-syncs the installed skills. */
export const SKILL_UPDATE_HINT = `npx skills update ${SETUP_SKILLS.join(" ")}`;

/**
 * The non-interactive form, for setup. `-g` because the skill documents the
 * globally installed `pmdr` rather than any one checkout; `-s` with names,
 * so that shipping another skill in the repo cannot widen what setup installs.
 * Both `-y`s are load-bearing and different — the first is npx's "don't ask
 * before fetching", the second is the installer's "don't ask about scope".
 * Miss either and the child blocks on a prompt hidden behind our own.
 */
export function skillAddArgs(): string[] {
  return ["-y", "skills", "add", SKILL_SOURCE, "-g", "-s", ...SETUP_SKILLS, "-y"];
}

/**
 * Where the skill stands on this machine. Neither `no-agent` nor `unavailable`
 * is a failure. `no-agent` is the common case of someone who does not use
 * coding agents, or uses one whose directory `agentDirs` does not know.
 */
export interface SkillInstallState {
  install: "installed" | "installable" | "no-agent" | "unavailable";
  installedPath: string | null;
  /** Why nothing can be offered. Human-readable, and null when it can be. */
  reason: string | null;
}

/** The three filesystem facts the decision needs, and nothing else. */
export interface SkillProbeResult {
  /** Where `pmdr-cli` is, but only once every skill setup installs is there. */
  installedPath: string | null;
  /** An agent directory exists, so there is somewhere to install to. */
  agentDirPresent: boolean;
  /** `npx` is on PATH, so the installer can actually be run. */
  npxPresent: boolean;
}

export function deriveSkillState(probe: SkillProbeResult): SkillInstallState {
  if (probe.installedPath !== null) {
    return {
      install: "installed",
      installedPath: probe.installedPath,
      reason: null,
    };
  }
  if (!probe.agentDirPresent) {
    return {
      install: "no-agent",
      installedPath: null,
      reason: "no agent skills directory on this machine",
    };
  }
  if (!probe.npxPresent) {
    return {
      install: "unavailable",
      installedPath: null,
      reason: "npx is not on PATH",
    };
  }
  return { install: "installable", installedPath: null, reason: null };
}

/**
 * Agent directories worth looking in. `.claude` and `.codex` tell us those
 * agents exist before they have any skills; `.agents` is the universal skills
 * directory and the canonical global install location used by `skills add`.
 */
export function agentDirs(home: string): string[] {
  return [join(home, ".claude"), join(home, ".codex"), join(home, ".agents")];
}

export function skillDirs(home: string, name: string = SKILL_NAME): string[] {
  return agentDirs(home).map((dir) => join(dir, "skills", name));
}

/**
 * Look for `command` in PATH without spawning anything. Setup runs on someone's
 * first pomodoro; paying for a subprocess just to find out whether we may offer
 * an optional extra is the wrong trade.
 */
function onPath(
  command: string,
  pathValue: string,
  exists: (path: string) => boolean,
): boolean {
  return pathValue
    .split(":")
    .filter((dir) => dir.length > 0)
    .some((dir) => exists(join(dir, command)));
}

export interface AgentSkill {
  state(): SkillInstallState;
  /**
   * Runs the installer with its output going straight to the terminal. Nothing
   * is captured: this reaches the network and takes a few seconds, and a silent
   * stall is worse than borrowing the installer's own progress reporting.
   */
  install(): SkillInstallResult;
}

export type SkillInstallResult =
  | { ok: true }
  /** `gitMissing`: retrying will fail the same way until git is installed. */
  | { ok: false; gitMissing: boolean };

export interface AgentSkillDeps {
  home?: string;
  path?: string;
  exists?: (path: string) => boolean;
  /** Run `npx` with `args`, inheriting stdio. Returns its exit code. */
  runNpx?: (args: string[]) => number;
  /** Whether git, which the installer clones with, can actually be run. */
  gitWorks?: () => boolean;
}

function runNpxInherited(args: string[]): number {
  const result = spawnSync("npx", args, { stdio: "inherit" });
  if (result.error) return 1;
  return result.status ?? 1;
}

/**
 * Runs git rather than looking for it: a Mac without developer tools still has
 * a `/usr/bin/git`, which does nothing but offer to install them.
 */
function gitRuns(): boolean {
  return spawnSync("git", ["--version"], { stdio: "ignore" }).status === 0;
}

export function createAgentSkill(deps: AgentSkillDeps = {}): AgentSkill {
  const home = deps.home ?? homedir();
  const exists = deps.exists ?? existsSync;
  const pathValue = deps.path ?? process.env.PATH ?? "";
  const runNpx = deps.runNpx ?? runNpxInherited;
  const gitWorks = deps.gitWorks ?? gitRuns;

  return {
    state() {
      // Someone who set up before `set-up-pmdr` shipped has only the first
      // skill, so finding one is not enough: setup should offer them the other.
      const found = SETUP_SKILLS.map((name) =>
        skillDirs(home, name).find((dir) => exists(dir)),
      );
      return deriveSkillState({
        installedPath: found.every((dir) => dir !== undefined)
          ? (found[0] ?? null)
          : null,
        agentDirPresent: agentDirs(home).some((dir) => exists(dir)),
        npxPresent: onPath("npx", pathValue, exists),
      });
    },

    install() {
      if (runNpx(skillAddArgs()) === 0) return { ok: true };
      return { ok: false, gitMissing: !gitWorks() };
    },
  };
}
