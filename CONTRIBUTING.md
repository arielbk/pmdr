# Contributing to pmdr

## Repo layout

```
apps/
  cli/        # `pmdr` binary — Node/TypeScript, citty. Owns session state.
  menubar/    # Native macOS menubar app (Swift / Xcode). Thin client over the CLI.
packages/
  ui/                # Shared React component stubs
  eslint-config/     # Shared ESLint config
  typescript-config/ # Shared tsconfig presets
```

`apps/menubar` lives outside the Turbo pipeline — it has its own Xcode toolchain. Everything else is wired through Turborepo + pnpm.

`docs/` holds per-feature specs, task breakdowns, implementation logs, and QA notes. It is **local-only and not tracked in Git** (see `.gitignore`) — these are working implementation details, not part of the shipped repo history.

## Requirements

- Node 20.12+ and pnpm 9
- (Menubar only) macOS 14+, Xcode 15+, and [XcodeGen](https://github.com/yonaskolb/XcodeGen): `brew install xcodegen`

## Developing

```sh
pnpm setup        # install, build, and link the local `pmdr` build onto your PATH
pnpm dev          # watch mode across the JS workspace
pnpm build        # rebuild the CLI
```

`pnpm setup` links the working-tree build globally (replacing any npm-installed `pmdr` on your PATH) so you can dogfood changes.

### Releasing

A release is **one version**, decided up front and stamped before anything is built:

```sh
pnpm release:version X.Y.Z                     # stamp both manifests: CLI package + MARKETING_VERSION
pnpm menubar:zip                               # build the app zip from the stamped sources
pnpm release:pmdr -- --dry-run --version X.Y.Z # verify the tarball
pnpm release:pmdr -- --version X.Y.Z           # build, pack, publish to npm
```

The stamp comes first because the zip bakes in whatever `MARKETING_VERSION` said when it was built — build it before stamping and the release will refuse the stale zip. In place of `pnpm menubar:zip` you can take the CI-built app with `gh run download --name pmdr-app --dir apps/cli/bundled-app`, as long as CI built it from the same stamped commit (`--app-artifact <downloaded-dir>` lets the release stage a downloaded directory for you).

The flow lives in `apps/cli/src/release.ts`; `release:pmdr` stamps `apps/cli/package.json`, builds, `npm pack`s to `dist/releases/`, and publishes — it never writes `MARKETING_VERSION`, which is `release:version`'s job. Tagging and the GitHub release are manual.

A published release must carry the menubar app: the release refuses to stamp or publish unless `apps/cli/bundled-app/pmdr-app.zip` and its version sidecar are in place, and after packing it checks that the tarball really contains them. `--allow-missing-app` publishes a CLI-only release on purpose.

It must also carry the _current_ app: the released version, the bundled zip's version and `MARKETING_VERSION` in `apps/menubar/project.yml` must all be the same number — any two agreeing is not enough. Shipping a zip built from older sources is worse than shipping none — `pmdr app install` only moves you to a newer version than the one installed, so a stale zip pins every user to the old app and leaves `pmdr app status` calling it up to date, and a zip matching its sources but not the released version does exactly that too. `--allow-missing-app` does not waive this; it permits shipping no app, not the wrong one. Prerelease versions are refused whenever a zip is present — a prerelease has to be a CLI-only release.

`.github/workflows/menubar-app.yml` is where the app binary comes from: a macOS runner runs `xcodegen`, builds Release, checks the zip with `scripts/verify-menubar-zip.sh` (signature valid, every Mach-O universal), uploads it as the `pmdr-app` artifact, and then runs the install integration test against that zip, plus the login item tests. The full CLI test suite, lint and typecheck run in a separate Linux job in the same workflow, so they don't wait for a macOS runner.

## Running the menubar app

```sh
pnpm menubar           # build Debug and launch pmdr.app
pnpm menubar:gen       # regenerate pmdr-menubar.xcodeproj (run after editing project.yml)
```

`pnpm menubar` calls [`scripts/menubar-run.sh`](scripts/menubar-run.sh): it generates the Xcode project on first run, builds the Debug scheme, kills any running `pmdr` menubar instance, then launches the freshly built `.app`. The app appears only in the menubar (no Dock icon). It needs the `pmdr` CLI on your PATH — `pnpm setup` handles that.

**First-time setup gotcha:** if `xcodebuild` fails to load `IDESimulatorFoundation` or another plug-in (common right after an Xcode update), run `xcodebuild -runFirstLaunch` to install missing components, then retry.

See [`apps/menubar/README.md`](apps/menubar/README.md) for build/test details and the global hotkey.
