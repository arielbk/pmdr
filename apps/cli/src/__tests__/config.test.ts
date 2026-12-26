import { describe, it, expect, beforeEach, afterEach, vi } from "vitest";
import {
  existsSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { createConfigModule } from "../config.js";
import { runConfigCommand } from "../commands/config.js";

describe("config read", () => {
  let tmpDir: string;
  let config: ReturnType<typeof createConfigModule>;
  let warn: ReturnType<typeof vi.spyOn>;

  beforeEach(() => {
    tmpDir = mkdtempSync(join(tmpdir(), "pmdr-config-test-"));
    config = createConfigModule(tmpDir);
    warn = vi.spyOn(console, "warn").mockImplementation(() => {});
  });

  afterEach(() => {
    warn.mockRestore();
    rmSync(tmpDir, { recursive: true, force: true });
  });

  it("yields built-in defaults when no config file exists", () => {
    expect(config.readEffectiveConfig()).toEqual({
      focusMinutes: 25,
      shortBreakMinutes: 5,
      longBreakMinutes: 15,
      longBreakEvery: 4,
      dailyGoal: 8,
      focusEndSound: "Glass",
      breakEndSound: "Submarine",
      updateCheck: true,
    });
    expect(warn).not.toHaveBeenCalled();
  });

  it("merges a partial config file over built-in defaults", () => {
    mkdirSync(tmpDir, { recursive: true });
    writeFileSync(
      join(tmpDir, "config.json"),
      JSON.stringify({ focusMinutes: 50, focusEndSound: "Ping" }),
      "utf8",
    );

    expect(config.readEffectiveConfig()).toEqual({
      focusMinutes: 50,
      shortBreakMinutes: 5,
      longBreakMinutes: 15,
      longBreakEvery: 4,
      dailyGoal: 8,
      focusEndSound: "Ping",
      breakEndSound: "Submarine",
      updateCheck: true,
    });
    expect(warn).not.toHaveBeenCalled();
  });

  it("warns and yields defaults when config JSON is malformed", () => {
    mkdirSync(tmpDir, { recursive: true });
    writeFileSync(join(tmpDir, "config.json"), "{", "utf8");

    expect(config.readEffectiveConfig()).toEqual({
      focusMinutes: 25,
      shortBreakMinutes: 5,
      longBreakMinutes: 15,
      longBreakEvery: 4,
      dailyGoal: 8,
      focusEndSound: "Glass",
      breakEndSound: "Submarine",
      updateCheck: true,
    });
    expect(warn).toHaveBeenCalledWith(
      expect.stringContaining("Ignoring malformed config"),
    );
  });

  it("warns and falls back per invalid value while keeping valid sibling keys", () => {
    mkdirSync(tmpDir, { recursive: true });
    writeFileSync(
      join(tmpDir, "config.json"),
      JSON.stringify({
        focusMinutes: 0,
        shortBreakMinutes: -1,
        longBreakMinutes: "15",
        longBreakEvery: 2,
        focusEndSound: "UnknownSound",
        breakEndSound: "Ping",
        extraKey: "ignored",
      }),
      "utf8",
    );

    expect(config.readEffectiveConfig()).toEqual({
      focusMinutes: 25,
      shortBreakMinutes: 5,
      longBreakMinutes: 15,
      longBreakEvery: 2,
      dailyGoal: 8,
      focusEndSound: "Glass",
      breakEndSound: "Ping",
      updateCheck: true,
    });
    expect(warn).toHaveBeenCalledWith(
      expect.stringContaining("Invalid config value for focusMinutes"),
    );
    expect(warn).toHaveBeenCalledWith(
      expect.stringContaining("Invalid config value for shortBreakMinutes"),
    );
    expect(warn).toHaveBeenCalledWith(
      expect.stringContaining("Invalid config value for longBreakMinutes"),
    );
    expect(warn).toHaveBeenCalledWith(
      expect.stringContaining("Invalid config value for focusEndSound"),
    );
  });
});

describe("config command reads", () => {
  it("prints effective config as JSON", () => {
    const writes: string[] = [];

    runConfigCommand({
      args: { json: true },
      config: {
        readEffectiveConfig: () => ({
          focusMinutes: 50,
          shortBreakMinutes: 5,
          longBreakMinutes: 15,
          longBreakEvery: 4,
          dailyGoal: 8,
          focusEndSound: "Glass",
          breakEndSound: "Submarine",
          updateCheck: true,
        }),
      },
      stdout: (text) => writes.push(text),
    });

    expect(JSON.parse(writes.join(""))).toEqual({
      focusMinutes: 50,
      shortBreakMinutes: 5,
      longBreakMinutes: 15,
      longBreakEvery: 4,
      dailyGoal: 8,
      focusEndSound: "Glass",
      breakEndSound: "Submarine",
      updateCheck: true,
    });
  });

  it("prints one effective value for get <key>", () => {
    const writes: string[] = [];

    runConfigCommand({
      args: { command: "get", key: "focusMinutes" },
      config: {
        readEffectiveConfig: () => ({
          focusMinutes: 50,
          shortBreakMinutes: 5,
          longBreakMinutes: 15,
          longBreakEvery: 4,
          dailyGoal: 8,
          focusEndSound: "Glass",
          breakEndSound: "Submarine",
          updateCheck: true,
        }),
      },
      stdout: (text) => writes.push(text),
    });

    expect(writes.join("")).toBe("50\n");
  });
});

describe("config command writes", () => {
  let tmpDir: string;

  beforeEach(() => {
    tmpDir = mkdtempSync(join(tmpdir(), "pmdr-config-test-"));
  });

  afterEach(() => {
    rmSync(tmpDir, { recursive: true, force: true });
  });

  it("persists set values so later gets reflect them", () => {
    const config = createConfigModule(tmpDir);
    const writes: string[] = [];

    runConfigCommand({
      args: { command: "set", key: "focusMinutes", value: "50" },
      config,
      stdout: (text) => writes.push(text),
    });

    runConfigCommand({
      args: { command: "get", key: "focusMinutes" },
      config,
      stdout: (text) => writes.push(text),
    });

    expect(writes.join("")).toBe("focusMinutes=50\n50\n");
  });

  it("rejects invalid set values without writing a config file", () => {
    const config = createConfigModule(tmpDir);

    expect(() =>
      runConfigCommand({
        args: { command: "set", key: "focusMinutes", value: "0" },
        config,
      }),
    ).toThrow("Invalid config value for focusMinutes");

    expect(existsSync(join(tmpDir, "config.json"))).toBe(false);
  });

  it("dailyGoal: set/get round-trip persists the value", () => {
    const config = createConfigModule(tmpDir);
    const writes: string[] = [];

    runConfigCommand({
      args: { command: "set", key: "dailyGoal", value: "6" },
      config,
      stdout: (text) => writes.push(text),
    });

    runConfigCommand({
      args: { command: "get", key: "dailyGoal" },
      config,
      stdout: (text) => writes.push(text),
    });

    expect(writes.join("")).toBe("dailyGoal=6\n6\n");
  });

  it("dailyGoal: rejects value of 0", () => {
    const config = createConfigModule(tmpDir);

    expect(() =>
      runConfigCommand({
        args: { command: "set", key: "dailyGoal", value: "0" },
        config,
      }),
    ).toThrow("Invalid config value for dailyGoal");

    expect(existsSync(join(tmpDir, "config.json"))).toBe(false);
  });

  it("dailyGoal: rejects negative value", () => {
    const config = createConfigModule(tmpDir);

    expect(() =>
      runConfigCommand({
        args: { command: "set", key: "dailyGoal", value: "-3" },
        config,
      }),
    ).toThrow("Invalid config value for dailyGoal");

    expect(existsSync(join(tmpDir, "config.json"))).toBe(false);
  });

  it("preserves unknown keys when setting a known value", () => {
    mkdirSync(tmpDir, { recursive: true });
    writeFileSync(
      join(tmpDir, "config.json"),
      JSON.stringify({ extraKey: "keep-me", focusMinutes: 25 }),
      "utf8",
    );
    const config = createConfigModule(tmpDir);

    runConfigCommand({
      args: { command: "set", key: "shortBreakMinutes", value: "10" },
      config,
      stdout: () => {},
    });

    expect(
      JSON.parse(readFileSync(join(tmpDir, "config.json"), "utf8")),
    ).toEqual({
      extraKey: "keep-me",
      focusMinutes: 25,
      shortBreakMinutes: 10,
    });
  });
});

describe("the updateCheck switch", () => {
  const freshDir = () => mkdtempSync(join(tmpdir(), "pmdr-config-test-"));

  it("accepts on/off and true/false, and stores a boolean", () => {
    const dir = freshDir();
    const config = createConfigModule(dir);
    for (const [value, expected] of [
      ["off", false],
      ["on", true],
      ["false", false],
      ["true", true],
    ] as const) {
      config.setConfigValue("updateCheck", value);
      expect(config.readEffectiveConfig().updateCheck).toBe(expected);
      expect(
        JSON.parse(readFileSync(join(dir, "config.json"), "utf8")).updateCheck,
      ).toBe(expected);
    }
  });

  it("rejects anything else", () => {
    expect(() =>
      createConfigModule(freshDir()).setConfigValue("updateCheck", "maybe"),
    ).toThrow("use on or off");
  });
});
