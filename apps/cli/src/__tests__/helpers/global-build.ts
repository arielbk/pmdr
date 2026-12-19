import { ensureCliBuilt, BUILT_ONCE_ENV } from "./built-cli.js";

/**
 * Builds the CLI once, before any worker starts. Without this every
 * integration file rebuilds, and a late file's `clean: true` build can delete
 * `dist` while an earlier file is still spawning the binary.
 */
export default function setup(): void {
  ensureCliBuilt();
  process.env[BUILT_ONCE_ENV] = "1";
}
