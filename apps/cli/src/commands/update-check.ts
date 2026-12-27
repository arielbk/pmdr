import { defineCommand } from "citty";
import { ownCliInstall } from "../cli-install.js";
import { appInstallState } from "../update-check-start.js";
import {
  checkForUpdate,
  createUpdateCheckStore,
  isUpdateCheckEnabled,
  findUpdate,
  type AvailableUpdate,
  type UpdateReport,
} from "../update-check.js";
import { cliVersion } from "../version.js";

export function formatReport(
  report: UpdateReport,
  update: AvailableUpdate | null,
): string {
  if (!report.enabled) {
    return "Update checks are off. Turn them on with `pmdr config set updateCheck on` (and unset DO_NOT_TRACK).";
  }
  if (update) return update.notice;
  if (report.latest === null) return "Not checked yet.";
  return report.updateAvailable
    ? `pmdr ${report.latest} is available (you have ${report.current}). This copy is linked to a repo: pull and rebuild there.`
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

    const update = report.enabled
      ? findUpdate({
          current: report.current,
          latest: report.latest,
          install: ownCliInstall(),
          app: appInstallState(),
        })
      : null;
    console.log(
      args.json
        ? JSON.stringify({
            ...report,
            updateAvailable: update !== null,
            updateVersion: update?.version ?? null,
            // The 0.8.0 app shows this, and expects a string.
            upgradeCommand: update?.command ?? "pmdr update",
            automatic: update?.automatic ?? false,
          })
        : formatReport(report, update),
    );
  },
});
