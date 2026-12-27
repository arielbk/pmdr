import { spawn } from "node:child_process";
import { createMenubarApp } from "./menubar-app.js";
import {
  createUpdateCheckStore,
  isUpdateCheckEnabled,
  planCommandStart,
  TOLD_MESSAGE,
  updateNotice,
  utcDay,
} from "./update-check.js";
import { cliVersion } from "./version.js";

/** Whether upgrading should also move the menubar app along. */
export function hasInstalledApp(): boolean {
  try {
    return (
      process.platform === "darwin" &&
      createMenubarApp().installState().installedVersion !== null
    );
  } catch {
    return false;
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
    const plan = planCommandStart({
      isTty: true,
      rawArgs,
      enabled: isUpdateCheckEnabled(),
      state: store.read(),
      current,
      now,
    });

    if (plan.tell) {
      // Recorded first: if that fails, stay quiet rather than say it every time.
      store.update({ toldAt: now });
      console.error(`${TOLD_MESSAGE}\n`);
    }
    if (plan.notice) {
      store.update({ noticedOn: utcDay(now) });
      console.error(`${updateNotice(plan.notice, current, hasInstalledApp())}\n`);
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
