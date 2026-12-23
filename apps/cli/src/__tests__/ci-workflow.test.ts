import { describe, it, expect } from "vitest";
import { readdirSync, readFileSync } from "node:fs";
import { resolve } from "node:path";

const repoRoot = resolve(import.meta.dirname, "../../../..");
const read = (path: string) => readFileSync(resolve(repoRoot, path), "utf8");

describe("CI and release workflows", () => {
  it("never wait for a macOS runner", () => {
    const dir = ".github/workflows";
    for (const file of readdirSync(resolve(repoRoot, dir))) {
      expect(read(`${dir}/${file}`), file).not.toMatch(/runs-on:.*macos/);
    }
  });

  it("test, lint and type-check before publishing", () => {
    const checks = read(".github/workflows/checks.yml");
    expect(checks).toContain("pnpm --filter @pmdr/cli test");
    expect(checks).toContain("pnpm lint");
    expect(checks).toContain("pnpm check-types");

    const release = read(".github/workflows/release.yml");
    expect(release).toContain("uses: ./.github/workflows/checks.yml");
    expect(release).toContain("needs: [check, checks]");
  });

  it("publish the app that release:ship built and checked", () => {
    const ship = read("scripts/release-ship.sh");
    const steps = [
      "./scripts/build-menubar-zip.sh",
      "./scripts/verify-menubar-zip.sh",
      "test app-install-integration login-item",
      "gh release upload",
      "git push origin",
    ].map((step) => ship.indexOf(step));
    expect(steps).not.toContain(-1);
    expect(steps).toEqual([...steps].sort((a, b) => a - b));

    expect(read(".github/workflows/release.yml")).toContain("gh release download");
  });
});
