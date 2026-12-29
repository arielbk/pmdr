import {
  closeSync,
  fstatSync,
  mkdirSync,
  openSync,
  readFileSync,
  readSync,
  renameSync,
  statSync,
  unlinkSync,
  writeFileSync,
  writeSync,
} from "node:fs";
import { randomBytes } from "node:crypto";
import { dirname } from "node:path";

export function errorCode(e: unknown): string {
  return (e as NodeJS.ErrnoException | undefined)?.code ?? "";
}

/** True for the errors a sandbox or a read-only folder gives. */
export function isNotPermitted(e: unknown): boolean {
  return ["EACCES", "EPERM", "EROFS"].includes(errorCode(e));
}

/** Null only when there is no file. Any other failure throws, so nobody mistakes it for empty. */
export function readIfThere(path: string, encoding: "utf8" | "latin1" = "utf8"): string | null {
  try {
    return readFileSync(path, encoding);
  } catch (e) {
    if (errorCode(e) === "ENOENT") return null;
    throw e;
  }
}

export type Row = Record<string, unknown>;

export function parseRow(line: string): Row | null {
  try {
    const row: unknown = JSON.parse(line);
    return row !== null && typeof row === "object" && !Array.isArray(row) ? (row as Row) : null;
  } catch {
    return null; // blank or damaged
  }
}

/** The rows of a JSONL file, without the lines that can't be read. */
export function readRows(path: string): Row[] {
  return (readIfThere(path) ?? "")
    .split("\n")
    .map(parseRow)
    .filter((row) => row !== null);
}

/** A line as it is in the file, one character per byte so that damaged text survives a rewrite. */
export interface Line {
  bytes: string;
  row: Row | null;
}

export function toLine(row: Row): Line {
  return { bytes: Buffer.from(JSON.stringify(row), "utf8").toString("latin1"), row };
}

export function readLines(path: string): Line[] {
  return (readIfThere(path, "latin1") ?? "")
    .split("\n")
    .filter(Boolean)
    .map((bytes) => ({ bytes, row: parseRow(Buffer.from(bytes, "latin1").toString("utf8")) }));
}

/** Saves lines that came from `before`. New ones at the end are added without a rewrite. */
export function saveLines(path: string, before: Line[], after: Line[]): void {
  const text = (lines: Line[]) => lines.map((line) => line.bytes + "\n").join("");
  if (before.every((line, i) => after[i] === line)) {
    const added = after.slice(before.length);
    if (added.length > 0) append(path, Buffer.from(text(added), "latin1"));
  } else {
    replaceFile(path, Buffer.from(text(after), "latin1"));
  }
}

export function appendRow(path: string, row: object): void {
  append(path, Buffer.from(JSON.stringify(row) + "\n", "utf8"));
}

/** Starts on a new line even when the last one was cut off. */
function append(path: string, data: Buffer): void {
  mkdirSync(dirname(path), { recursive: true });
  const fd = openSync(path, "a+");
  try {
    const { size } = fstatSync(fd);
    const last = Buffer.alloc(1);
    if (size > 0) readSync(fd, last, 0, 1, size - 1);
    const cutOff = size > 0 && last[0] !== 0x0a;
    const bytes = cutOff ? Buffer.concat([Buffer.from("\n"), data]) : data;
    let written = 0;
    while (written < bytes.length) written += writeSync(fd, bytes, written);
  } finally {
    closeSync(fd);
  }
}

/** Swaps in the new content whole. The temporary file is next to it, since a rename can't cross disks. */
export function replaceFile(path: string, content: string | Buffer): void {
  mkdirSync(dirname(path), { recursive: true });
  const temporary = `${path}.${randomBytes(6).toString("hex")}.tmp`;
  try {
    writeFileSync(temporary, content, { mode: modeOf(path) });
    renameSync(temporary, path);
  } catch (e) {
    try {
      unlinkSync(temporary);
    } catch {
      // never made
    }
    throw e;
  }
}

function modeOf(path: string): number {
  try {
    return statSync(path).mode & 0o777;
  } catch {
    return 0o666; // Node's default; the umask still applies
  }
}
