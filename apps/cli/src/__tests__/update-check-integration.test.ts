import { execFile } from "node:child_process";
import { mkdirSync, mkdtempSync, readFileSync, writeFileSync } from "node:fs";
import { createServer, type Server } from "node:http";
import type { AddressInfo } from "node:net";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { ensureCliBuilt } from "./helpers/built-cli.js";

/** The real binary against a local stand-in for pmdr.app/api/version. */
describe("pmdr update-check", () => {
  let cli: string;
  let server: Server;
  let url: string;
  let home: string;
  let requests: { method: string; body: string }[];
  let status = 200;

  beforeAll(async () => {
    cli = ensureCliBuilt();
    server = createServer((req, res) => {
      let body = "";
      req.on("data", (chunk) => (body += chunk));
      req.on("end", () => {
        requests.push({ method: req.method ?? "", body });
        res.writeHead(status, { "content-type": "application/json" });
        res.end('{"latest":"99.0.0"}');
      });
    });
    await new Promise<void>((done) => server.listen(0, "127.0.0.1", done));
    url = `http://127.0.0.1:${(server.address() as AddressInfo).port}/`;
  });
  afterAll(() => {
    server.close();
  });
  beforeEach(() => {
    home = mkdtempSync(join(tmpdir(), "pmdr-update-home-"));
    requests = [];
    status = 200;
  });

  const stateFile = () => join(home, ".local/state/pmdr/update-check.json");
  const told = () => {
    mkdirSync(join(home, ".local/state/pmdr"), { recursive: true });
    writeFileSync(stateFile(), '{"toldAt":1}');
  };

  function pmdr(args: string[], env: Record<string, string> = {}) {
    return new Promise<{ code: number; stdout: string; stderr: string }>((done) => {
      execFile(
        process.execPath,
        [cli, ...args],
        {
          env: {
            PATH: process.env.PATH,
            HOME: home,
            XDG_CONFIG_HOME: join(home, ".config"),
            PMDR_UPDATE_URL: url,
            ...env,
          },
        },
        (error, stdout, stderr) =>
          done({ code: error ? Number(error.code) : 0, stdout, stderr }),
      );
    });
  }

  it("counts once for the app, then answers a terminal from memory", async () => {
    told();
    const first = await pmdr(["update-check", "--json", "--if-due", "--from", "app"]);
    expect(first).toMatchObject({ code: 0, stderr: "" });
    expect(JSON.parse(first.stdout)).toMatchObject({
      enabled: true,
      latest: "99.0.0",
      // Run from the repo, so there is nothing `pmdr update` could do.
      updateAvailable: false,
      upgradeCommand: "pmdr update",
    });

    await pmdr(["update-check", "--if-due"]);
    expect(requests).toHaveLength(1);
    expect(Object.keys(JSON.parse(requests[0]!.body)).sort()).toEqual([
      "firstThisMonth",
      "firstThisWeek",
      "from",
      "os",
      "version",
    ]);
  });

  it("never contacts the server when off", async () => {
    told();
    await pmdr(["config", "set", "updateCheck", "off"]);
    expect((await pmdr(["update-check"])).stdout).toContain("Update checks are off");
    await pmdr(["config", "set", "updateCheck", "on"]);
    await pmdr(["update-check"], { DO_NOT_TRACK: "1" });
    expect(requests).toEqual([]);
  });

  it("stays out of scripted commands entirely", async () => {
    for (const args of [["status"], ["status", "--json"], ["start", "--detach"], ["stop"]]) {
      expect((await pmdr(args)).stderr).toBe("");
    }
    expect(requests).toEqual([]);
    expect(() => readFileSync(stateFile())).toThrow();
  });

  it("fails loudly when asked by name, quietly in the background", async () => {
    told();
    status = 500;
    expect(await pmdr(["update-check"])).toMatchObject({
      code: 1,
      stderr: expect.stringContaining("Couldn't check for updates"),
    });
    writeFileSync(stateFile(), '{"toldAt":1}');
    const background = await pmdr(["update-check", "--json", "--if-due"]);
    expect(background).toMatchObject({ code: 0, stderr: "" });
    expect(JSON.parse(background.stdout).latest).toBeNull();
    expect(requests).toHaveLength(2);
  });
});
