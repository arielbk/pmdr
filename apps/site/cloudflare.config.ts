// pmdr.app: the static product page plus one Worker route for the Mac-download waitlist.
// Vite builds the page; the Cloudflare Vite plugin hands the output to cf as the assets.
// Only /api/* runs the Worker; everything else is served straight from the assets.
import { bindings, defineConfig } from "cf/config";

export default defineConfig({
  worker: {
    name: "pmdr-site",
    compatibilityDate: "2026-12-01",
    entrypoint: "./worker/index.js",
    assets: {
      notFoundHandling: "404-page",
      runWorkerFirst: ["/api/*"],
    },
    env: {
      // No id: `cf deploy` creates the database on the first deploy if it's missing.
      DB: bindings.d1({ name: "pmdr-waitlist" }),
    },
    // www.pmdr.app lives outside this config: a proxied AAAA 100:: record plus a zone
    // redirect rule ("Redirects" ruleset) that 301s it to pmdr.app, keeping path and query.
    domains: ["pmdr.app"],
  },
});
