import { accessSync, constants, existsSync, realpathSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const PACKAGE = "@pmdr/cli";

/** A program and its arguments, run without a shell. */
export interface Invocation {
  command: string;
  args: string[];
}

/**
 * How this copy of the CLI got here, which decides how it can be updated.
 * Only the layouts we are sure of are `managed`: guessing wrong would install
 * a second pmdr next to the one being used.
 */
export type CliInstall =
  | {
      kind: "managed";
      manager: "npm" | "pnpm" | "bun";
      update: Invocation;
      /** Asks where the updated `pmdr` is, or names it when that is fixed. */
      launcher: { path: string } | { binDir: Invocation };
      /** Set when updating would need rights this user doesn't have. */
      blocked: string | null;
      manualCommand: string;
    }
  /** `npm link` or a checkout: the files belong to a repo, not to npm. */
  | { kind: "linked"; root: string }
  | { kind: "unknown"; manualCommand: string };

export interface CliInstallInputs {
  /** The package directory with symlinks resolved. */
  root: string;
  /** The path pmdr was started as, symlinks intact. */
  entry: string;
  exists?: (path: string) => boolean;
  writable?: (path: string) => boolean;
}

const NPM_COMMAND = `npm install -g ${PACKAGE}@latest`;

export function detectCliInstall(inputs: CliInstallInputs): CliInstall {
  const exists = inputs.exists ?? existsSync;
  const writable = inputs.writable ?? isWritable;
  const root = inputs.root.replaceAll("\\", "/");
  const entry = inputs.entry.replaceAll("\\", "/");

  if (!root.endsWith(`/node_modules/${PACKAGE}`)) {
    return { kind: "linked", root: inputs.root };
  }

  if ([root, entry].some((path) => path.includes("/pnpm/global/"))) {
    return {
      kind: "managed",
      manager: "pnpm",
      update: { command: "pnpm", args: ["add", "-g", `${PACKAGE}@latest`] },
      launcher: { binDir: { command: "pnpm", args: ["bin", "-g"] } },
      blocked: null,
      manualCommand: `pnpm add -g ${PACKAGE}@latest`,
    };
  }

  if (root.includes("/install/global/node_modules/") && root.includes("bun")) {
    return {
      kind: "managed",
      manager: "bun",
      update: { command: "bun", args: ["add", "-g", `${PACKAGE}@latest`] },
      launcher: { binDir: { command: "bun", args: ["pm", "bin", "-g"] } },
      blocked: null,
      manualCommand: `bun add -g ${PACKAGE}@latest`,
    };
  }

  // npm's global layout everywhere but Windows, whatever installed Node. The
  // prefix is passed on so this copy is the one updated, even when the `npm`
  // on PATH belongs to another Node version.
  const prefix = root.match(/^(.+)\/lib\/node_modules\/@pmdr\/cli$/)?.[1];
  if (prefix && exists(join(prefix, "bin", "pmdr"))) {
    const ownNpm = join(prefix, "bin", "npm");
    const canWrite = writable(dirname(root)) && writable(join(prefix, "bin"));
    return {
      kind: "managed",
      manager: "npm",
      update: {
        command: exists(ownNpm) ? ownNpm : "npm",
        args: ["install", "-g", "--prefix", prefix, `${PACKAGE}@latest`],
      },
      launcher: { path: join(prefix, "bin", "pmdr") },
      blocked: canWrite ? null : `${prefix} isn't writable by your user`,
      manualCommand: canWrite ? NPM_COMMAND : `sudo ${NPM_COMMAND}`,
    };
  }

  return { kind: "unknown", manualCommand: NPM_COMMAND };
}

function isWritable(path: string): boolean {
  try {
    accessSync(path, constants.W_OK);
    return true;
  } catch {
    return false;
  }
}

/** This process's own install. `src/` and `dist/` both sit under the root. */
export function ownCliInstall(): CliInstall {
  const here = realpathSync(fileURLToPath(import.meta.url));
  return detectCliInstall({
    root: dirname(dirname(here)),
    entry: process.argv[1] ?? here,
  });
}
