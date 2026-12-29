import {
  readFileSync,
  writeFileSync,
  mkdirSync,
  renameSync,
  unlinkSync,
} from "node:fs";
import { homedir, tmpdir } from "node:os";
import { join } from "node:path";
import { randomBytes } from "node:crypto";
import { parseRow, readIfThere, replaceFile, type Row } from "./files.js";

const UNASSIGNED = "(unassigned)";

/**
 * Palette ids a project colour may take. The CLI only stores and validates the
 * id; the menubar app maps each id to an actual colour.
 */
export const PROJECT_COLORS = [
  "amber",
  "moon",
  "sage",
  "rose",
  "violet",
  "clay",
  "teal",
  "slate",
] as const;

export type ProjectColor = (typeof PROJECT_COLORS)[number];

/** Normalises a colour id, or throws listing the valid ids. */
export function parseProjectColor(raw: string): ProjectColor {
  const normalized = raw.trim().toLowerCase();
  if ((PROJECT_COLORS as readonly string[]).includes(normalized)) {
    return normalized as ProjectColor;
  }
  throw new Error(
    `Unknown colour "${raw.trim()}". Use one of: ${PROJECT_COLORS.join(", ")}`,
  );
}

export interface ProjectRecord {
  name: string;
  archived: boolean;
  createdAt: string;
  /** Palette id from `PROJECT_COLORS`; absent when the user hasn't picked one. */
  color?: string;
}

function isProject(row: unknown): row is ProjectRecord {
  return typeof (row as Row | null)?.name === "string";
}

interface ProjectsFile {
  projects: ProjectRecord[];
}

interface LastProjectFile {
  name: string;
}

export function createProjectsModule(stateDir: string) {
  const projectsFile = join(stateDir, "projects.json");
  const lastProjectFile = join(stateDir, "last-project.json");

  /** For showing. A damaged file counts as empty here, but never when writing. */
  function readProjects(): ProjectRecord[] {
    const data = parseRow(readIfThere(projectsFile) ?? "");
    return Array.isArray(data?.projects) ? data.projects.filter(isProject) : [];
  }

  /** For changing. Throws rather than let a damaged list be replaced by an empty one. */
  function loadProjects(): ProjectRecord[] {
    const raw = readIfThere(projectsFile);
    if (raw === null) return [];
    const projects = parseRow(raw)?.projects;
    if (!Array.isArray(projects) || !projects.every(isProject)) {
      throw new Error(
        `Can't read the project list, so nothing was changed. Fix or move away ${projectsFile}`,
      );
    }
    return projects;
  }

  function writeProjects(projects: ProjectRecord[]): void {
    const data: ProjectsFile = { projects };
    replaceFile(projectsFile, JSON.stringify(data, null, 2));
  }

  function isUnassigned(name: string): boolean {
    return name.trim().toLowerCase() === UNASSIGNED.toLowerCase();
  }

  function findProject(name: string): ProjectRecord | null {
    if (isUnassigned(name)) return null;
    const normalized = name.trim().toLowerCase();
    const projects = readProjects();
    return projects.find((p) => p.name.toLowerCase() === normalized) ?? null;
  }

  function upsertProject(name: string): ProjectRecord {
    const trimmed = name.trim();
    if (isUnassigned(trimmed)) {
      throw new Error(`"${UNASSIGNED}" is a reserved sentinel and cannot be used as a project name`);
    }
    const projects = loadProjects();
    const normalized = trimmed.toLowerCase();
    const existing = projects.find((p) => p.name.toLowerCase() === normalized);
    if (existing) return existing;
    const record: ProjectRecord = {
      name: trimmed,
      archived: false,
      createdAt: new Date().toISOString(),
    };
    projects.push(record);
    writeProjects(projects);
    return record;
  }

  function archiveProject(name: string): void {
    const normalized = name.trim().toLowerCase();
    const projects = loadProjects();
    const idx = projects.findIndex((p) => p.name.toLowerCase() === normalized);
    if (idx === -1) return;
    projects[idx]!.archived = true;
    writeProjects(projects);
  }

  function unarchiveProject(name: string): void {
    const normalized = name.trim().toLowerCase();
    const projects = loadProjects();
    const idx = projects.findIndex((p) => p.name.toLowerCase() === normalized);
    if (idx === -1) return;
    projects[idx]!.archived = false;
    writeProjects(projects);
  }

  function listProjects({ includeArchived }: { includeArchived: boolean }): ProjectRecord[] {
    const projects = readProjects();
    if (includeArchived) return projects;
    return projects.filter((p) => !p.archived);
  }

  function renameProject(oldName: string, newName: string): ProjectRecord {
    const oldTrimmed = oldName.trim();
    const newTrimmed = newName.trim();

    if (isUnassigned(oldTrimmed)) {
      throw new Error(`"${UNASSIGNED}" is a reserved sentinel and cannot be renamed`);
    }
    if (isUnassigned(newTrimmed)) {
      throw new Error(`"${UNASSIGNED}" is a reserved sentinel and cannot be used as a project name`);
    }

    const projects = loadProjects();
    const oldNorm = oldTrimmed.toLowerCase();
    const newNorm = newTrimmed.toLowerCase();

    const oldIdx = projects.findIndex((p) => p.name.toLowerCase() === oldNorm);
    if (oldIdx === -1) {
      throw new Error(`Project "${oldTrimmed}" not found`);
    }

    const collision = projects.find((p, i) => i !== oldIdx && p.name.toLowerCase() === newNorm);
    if (collision) {
      throw new Error(`Project "${collision.name}" already exists`);
    }

    projects[oldIdx]!.name = newTrimmed;
    writeProjects(projects);
    return projects[oldIdx]!;
  }

  function setProjectColor(name: string, color: ProjectColor | null): ProjectRecord {
    const trimmed = name.trim();
    if (isUnassigned(trimmed)) {
      throw new Error(`"${UNASSIGNED}" is a reserved sentinel and cannot have a colour`);
    }
    const projects = loadProjects();
    const normalized = trimmed.toLowerCase();
    const idx = projects.findIndex((p) => p.name.toLowerCase() === normalized);
    if (idx === -1) {
      throw new Error(`Project "${trimmed}" not found`);
    }
    const record = projects[idx]!;
    if (color === null) {
      delete record.color;
    } else {
      record.color = color;
    }
    writeProjects(projects);
    return record;
  }

  function readLastProject(): string | null {
    try {
      const raw = readFileSync(lastProjectFile, "utf8");
      const data = JSON.parse(raw) as LastProjectFile;
      const name = data.name?.trim();
      if (!name || isUnassigned(name)) return null;
      return name;
    } catch {
      return null;
    }
  }

  function writeLastProject(name: string | null): void {
    if (name === null) {
      try {
        unlinkSync(lastProjectFile);
      } catch {
        // already clear
      }
      return;
    }
    const trimmed = name.trim();
    if (!trimmed || isUnassigned(trimmed)) return;
    mkdirSync(stateDir, { recursive: true });
    const tmp = join(
      tmpdir(),
      `pmdr-last-project-${randomBytes(6).toString("hex")}.json`,
    );
    const data: LastProjectFile = { name: trimmed };
    writeFileSync(tmp, JSON.stringify(data), "utf8");
    renameSync(tmp, lastProjectFile);
  }

  function resolveLastActiveProject(): string | null {
    const last = readLastProject();
    if (!last) return null;
    const project = findProject(last);
    if (!project) return null;
    if (project.archived) return null;
    return project.name;
  }

  return { readProjects, writeProjects, findProject, upsertProject, archiveProject, unarchiveProject, listProjects, renameProject, setProjectColor, readLastProject, writeLastProject, resolveLastActiveProject };
}

const _prod = createProjectsModule(join(homedir(), ".local", "state", "pmdr"));

export const readProjects = (): ProjectRecord[] => _prod.readProjects();
export const writeProjects = (p: ProjectRecord[]): void => _prod.writeProjects(p);
export const findProject = (name: string): ProjectRecord | null => _prod.findProject(name);
export const upsertProject = (name: string): ProjectRecord => _prod.upsertProject(name);
export const archiveProject = (name: string): void => _prod.archiveProject(name);
export const unarchiveProject = (name: string): void => _prod.unarchiveProject(name);
export const listProjects = (opts: { includeArchived: boolean }): ProjectRecord[] => _prod.listProjects(opts);
export const renameProject = (oldName: string, newName: string): ProjectRecord => _prod.renameProject(oldName, newName);
export const readLastProject = (): string | null => _prod.readLastProject();
export const writeLastProject = (name: string | null): void => _prod.writeLastProject(name);
export const resolveLastActiveProject = (): string | null => _prod.resolveLastActiveProject();
