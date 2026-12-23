import { existsSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { renderPackageReadme } from "../package-readme.js";

const REPO_ROOT = join(__dirname, "../../../..");

describe("renderPackageReadme", () => {
  it("points images at the raw files on GitHub", () => {
    expect(
      renderPackageReadme('<img src="design/screenshots/hero.png" width="1">'),
    ).toBe(
      '<img src="https://raw.githubusercontent.com/arielbk/pmdr/main/design/screenshots/hero.png" width="1">',
    );
  });

  it("points relative links at the repo", () => {
    expect(renderPackageReadme("see [LICENSE](apps/cli/LICENSE).")).toBe(
      "see [LICENSE](https://github.com/arielbk/pmdr/blob/main/apps/cli/LICENSE).",
    );
  });

  it("leaves full URLs and in-page anchors alone", () => {
    const text = "[site](https://pmdr.app) and [agents](#for-agents)";

    expect(renderPackageReadme(text)).toBe(text);
  });

  it("leaves nothing relative in the real README, and links only to files that exist", () => {
    const source = readFileSync(join(REPO_ROOT, "README.md"), "utf8");
    const rendered = renderPackageReadme(source);
    const targets = [
      ...rendered.matchAll(/\]\(([^)]+)\)|(?:src|href)="([^"]+)"/g),
    ].map((match) => (match[1] ?? match[2])!);

    expect(targets.length).toBeGreaterThan(0);
    for (const target of targets) {
      expect(target).toMatch(/^(https:\/\/|#)/);
      const path = /arielbk\/pmdr\/(?:blob\/)?main\/(.+)$/.exec(target)?.[1];
      if (path) expect(existsSync(join(REPO_ROOT, path)), path).toBe(true);
    }
  });
});
