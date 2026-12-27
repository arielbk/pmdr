import { describe, expect, it } from "vitest";
import { detectCliInstall } from "../cli-install.js";

const detect = (
  root: string,
  entry = root,
  overrides: Partial<Parameters<typeof detectCliInstall>[0]> = {},
) =>
  detectCliInstall({
    root,
    entry,
    exists: () => true,
    writable: () => true,
    ...overrides,
  });

describe("detectCliInstall", () => {
  it.each([
    ["/opt/homebrew", "homebrew"],
    ["/Users/a/.local/share/fnm/node-versions/v24.0.0/installation", "fnm"],
    ["/Users/a/.nvm/versions/node/v22.0.0", "nvm"],
  ])("updates npm's copy under %s with its own npm", (prefix) => {
    expect(
      detect(`${prefix}/lib/node_modules/@pmdr/cli`, `${prefix}/bin/pmdr`),
    ).toMatchObject({
      kind: "managed",
      manager: "npm",
      blocked: null,
      update: {
        command: `${prefix}/bin/npm`,
        args: ["install", "-g", "--prefix", prefix, "@pmdr/cli@latest"],
      },
      launcher: { path: `${prefix}/bin/pmdr` },
    });
  });

  it("falls back to npm on PATH for a custom prefix", () => {
    const install = detect("/Users/a/.npm-global/lib/node_modules/@pmdr/cli", "", {
      exists: (path) => !path.endsWith("/npm"),
    });
    expect(install).toMatchObject({ update: { command: "npm" } });
  });

  it("says when npm's directory needs other rights", () => {
    expect(
      detect("/usr/local/lib/node_modules/@pmdr/cli", "", { writable: () => false }),
    ).toMatchObject({
      blocked: expect.stringContaining("/usr/local"),
      manualCommand: "sudo npm install -g @pmdr/cli@latest",
    });
  });

  it("knows pnpm's and bun's global directories", () => {
    expect(
      detect(
        "/Users/a/Library/pnpm/global/5/.pnpm/@pmdr+cli@0.8.0/node_modules/@pmdr/cli",
      ),
    ).toMatchObject({ manager: "pnpm" });
    // A shared store: only the path it was started from says it is global.
    expect(
      detect(
        "/Users/a/Library/pnpm/store/v11/links/@pmdr/cli/0.8.0/abc/node_modules/@pmdr/cli",
        "/Users/a/Library/pnpm/global/v11/abc/node_modules/@pmdr/cli/dist/index.js",
      ),
    ).toMatchObject({ manager: "pnpm" });
    expect(
      detect("/Users/a/.bun/install/global/node_modules/@pmdr/cli"),
    ).toMatchObject({ manager: "bun" });
  });

  it("does not guess about npx, a project's own copy, or anything else", () => {
    for (const root of [
      "/Users/a/.npm/_npx/abc/node_modules/@pmdr/cli",
      "/Users/a/project/node_modules/@pmdr/cli",
      "/Users/a/.volta/tools/image/packages/x/node_modules/@pmdr/cli",
      "C:\\Users\\a\\AppData\\Roaming\\npm\\node_modules\\@pmdr\\cli",
    ]) {
      expect(detect(root).kind).toBe("unknown");
    }
  });

  it("recognises a linked checkout, however it was linked", () => {
    expect(
      detect("/Users/a/pmdr/apps/cli", "/Users/a/Library/pnpm/global/5/node_modules/@pmdr/cli/dist/index.js"),
    ).toEqual({ kind: "linked", root: "/Users/a/pmdr/apps/cli" });
  });
});
