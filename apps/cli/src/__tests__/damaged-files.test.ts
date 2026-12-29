import { afterEach, beforeEach, describe, expect, it } from "vitest";
import { spawnSync } from "node:child_process";
import {
  appendFileSync,
  chmodSync,
  mkdirSync,
  mkdtempSync,
  readdirSync,
  readFileSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { createProjectsModule } from "../projects.js";
import { createStateModule } from "../state.js";
import { addNote } from "../commands/note.js";
import { renameProjectLogic, setProjectLogic } from "../commands/project.js";
import { ensureCliBuilt } from "./helpers/built-cli.js";

const NOW = 1_797_812_000_000;
const MIN = 60_000;

describe("damaged files", () => {
  let dir: string;
  let store: ReturnType<typeof createStateModule>;
  let projects: ReturnType<typeof createProjectsModule>;
  const path = (name: string) => join(dir, name);
  const text = (name: string) => readFileSync(path(name), "utf8");
  const completion = (n: number, project = "Old") => ({
    completedAt: NOW + n, durationMs: MIN, project, id: `s${n}`,
  });

  beforeEach(() => {
    dir = mkdtempSync(join(tmpdir(), "pmdr-damaged-"));
    store = createStateModule(dir);
    projects = createProjectsModule(dir);
  });
  afterEach(() => rmSync(dir, { recursive: true, force: true }));

  it("one bad line hides nothing else", () => {
    const bad = 'not json\nnull\n[1]\n{"text":"no time"}\n{"completedAt":"soon"}\n';
    addNote({ store, text: "one", now: NOW });
    store.appendCompletion(completion(1));
    store.appendEvent({ type: "start", at: NOW, id: "a" });
    for (const file of ["notes.jsonl", "completions.jsonl", "events.jsonl"]) {
      appendFileSync(path(file), bad);
    }
    addNote({ store, text: "two", now: NOW });
    store.appendCompletion(completion(2));
    store.appendEvent({ type: "stop", at: NOW, id: "a" });

    expect(store.readNotes().map((n) => n.text)).toEqual(["one", "two"]);
    expect(store.readCompletions().map((c) => c.id)).toEqual(["s1", "s2"]);
    const events = store.readEvents().map((e) => e.type);
    expect(events[0]).toBe("start");
    expect(events.at(-1)).toBe("stop");
  });

  it("a missing file is simply empty", () => {
    expect(store.readNotes()).toEqual([]);
    expect(store.readCompletions()).toEqual([]);
    store.rewriteCompletionProject("Old", "New");
    addNote({ store, text: "first", now: NOW });
    store.appendCompletion(completion(1));
    expect(store.readNotes().map((n) => n.text)).toEqual(["first"]);
    expect(store.readCompletions().map((c) => c.id)).toEqual(["s1"]);
  });

  it("a cut-off last line doesn't swallow the next row", () => {
    writeFileSync(path("notes.jsonl"), '{"text":"cut o');
    writeFileSync(path("completions.jsonl"), JSON.stringify(completion(1)));
    writeFileSync(path("events.jsonl"), '{"type":');
    addNote({ store, text: "whole", now: NOW });
    store.appendCompletion(completion(2));
    store.appendEvent({ type: "start", at: NOW, id: "a" });

    expect(store.readNotes().map((n) => n.text)).toEqual(["whole"]);
    expect(store.readCompletions().map((c) => c.id)).toEqual(["s1", "s2"]);
    expect(store.readEvents()).toHaveLength(1);
  });

  it("renaming a project keeps lines it can't read, byte for byte", () => {
    projects.upsertProject("Old");
    const cut = Buffer.concat([Buffer.from('{"project":"Old","x":"'), Buffer.from([0xc4]), Buffer.from("\n")]);
    writeFileSync(
      path("completions.jsonl"),
      Buffer.concat([Buffer.from(JSON.stringify(completion(1)) + "\n"), cut, Buffer.from(JSON.stringify(completion(2, "Čaj")) + "\n")]),
    );

    renameProjectLogic(projects, store, "Old", "New");

    const after = readFileSync(path("completions.jsonl"));
    expect(after.includes(cut)).toBe(true);
    expect(store.readCompletions().map((c) => c.project)).toEqual(["New", "Čaj"]);
  });

  it.skipIf(process.getuid?.() === 0)("a file that can't be opened is never replaced", () => {
    projects.upsertProject("Old");
    store.appendCompletion(completion(1));
    chmodSync(path("completions.jsonl"), 0);
    expect(() => store.rewriteCompletionProject("Old", "New")).toThrow(/EACCES/);
    expect(() => renameProjectLogic(projects, store, "Old", "New")).toThrow(/EACCES/);
    chmodSync(path("completions.jsonl"), 0o600);
    // The project keeps its old name too, so its sessions still belong to it.
    expect(projects.readProjects().map((p) => p.name)).toEqual(["Old"]);
    expect(store.readCompletions()).toHaveLength(1);
  });

  it("an unreadable project list stops changes, and stays as it is", () => {
    const damaged = '{"projects":[{"name":"Work"';
    writeFileSync(path("projects.json"), damaged);
    expect(projects.readProjects()).toEqual([]);
    for (const change of [
      () => projects.upsertProject("Other"),
      () => projects.archiveProject("Work"),
      () => projects.renameProject("Work", "Play"),
      () => projects.setProjectColor("Work", "sage"),
      () => setProjectLogic(projects, store, { name: "Other" }),
    ]) {
      expect(change).toThrow(/Can't read the project list/);
    }
    expect(text("projects.json")).toBe(damaged);
  });

  it("and the command says so without a stack trace", () => {
    const stateDir = join(dir, ".local", "state", "pmdr");
    mkdirSync(stateDir, { recursive: true });
    writeFileSync(join(stateDir, "projects.json"), "{");
    const result = spawnSync(
      process.execPath,
      [ensureCliBuilt(), "start", "--project", "Work", "--detach"],
      { env: { HOME: dir }, encoding: "utf8" },
    );
    expect(result.status).toBe(1);
    expect(result.stderr).toContain("Can't read the project list");
    expect(result.stderr).not.toContain("    at ");
  }, 20_000);

  it("leaves no temporary files", () => {
    projects.upsertProject("Old");
    store.appendCompletion(completion(1));
    renameProjectLogic(projects, store, "Old", "New");
    expect(readdirSync(dir).filter((f) => /tmp|lock/.test(f))).toEqual([]);
  });
});
