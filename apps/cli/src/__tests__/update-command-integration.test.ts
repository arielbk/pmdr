import { execFileSync, spawnSync } from "node:child_process";
import {
  chmodSync,
  copyFileSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  realpathSync,
  symlinkSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { beforeAll, beforeEach, describe, expect, it } from "vitest";
import type { UpdateResult } from "../updater.js";
import { ensureCliBuilt } from "./helpers/built-cli.js";

/**
 * The real binary in a stand-in for npm's global directory, next to a stand-in
 * for npm that "installs" by changing the version in place.
 */
describe("pmdr update", () => {
  let built: string;
  let prefix: string;
  let home: string;
  let root: string;

  beforeAll(() => {
    built = ensureCliBuilt();
  });

  beforeEach(() => {
    prefix = realpathSync(mkdtempSync(join(tmpdir(), "pmdr-update-prefix-")));
    home = mkdtempSync(join(tmpdir(), "pmdr-update-home-"));
    root = join(prefix, "lib/node_modules/@pmdr/cli");
    mkdirSync(join(root, "dist"), { recursive: true });
    mkdirSync(join(prefix, "bin"));
    copyFileSync(built, join(root, "dist/index.js"));
    chmodSync(join(root, "dist/index.js"), 0o755);
    symlinkSync(join(dirname(dirname(built)), "node_modules"), join(root, "node_modules"));
    symlinkSync(join(root, "dist/index.js"), join(prefix, "bin/pmdr"));
    setCli("1.0.0");
    fakeNpm("1.1.0");
  });

  const setCli = (version: string) =>
    writeFileSync(
      join(root, "package.json"),
      JSON.stringify({ name: "@pmdr/cli", version, type: "module" }),
    );

  function fakeNpm(version: string, exit = 0) {
    writeFileSync(
      join(prefix, "bin/npm"),
      `#!/bin/sh
echo "$@" >> "${prefix}/npm-calls"
echo "npm says hello" >&2
[ ${exit} = 0 ] || exit ${exit}
printf '{"name":"@pmdr/cli","version":"${version}","type":"module"}' > "${root}/package.json"
`,
      { mode: 0o755 },
    );
  }

  const npmCalls = () => {
    try {
      return readFileSync(join(prefix, "npm-calls"), "utf8").trim().split("\n");
    } catch {
      return [];
    }
  };

  /** Checks are off, so npm is the one that knows the latest version. */
  function pmdr(...args: string[]) {
    return spawnSync(join(prefix, "bin/pmdr"), args, {
      encoding: "utf8",
      env: {
        PATH: `${dirname(process.execPath)}:/usr/bin:/bin`,
        HOME: home,
        XDG_CONFIG_HOME: join(home, ".config"),
        DO_NOT_TRACK: "1",
      },
    });
  }
  const update = () => {
    const run = pmdr("update", "--json");
    return { ...run, result: JSON.parse(run.stdout) as UpdateResult };
  };

  it("updates the copy that is running, and nothing on a second go", () => {
    expect(update()).toMatchObject({
      status: 0,
      result: {
        ok: true,
        version: "1.1.0",
        cli: { from: "1.0.0", to: "1.1.0" },
        app: null,
      },
    });
    expect(npmCalls()).toEqual([`install -g --prefix ${prefix} @pmdr/cli@latest`]);
    expect(pmdr("--version").stdout.trim()).toBe("1.1.0");
    expect(pmdr("update").stdout.trim()).toBe("pmdr 1.1.0 is up to date.");
  });

  it("passes on what npm said when it fails, with the command to run", () => {
    fakeNpm("1.1.0", 1);
    const run = pmdr("update");
    expect(run.status).toBe(1);
    expect(run.stderr).toContain("npm says hello");
    expect(run.stderr).toContain("npm install -g @pmdr/cli@latest");
    expect(pmdr("--version").stdout.trim()).toBe("1.0.0");
  });

  describe.runIf(process.platform === "darwin")("with the menubar app", () => {
    const plist = (version: string) =>
      `<?xml version="1.0"?><plist version="1.0"><dict><key>CFBundleShortVersionString</key><string>${version}</string></dict></plist>`;
    const makeApp = (parent: string, version: string) => {
      mkdirSync(join(parent, "pmdr.app/Contents"), { recursive: true });
      writeFileSync(join(parent, "pmdr.app/Contents/Info.plist"), plist(version));
    };

    beforeEach(() => {
      const staging = mkdtempSync(join(tmpdir(), "pmdr-update-app-"));
      makeApp(staging, "1.1.0");
      mkdirSync(join(root, "bundled-app"));
      execFileSync("/usr/bin/ditto", [
        "-c", "-k", "--keepParent",
        join(staging, "pmdr.app"),
        join(root, "bundled-app/pmdr-app.zip"),
      ]);
      writeFileSync(join(root, "bundled-app/pmdr-app.json"), '{"version":"1.1.0"}');
    });

    it("updates both halves", () => {
      makeApp(join(home, "Applications"), "1.0.0");
      expect(update().result).toMatchObject({
        ok: true,
        cli: { to: "1.1.0" },
        app: { from: "1.0.0", to: "1.1.0" },
      });
      expect(JSON.parse(pmdr("app", "status", "--json").stdout)).toMatchObject({
        install: "current",
        installedVersion: "1.1.0",
        running: false,
      });
    });

    it("catches up an app that was left behind", () => {
      setCli("1.1.0");
      makeApp(join(home, "Applications"), "0.3.2");
      expect(update().result).toMatchObject({
        ok: true,
        cli: null,
        app: { from: "0.3.2", to: "1.1.0" },
      });
    });

    it("sees the app running when the app is what started pmdr", () => {
      makeApp(join(home, "Applications"), "1.0.0");
      const binary = join(home, "Applications/pmdr.app/Contents/MacOS/pmdr");
      mkdirSync(dirname(binary));
      // The trailing `:` keeps the shell as the parent instead of exec-ing.
      writeFileSync(binary, `"${prefix}/bin/pmdr" app status --json\n:\n`);
      const { stdout } = spawnSync("/bin/sh", [binary], {
        encoding: "utf8",
        env: { PATH: `${dirname(process.execPath)}:/usr/bin:/bin`, HOME: home },
      });
      expect(JSON.parse(stdout).running).toBe(true);
      expect(JSON.parse(pmdr("app", "status", "--json").stdout).running).toBe(false);
    });

    it("doesn't install an app nobody asked for", () => {
      expect(update().result.app).toBeNull();
      expect(JSON.parse(pmdr("app", "status", "--json").stdout).install).toBe("absent");
    });
  });
});
