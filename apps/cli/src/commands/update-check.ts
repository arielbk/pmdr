import { defineCommand } from "citty";
import { hasInstalledApp } from "../update-check-start.js";
import {
  checkForUpdate,
  createUpdateCheckStore,
  isUpdateCheckEnabled,
  updateNotice,
  upgradeCommand,
  type UpdateReport,
} from "../update-check.js";
import { cliVersion } from "../version.js";

export function formatReport(report: UpdateReport, hasApp: boolean): string {
  if (!report.enabled) {
    return "Update checks are off. Turn them on with `pmdr config set updateCheck on` (and unset DO_NOT_TRACK).";
  }
  if (report.latest === null) return "Not checked yet.";
  return report.updateAvailable
    ? updateNotice(report.latest, report.current, hasApp)
    : `pmdr ${report.current} is up to date.`;
}

export default defineCommand({
  meta: { description: "Check whether a newer pmdr is available" },
  args: {
    json: { type: "boolean", description: "Output as JSON" },
    "if-due": {
      type: "boolean",
      description: "Only contact the server if today's check hasn't happened",
      default: false,
    },
    from: {
      type: "string",
      description: "What is asking: cli or app",
      default: "cli",
    },
  },
  async run({ args }) {
    const ifDue = args["if-due"] === true;
    const deps = {
      store: createUpdateCheckStore(),
      current: cliVersion(),
      enabled: isUpdateCheckEnabled(),
      now: Date.now(),
    };
    const from = args.from === "app" ? "app" : "cli";

    let report: UpdateReport;
    try {
      report = await checkForUpdate({ ifDue, from }, deps);
    } catch (error) {
      if (!ifDue) {
        console.error(`Couldn't check for updates: ${(error as Error).message}`);
        process.exit(1);
      }
      // A background check that fails is retried later. Report what's known.
      report = await checkForUpdate({ ifDue, from }, deps);
    }

    const hasApp = from === "app" || hasInstalledApp();
    console.log(
      args.json
        ? JSON.stringify({ ...report, upgradeCommand: upgradeCommand(hasApp) })
        : formatReport(report, hasApp),
    );
  },
});
