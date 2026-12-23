import { describe, it, expect, beforeAll, beforeEach, afterEach } from "vitest";
import { spawnSync } from "node:child_process";
import { mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { createProjectsModule } from "../projects.js";
import { resolveStartProject } from "../commands/start.js";
import { ensureCliBuilt } from "./helpers/built-cli.js";

describe("last-project memory", () => {
  let tmpDir: string;
  let projects: ReturnType<typeof createProjectsModule>;

  beforeEach(() => {
    tmpDir = mkdtempSync(join(tmpdir(), "pmdr-last-test-"));
    projects = createProjectsModule(tmpDir);
  });

  afterEach(() => {
    rmSync(tmpDir, { recursive: true, force: true });
  });

  it("read returns null when no last project has been written", () => {
    expect(projects.readLastProject()).toBeNull();
  });

  it("round-trips a project name", () => {
    projects.writeLastProject("alpha");
    expect(projects.readLastProject()).toBe("alpha");
  });

  it("ignores writes of (unassigned) and empty names", () => {
    projects.writeLastProject("(unassigned)");
    expect(projects.readLastProject()).toBeNull();
    projects.writeLastProject("   ");
    expect(projects.readLastProject()).toBeNull();
  });

  it("clears the last project when passed null", () => {
    projects.writeLastProject("alpha");
    projects.writeLastProject(null);
    expect(projects.readLastProject()).toBeNull();
  });

  it("resolveLastActiveProject returns the name only when project exists and is not archived", () => {
    projects.upsertProject("alpha");
    projects.writeLastProject("alpha");
    expect(projects.resolveLastActiveProject()).toBe("alpha");

    projects.archiveProject("alpha");
    expect(projects.resolveLastActiveProject()).toBeNull();

    projects.unarchiveProject("alpha");
    expect(projects.resolveLastActiveProject()).toBe("alpha");
  });

  it("resolveLastActiveProject returns null when remembered project no longer exists", () => {
    projects.upsertProject("alpha");
    projects.writeLastProject("alpha");
    // Simulate the project being removed by writing a fresh empty list.
    projects.writeProjects([]);
    expect(projects.resolveLastActiveProject()).toBeNull();
  });

  it("resolveStartProject falls back to last active project when no arg is given", () => {
    projects.upsertProject("alpha");
    projects.writeLastProject("alpha");
    expect(resolveStartProject(undefined, projects, projects)).toBe("alpha");
  });

  it("resolveStartProject falls back to (unassigned) when last project is archived", () => {
    projects.upsertProject("alpha");
    projects.writeLastProject("alpha");
    projects.archiveProject("alpha");
    expect(resolveStartProject(undefined, projects, projects)).toBe(
      "(unassigned)",
    );
  });

  it("resolveStartProject prefers explicit --project arg over last memory", () => {
    projects.upsertProject("alpha");
    projects.writeLastProject("alpha");
    expect(resolveStartProject("beta", projects, projects)).toBe("beta");
  });
});

/**
 * Run through the real binary: the bug was in how citty parses `--no-project`,
 * which no test of `resolveStartProject` could see.
 */
describe("pmdr start --no-project", () => {
  let cliDist: string;
  let homeDir: string;

  beforeAll(() => {
    cliDist = ensureCliBuilt();
  });

  beforeEach(() => {
    homeDir = mkdtempSync(join(tmpdir(), "pmdr-no-project-"));
    start("--project", "alpha");
  });

  afterEach(() => {
    rmSync(homeDir, { recursive: true, force: true });
  });

  function start(...args: string[]): string {
    const result = spawnSync(
      process.execPath,
      [cliDist, "start", "--detach", "--force", ...args],
      { env: { HOME: homeDir }, encoding: "utf8", timeout: 15_000 },
    );
    expect(result.status).toBe(0);
    return result.stdout;
  }

  it("starts unassigned instead of reusing the last project", () => {
    expect(start("--no-project")).toContain("[(unassigned)]");
  });

  it("does not forget the last project for the next start", () => {
    start("--no-project");
    expect(start()).toContain("[alpha]");
  });
});
