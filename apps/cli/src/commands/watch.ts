import { defineCommand } from "citty";
import { homedir } from "node:os";
import { join } from "node:path";
import { createWatcher, formatEvent, parseSince, type WatchEvent } from "../watch.js";

const STATE_DIR = join(homedir(), ".local", "state", "pmdr");

/** Each look is two small file reads, so this stays near-free while quiet. */
const POLL_INTERVAL_MS = 500;

export default defineCommand({
  meta: {
    description: "Stream notes, breaks and focus as they happen, until stopped",
  },
  args: {
    json: {
      type: "boolean",
      description: "Output one JSON object per line",
    },
    since: {
      type: "string",
      description:
        "First replay notes saved after this time (epoch ms, YYYY-MM-DD or YYYY-MM-DDTHH:MM)",
    },
  },
  run({ args }) {
    let since: number | undefined;
    try {
      // An empty value is an error, not "no --since": it is usually an unset
      // variable in a script, and ignoring it would silently skip notes.
      since = args.since === undefined ? undefined : parseSince(String(args.since));
    } catch (e) {
      console.error((e as Error).message);
      process.exit(1);
    }

    // The reader went away (`| head`, a closed session): nothing left to do.
    process.stdout.on("error", (e: NodeJS.ErrnoException) => {
      if (e.code === "EPIPE") process.exit(0);
      throw e;
    });

    const print = (events: WatchEvent[]) => {
      for (const event of events) {
        process.stdout.write((args.json ? JSON.stringify(event) : formatEvent(event)) + "\n");
      }
    };

    const watcher = createWatcher({ stateDir: STATE_DIR, now: Date.now, since });
    print(watcher.start());
    const timer = setInterval(() => print(watcher.poll()), POLL_INTERVAL_MS);

    // With the timer gone the process drains its output and exits 0 by itself.
    const stop = () => clearInterval(timer);
    process.once("SIGINT", stop);
    process.once("SIGTERM", stop);
  },
});
