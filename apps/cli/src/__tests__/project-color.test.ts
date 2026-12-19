import { describe, it, expect, beforeAll, beforeEach, afterEach } from "vitest";
import { spawnSync } from "node:child_process";
import { mkdtempSync, mkdirSync, rmSync, symlinkSync, writeFileSync, readFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { createProjectsModule, PROJECT_COLORS } from "../projects.js";
import { createStateModule } from "../state.js";
import { setProjectColorLogic, addProjectLogic, projectJson } from "../commands/project.js";
import { getStatus } from "../commands/status.js";
import { ensureCliBuilt } from "./helpers/built-cli.js";

describe("PROJECT_COLORS", () => {
  it("lists the eight palette ids", () => {
    expect(PROJECT_COLORS).toEqual([
      "amber",
      "moon",
      "sage",
      "rose",
      "violet",
      "clay",
      "teal",
      "slate",
    ]);
  });
});

describe("project colour store", () => {
  let tmpDir: string;
  let store: ReturnType<typeof createProjectsModule>;

  beforeEach(() => {
    tmpDir = mkdtempSync(join(tmpdir(), "pmdr-project-color-test-"));
    store = createProjectsModule(tmpDir);
  });

  afterEach(() => {
    rmSync(tmpDir, { recursive: true, force: true });
  });

  it("loads projects files written before colours existed", () => {
    writeFileSync(
      join(tmpDir, "projects.json"),
      JSON.stringify({ projects: [{ name: "old", archived: false, createdAt: "2026-01-01T00:00:00.000Z" }] }),
    );
    const [record] = store.listProjects({ includeArchived: true });
    expect(record!.name).toBe("old");
    expect(record!.color).toBeUndefined();
    expect(projectJson(record!)).toEqual({
      name: "old",
      archived: false,
      createdAt: "2026-01-01T00:00:00.000Z",
      color: null,
    });
  });

  it("sets a colour case-insensitively by project name and persists it", () => {
    store.upsertProject("pmdr");
    const record = setProjectColorLogic(store, "PMDR", "sage");
    expect(record).toMatchObject({ name: "pmdr", color: "sage" });
    expect(createProjectsModule(tmpDir).findProject("pmdr")!.color).toBe("sage");
  });

  it("normalises colour ids to lower case", () => {
    store.upsertProject("pmdr");
    expect(setProjectColorLogic(store, "pmdr", " Teal ").color).toBe("teal");
  });

  it("clears the colour with null", () => {
    store.upsertProject("pmdr");
    setProjectColorLogic(store, "pmdr", "rose");
    const record = setProjectColorLogic(store, "pmdr", null);
    expect(record.color).toBeUndefined();
    const raw = JSON.parse(readFileSync(join(tmpDir, "projects.json"), "utf8"));
    expect(raw.projects[0]).not.toHaveProperty("color");
  });

  it("rejects unknown colour ids, listing the valid ones", () => {
    store.upsertProject("pmdr");
    expect(() => setProjectColorLogic(store, "pmdr", "chartreuse")).toThrow(/amber.*slate/);
  });

  it("rejects unknown projects", () => {
    expect(() => setProjectColorLogic(store, "ghost", "amber")).toThrow(/not found/i);
  });

  it("rejects the (unassigned) sentinel", () => {
    expect(() => setProjectColorLogic(store, "(unassigned)", "amber")).toThrow(/reserved/i);
  });

  it("keeps the colour across a rename", () => {
    store.upsertProject("pmdr");
    setProjectColorLogic(store, "pmdr", "violet");
    store.renameProject("pmdr", "pmdr-cli");
    expect(store.findProject("pmdr-cli")!.color).toBe("violet");
  });

  it("addProjectLogic accepts an optional colour", () => {
    expect(addProjectLogic(store, "blog", "clay")).toMatchObject({ name: "blog", color: "clay" });
    expect(() => addProjectLogic(store, "other", "nope")).toThrow(/amber/);
    expect(store.findProject("other")).toBeNull();
  });
});

describe("getStatus projectColor", () => {
  let tmpDir: string;
  const NOW = 1_000_000;

  beforeEach(() => {
    tmpDir = mkdtempSync(join(tmpdir(), "pmdr-status-color-test-"));
  });

  afterEach(() => {
    rmSync(tmpDir, { recursive: true, force: true });
  });

  function writeRunning(project: string) {
    createStateModule(tmpDir).writeState({
      startedAt: NOW - 5_000,
      durationMs: 60_000,
      pausedAt: null,
      accumulatedPauseMs: 0,
      project,
      phase: "focus",
      completedFocusBlocks: 0,
    });
  }

  it("includes the current project's colour when it has one", () => {
    const projects = createProjectsModule(tmpDir);
    projects.upsertProject("deepwork");
    setProjectColorLogic(projects, "deepwork", "amber");
    writeRunning("deepwork");
    expect(getStatus({ store: createStateModule(tmpDir), projects, now: NOW })).toMatchObject({
      state: "running",
      project: "deepwork",
      projectColor: "amber",
    });
  });

  it("omits projectColor when the project has no colour", () => {
    const projects = createProjectsModule(tmpDir);
    projects.upsertProject("deepwork");
    writeRunning("deepwork");
    const result = getStatus({ store: createStateModule(tmpDir), projects, now: NOW });
    expect(result).not.toHaveProperty("projectColor");
  });
});

describe("pmdr project color (CLI)", () => {
  let cliDist: string;
  let tmpDir: string;
  let homeDir: string;
  let binDir: string;
  let stateDir: string;

  beforeAll(() => {
    cliDist = ensureCliBuilt();
  });

  beforeEach(() => {
    tmpDir = mkdtempSync(join(tmpdir(), "pmdr-cli-project-color-"));
    binDir = join(tmpDir, "bin");
    homeDir = join(tmpDir, "home");
    stateDir = join(homeDir, ".local", "state", "pmdr");
    mkdirSync(binDir);
    mkdirSync(stateDir, { recursive: true });
    symlinkSync(cliDist, join(binDir, "pmdr"));
  });

  afterEach(() => {
    rmSync(tmpDir, { recursive: true, force: true });
  });

  function runPmdr(args: string[]) {
    return spawnSync("pmdr", args, {
      env: {
        HOME: homeDir,
        PATH: `${binDir}:${dirname(process.execPath)}:/usr/bin:/bin`,
      },
      input: "",
      encoding: "utf8",
      timeout: 15_000,
    });
  }

  it("sets, reports and clears a colour, visible in project list --json", () => {
    expect(runPmdr(["project", "add", "pmdr"]).status).toBe(0);

    const set = runPmdr(["project", "color", "pmdr", "sage", "--json"]);
    expect(set.status).toBe(0);
    expect(JSON.parse(set.stdout)).toMatchObject({ project: { name: "pmdr", color: "sage" } });

    const list = runPmdr(["project", "list", "--json"]);
    expect(JSON.parse(list.stdout).projects).toEqual([
      expect.objectContaining({ name: "pmdr", color: "sage" }),
    ]);

    const cleared = runPmdr(["project", "color", "pmdr", "--none", "--json"]);
    expect(cleared.status).toBe(0);
    expect(JSON.parse(cleared.stdout).project.color).toBeNull();
  });

  it("exits non-zero on an unknown colour without writing", () => {
    runPmdr(["project", "add", "pmdr"]);
    const result = runPmdr(["project", "color", "pmdr", "neon"]);
    expect(result.status).toBe(1);
    expect(result.stderr).toMatch(/amber/);
    const list = JSON.parse(runPmdr(["project", "list", "--json"]).stdout);
    expect(list.projects[0].color).toBeNull();
  });

  it("exits non-zero when neither a colour nor --none is given", () => {
    runPmdr(["project", "add", "pmdr"]);
    expect(runPmdr(["project", "color", "pmdr"]).status).toBe(1);
  });

  it("project add --color stores the colour", () => {
    expect(runPmdr(["project", "add", "blog", "--color", "rose"]).status).toBe(0);
    const list = JSON.parse(runPmdr(["project", "list", "--json"]).stdout);
    expect(list.projects[0]).toMatchObject({ name: "blog", color: "rose" });
  });
});
