import { readFileSync, writeFileSync } from "node:fs";
import { dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const RAW = "https://raw.githubusercontent.com/arielbk/pmdr/main/";
const BLOB = "https://github.com/arielbk/pmdr/blob/main/";

/** A target npm could not resolve: not a full URL, and not an in-page anchor. */
const RELATIVE = "(?![a-z]+:|#|/)";

/**
 * The repo's README, with its relative links made absolute. npm shows a
 * package's README away from the repo, and the package itself carries none of
 * the images or docs the README points at.
 */
export function renderPackageReadme(source: string): string {
  return source
    .replace(new RegExp(`(<img [^>]*src=")${RELATIVE}`, "g"), `$1${RAW}`)
    .replace(new RegExp(`(\\]\\()${RELATIVE}`, "g"), `$1${BLOB}`);
}

/**
 * Run as a script by `prepack`, so `npm pack` and `npm publish` both ship a
 * README generated from the one at the repo root. The output is gitignored, and
 * is left in place afterwards: `npm publish` reads it again after packing, for
 * the package page.
 */
const scriptPath = fileURLToPath(import.meta.url);
if (process.argv[1] && resolve(process.argv[1]) === scriptPath) {
  const cliRoot = resolve(dirname(scriptPath), "..");
  const source = readFileSync(resolve(cliRoot, "../../README.md"), "utf8");
  writeFileSync(resolve(cliRoot, "README.md"), renderPackageReadme(source));
}
