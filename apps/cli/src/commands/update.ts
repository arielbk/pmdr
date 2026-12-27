import { defineCommand } from "citty";
import { ownCliInstall } from "../cli-install.js";
import {
  checkForUpdate,
  createUpdateCheckStore,
  isUpdateCheckEnabled,
} from "../update-check.js";
import { createExec, formatUpdateResult, runUpdate } from "../updater.js";
import { cliVersion } from "../version.js";

/** Null sends `runUpdate` straight to the package manager, which knows too. */
async function latestVersion(current: string): Promise<string | null> {
  try {
    const report = await checkForUpdate(
      { ifDue: false, from: "cli" },
      {
        store: createUpdateCheckStore(),
        current,
        enabled: isUpdateCheckEnabled(),
        now: Date.now(),
      },
    );
    return report.latest;
  } catch {
    return null;
  }
}

export default defineCommand({
  meta: { description: "Update pmdr, and the menubar app if it's installed" },
  args: {
    json: { type: "boolean", description: "Output as JSON" },
  },
  async run({ args }) {
    const current = cliVersion();
    const result = await runUpdate({
      current,
      install: ownCliInstall(),
      self: { command: process.execPath, args: [process.argv[1]!] },
      latest: await latestVersion(current),
      isMac: process.platform === "darwin",
      exec: createExec(),
      say: (line) => {
        if (!args.json) console.error(line);
      },
    });

    if (args.json) console.log(JSON.stringify(result));
    else if (result.ok) console.log(formatUpdateResult(result));
    if (!result.ok) {
      // The menubar app shows stderr when a command fails.
      console.error(formatUpdateResult(result));
      process.exitCode = 1;
    }
  },
});
