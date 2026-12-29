import { defineCommand } from "citty";
import { homedir } from "node:os";
import { join } from "node:path";
import { createProjectsModule, parseProjectColor, PROJECT_COLORS } from "../projects.js";
import type { ProjectRecord } from "../projects.js";
import { createStateModule } from "../state.js";

const STATE_DIR = join(homedir(), ".local", "state", "pmdr");

// ─── helpers (exported for testing) ──────────────────────────────────────────

export function validateAddName(name: string): string {
  const trimmed = name.trim();
  if (trimmed.length === 0) {
    throw new Error("Project name cannot be empty");
  }
  if (trimmed.toLowerCase() === "(unassigned)") {
    throw new Error('"(unassigned)" is a reserved sentinel and cannot be used as a project name');
  }
  if (trimmed.length > 100) {
    throw new Error("Project name must be 100 characters or fewer");
  }
  return trimmed;
}

export function addProjectLogic(
  store: ReturnType<typeof createProjectsModule>,
  name: string,
  color?: string,
): ProjectRecord {
  const parsedColor = color === undefined ? undefined : parseProjectColor(color);
  const existing = store.findProject(name);
  if (existing) {
    throw new Error(`Project "${existing.name}" already exists`);
  }
  const record = store.upsertProject(name);
  return parsedColor === undefined ? record : store.setProjectColor(record.name, parsedColor);
}

/** A project as every `--json` payload emits it: `color` is always present, `null` when unset. */
export interface ProjectJson {
  name: string;
  archived: boolean;
  createdAt: string;
  color: string | null;
}

export function projectJson(record: ProjectRecord): ProjectJson {
  return {
    name: record.name,
    archived: record.archived,
    createdAt: record.createdAt,
    color: record.color ?? null,
  };
}

/** `color === null` clears the project's colour. */
export function setProjectColorLogic(
  store: ReturnType<typeof createProjectsModule>,
  name: string,
  color: string | null,
): ProjectRecord {
  const parsed = color === null ? null : parseProjectColor(color);
  return store.setProjectColor(name, parsed);
}

export function formatProjectList(
  records: ProjectRecord[],
  includeArchived: boolean,
): string {
  if (records.length === 0) return "No projects found";
  return records
    .map((r) => {
      const marker = includeArchived && r.archived ? "  (archived)" : "";
      return `${r.name}${marker}`;
    })
    .join("\n");
}

export function renameProjectLogic(
  projectsStore: ReturnType<typeof createProjectsModule>,
  stateStore: ReturnType<typeof createStateModule>,
  oldName: string,
  newName: string,
): ProjectRecord {
  // Throws if the sessions can't be read, before the project gets a name they don't have.
  stateStore.readCompletions();
  const record = projectsStore.renameProject(oldName, newName);
  stateStore.rewriteCompletionProject(oldName, newName);
  return record;
}

export function archiveProjectLogic(
  store: ReturnType<typeof createProjectsModule>,
  name: string,
): ProjectRecord {
  const trimmed = name.trim();
  if (trimmed.toLowerCase() === "(unassigned)") {
    throw new Error('"(unassigned)" is a reserved sentinel and cannot be archived');
  }
  const existing = store.findProject(trimmed);
  if (!existing) {
    throw new Error(`Project "${trimmed}" not found`);
  }
  store.archiveProject(trimmed);
  return { ...existing, archived: true };
}

export interface SetProjectArgs {
  name?: string;
  none?: boolean;
}

export interface SetProjectResult {
  name: string;
}

export function setProjectLogic(
  projectsStore: ReturnType<typeof createProjectsModule>,
  stateStore: ReturnType<typeof createStateModule>,
  args: SetProjectArgs,
): SetProjectResult {
  const hasName = typeof args.name === "string" && args.name.trim().length > 0;
  const hasNone = args.none === true;

  if (hasName && hasNone) {
    throw new Error("--none and a project name are mutually exclusive");
  }
  if (!hasName && !hasNone) {
    throw new Error("Provide a project name or --none");
  }

  const file = stateStore.readState();

  if (hasNone) {
    if (file) {
      stateStore.writeState({ ...file, project: "(unassigned)" });
    }
    projectsStore.writeLastProject(null);
    return { name: "(unassigned)" };
  }

  const trimmed = args.name!.trim();
  if (trimmed.toLowerCase() === "(unassigned)") {
    throw new Error(
      '"(unassigned)" is a reserved sentinel and cannot be used as a project name',
    );
  }

  const record = projectsStore.upsertProject(trimmed);
  if (file) {
    stateStore.writeState({ ...file, project: record.name });
  }
  projectsStore.writeLastProject(record.name);
  return { name: record.name };
}

export function unarchiveProjectLogic(
  store: ReturnType<typeof createProjectsModule>,
  name: string,
): ProjectRecord {
  const trimmed = name.trim();
  if (trimmed.toLowerCase() === "(unassigned)") {
    throw new Error('"(unassigned)" is a reserved sentinel and cannot be unarchived');
  }
  const existing = store.findProject(trimmed);
  if (!existing) {
    throw new Error(`Project "${trimmed}" not found`);
  }
  store.unarchiveProject(trimmed);
  return { ...existing, archived: false };
}

// ─── sub-commands ─────────────────────────────────────────────────────────────

const addCmd = defineCommand({
  meta: { description: "Add a new project" },
  args: {
    name: { type: "positional", required: true, description: "Project name" },
    color: {
      type: "string",
      description: `Colour id: ${PROJECT_COLORS.join(", ")}`,
    },
  },
  run({ args }) {
    let name: string;
    try {
      name = validateAddName(args.name as string);
    } catch (e) {
      console.error((e as Error).message);
      process.exit(1);
    }

    const store = createProjectsModule(STATE_DIR);
    let record: ProjectRecord;
    try {
      record = addProjectLogic(store, name, args.color as string | undefined);
    } catch (e) {
      console.error((e as Error).message);
      process.exit(1);
    }
    console.log(`Created project "${record.name}"`);
  },
});

const listCmd = defineCommand({
  meta: { description: "List projects" },
  args: {
    "include-archived": {
      type: "boolean",
      description: "Include archived projects",
    },
    json: {
      type: "boolean",
      description: "Output as JSON",
    },
  },
  run({ args }) {
    const store = createProjectsModule(STATE_DIR);
    const includeArchived = (args["include-archived"] as boolean | undefined) ?? false;
    const records = store.listProjects({ includeArchived });

    if (args.json) {
      console.log(JSON.stringify({ projects: records.map(projectJson) }));
    } else {
      console.log(formatProjectList(records, includeArchived));
    }
  },
});

const renameCmd = defineCommand({
  meta: { description: "Rename a project" },
  args: {
    old: { type: "positional", required: true, description: "Current project name" },
    new: { type: "positional", required: true, description: "New project name" },
  },
  run({ args }) {
    const projectsStore = createProjectsModule(STATE_DIR);
    const stateStore = createStateModule(STATE_DIR);
    let record: ProjectRecord;
    try {
      record = renameProjectLogic(projectsStore, stateStore, args.old as string, args.new as string);
    } catch (e) {
      console.error((e as Error).message);
      process.exit(1);
    }
    console.log(`Renamed project to "${record.name}"`);
  },
});

const colorCmd = defineCommand({
  meta: {
    description: `Set a project's colour (${PROJECT_COLORS.join(", ")}), or clear it with --none`,
  },
  args: {
    name: { type: "positional", required: true, description: "Project name" },
    color: {
      type: "positional",
      required: false,
      description: `Colour id: ${PROJECT_COLORS.join(", ")}`,
    },
    none: { type: "boolean", description: "Clear the project's colour" },
    json: { type: "boolean", description: "Output the updated project as JSON" },
  },
  run({ args }) {
    const color = (args.color as string | undefined)?.trim();
    const none = args.none === true;
    if (color && none) {
      console.error("--none and a colour are mutually exclusive");
      process.exit(1);
    }
    if (!color && !none) {
      console.error(`Provide a colour (${PROJECT_COLORS.join(", ")}) or --none`);
      process.exit(1);
    }
    const store = createProjectsModule(STATE_DIR);
    let record: ProjectRecord;
    try {
      record = setProjectColorLogic(store, args.name as string, none ? null : color!);
    } catch (e) {
      console.error((e as Error).message);
      process.exit(1);
    }
    if (args.json) {
      console.log(JSON.stringify({ project: projectJson(record) }));
    } else if (record.color) {
      console.log(`Set "${record.name}" to ${record.color}`);
    } else {
      console.log(`Cleared the colour of "${record.name}"`);
    }
  },
});

const archiveCmd = defineCommand({
  meta: { description: "Archive a project" },
  args: {
    name: { type: "positional", required: true, description: "Project name" },
  },
  run({ args }) {
    const store = createProjectsModule(STATE_DIR);
    let record: ProjectRecord;
    try {
      record = archiveProjectLogic(store, args.name as string);
    } catch (e) {
      console.error((e as Error).message);
      process.exit(1);
    }
    console.log(`Archived project "${record.name}"`);
  },
});

const unarchiveCmd = defineCommand({
  meta: { description: "Unarchive a project" },
  args: {
    name: { type: "positional", required: true, description: "Project name" },
  },
  run({ args }) {
    const store = createProjectsModule(STATE_DIR);
    let record: ProjectRecord;
    try {
      record = unarchiveProjectLogic(store, args.name as string);
    } catch (e) {
      console.error((e as Error).message);
      process.exit(1);
    }
    console.log(`Unarchived project "${record.name}"`);
  },
});

const setCmd = defineCommand({
  meta: {
    description:
      "Set the active project — reassigns a running session and remembers it for the next start when idle",
  },
  args: {
    name: {
      type: "positional",
      required: false,
      description: "Project name (auto-creates if unknown)",
    },
    none: {
      type: "boolean",
      description: "Clear the project to (unassigned)",
    },
  },
  run({ args }) {
    const projectsStore = createProjectsModule(STATE_DIR);
    const stateStore = createStateModule(STATE_DIR);
    let result: SetProjectResult;
    try {
      result = setProjectLogic(projectsStore, stateStore, {
        name: args.name as string | undefined,
        none: args.none as boolean | undefined,
      });
    } catch (e) {
      console.error((e as Error).message);
      process.exit(1);
    }
    const file = stateStore.readState();
    if (file) {
      console.log(`Session reassigned to "${result.name}"`);
    } else {
      console.log(`Remembered "${result.name}" for the next session`);
    }
  },
});

// ─── project command ──────────────────────────────────────────────────────────

export default defineCommand({
  meta: { description: "Manage projects" },
  subCommands: {
    add: addCmd,
    list: listCmd,
    rename: renameCmd,
    color: colorCmd,
    archive: archiveCmd,
    unarchive: unarchiveCmd,
    set: setCmd,
  },
});
