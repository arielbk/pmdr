import { defineConfig } from "vitest/config";

export default defineConfig({
  test: {
    environment: "node",
    globalSetup: ["src/__tests__/helpers/global-build.ts"],
  },
});
