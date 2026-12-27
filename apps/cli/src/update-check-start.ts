import { spawn } from "node:child_process";
import type { AppInstallState } from "./app-status.js";
import { ownCliInstall } from "./cli-install.js";
import { createMenubarApp } from "./menubar-app.js";
import {
  createUpdateCheckStore,
  findUpdate,
  isUpdateCheckEnabled,
  planCommandStart,
  TOLD_MESSAGE,
  utcDay,
} from "./update-check.js";
import { cliVersion } from "./version.js";

/** The installed app next to the one this CLI carries. Null off macOS. */
export function appInstallState(): AppInstallState | null {
  try {
    return process.platform === "darwin"
      ? createMenubarApp().installState()
      : null;
  } catch {
    return null;
  }
}

/**
 * Runs before every command. It only reads a small file: the check itself
 * happens in a separate process that nothing waits for, and its answer is
 * shown the next time pmdr runs. Any failure is swallowed, because this must
 * never stand between someone and their timer.
 */
export function startUpdateCheck(rawArgs: string[]): void {
  try {
    if (!process.stdout.isTTY || !process.stderr.isTTY) return;
    const store = createUpdateCheckStore();
    const now = Date.now();
    const current = cliVersion();
    const state = store.read();
    const plan = planCommandStart({
      isTty: true,
      rawArgs,
      enabled: isUpdateCheckEnabled(),
      state,
      current,
      now,
    });

    if (plan.tell) {
      // Recorded first: if that fails, stay quiet rather than say it every time.
      store.update({ toldAt: now });
      console.error(`${TOLD_MESSAGE}\n`);
    }
    if (plan.notice || plan.compareApp) {
      const today = utcDay(now);
      const update = findUpdate({
        current,
        latest: state.latest ?? null,
        install: ownCliInstall(),
        app: appInstallState(),
      });
      store.update({
        appComparedOn: today,
        ...(update || plan.notice ? { noticedOn: today } : {}),
      });
      if (update) console.error(`${update.notice}\n`);
    }
    const entry = process.argv[1];
    if (plan.check && entry) {
      const child = spawn(
        process.execPath,
        [entry, "update-check", "--if-due"],
        { detached: true, stdio: "ignore", windowsHide: true },
      );
      child.on("error", () => {});
      child.unref();
    }
  } catch {
    // See above.
  }
}
