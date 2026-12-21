# pmdr menubar

Native macOS menubar app for [pmdr](../cli). Thin shell over the CLI: reads via `pmdr status --json`, writes via shelling out to `pmdr`.

Lives outside the Turbo pipeline — separate Xcode toolchain.

## Requirements

- macOS 14+
- Xcode 15+
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) — `brew install xcodegen`

## Run

From the repo root:

```sh
pnpm menubar       # build Debug and launch pmdr.app
pnpm menubar:gen   # regenerate pmdr-menubar.xcodeproj after editing project.yml
```

These wrap [`scripts/menubar-run.sh`](../../scripts/menubar-run.sh) and [`scripts/menubar-gen.sh`](../../scripts/menubar-gen.sh). The run script generates the project on first use, builds Debug, kills any running `pmdr` menubar instance, and launches the freshly built `.app` — no Xcode UI needed.

If `xcodebuild` fails to load a plug-in (e.g. `IDESimulatorFoundation`, common after an Xcode update), run `xcodebuild -runFirstLaunch` once to install missing components, then retry.

To work in Xcode instead:

```sh
pnpm menubar:gen
open apps/menubar/pmdr-menubar.xcodeproj
```

The app is configured with `LSUIElement = true`, so it appears only in the menubar — no Dock icon, no main window. Click the `pmdr` item in the menubar to open its popover, and choose **Quit pmdr** (⌘Q) to terminate.

## Bezel

The dial shows time remaining. Hover over the floating ring for the countdown and controls. Click the project name to change projects. Right-click the timer to hide it or open app actions.

To compare the native views with [Bezel · Final](https://app.paper.design/file/01MA5THZZ61KSGBDJ8280DNJC6/Pa3), run these commands from the repository root. The test renders five popovers, seven floating timer states and three note panels with a fixed clock and sample data.

```sh
scripts/menubar-gen.sh
PMDR_SNAPSHOT_DIR="$PWD/apps/menubar/.derivedData/bezel" scripts/menubar-test.sh BezelSnapshotTests
```

The Settings window follows [Settings · v2](https://app.paper.design/file/01MA5THZZ61KSGBDJ8280DNJC6/Pa4). To export it, run `PMDR_SNAPSHOT_DIR="$PWD/apps/menubar/.derivedData/bezel" scripts/menubar-test.sh SettingsSnapshotTests`. Offscreen windows are never key, so switches draw in their inactive gray there.

The Projects and Insights windows follow the third row of [Bezel · Windows](https://app.paper.design/file/01MA5THZZ61KSGBDJ8280DNJC6/Pa4). To export them, plus the popover and floating timer in a project colour:

```sh
PMDR_SNAPSHOT_DIR="$PWD/apps/menubar/.derivedData/windows" scripts/menubar-test.sh WindowsSnapshotTests
```

Automatic breaks are off by default. In Settings → Timer, turn on **Start breaks automatically** to start a fresh break when the menu bar app observes focus ending. A break already waiting on launch or more than ten seconds old still waits for you. This Mac preference leaves CLI-only behavior unchanged.

In Settings → Focus, turn on **Do Not Disturb during focus**. Do Not Disturb then turns on when a focus block starts, and off when it ends, is stopped, or you quit. A paused block keeps it on. macOS has no API for setting a Focus, so pmdr ships two signed Shortcuts (`Resources/Shortcuts`, made by `scripts/make-focus-shortcuts.py`) and runs them by name. When you turn the setting on, macOS asks you to add each one. If Do Not Disturb or another Focus is already on when a block starts, pmdr leaves it alone. To tell, it asks once for Focus Status access. This only works while the menu bar app is running, and a block that ends on its own can take up to 5 seconds to switch.

A side-by-side preview build can pass `PMDR_APP_ID=dev.pmdr.bezelpreview` to xcodebuild for independent notification permissions and app preferences. Quit the other copy first. Both use the same CLI session, projects, timer durations and global shortcuts.

## Keys

| Key | Where | Does |
| --- | --- | --- |
| ⌃⌥⌘N | anywhere | Summon or dismiss the note capture panel |
| ⌃⌥⌘P | anywhere | Summon or dismiss the floating timer |
| ⌥⌘Return | anywhere | Start / pause / resume the timer (opens the popover if there's no project to resume) |
| ⌘/ | capture panel | Toggle today's note history open and closed |
| Return | capture panel | Save the note (`pmdr note …`) and dismiss |
| Escape | capture panel | Dismiss without saving |
| ⌘, | menubar popover | Open Settings |
| ⌘Q | menubar popover | Quit |

The three global bindings can be changed in **Settings**. Their defaults and persistence live in `PmdrMenubarCore/HotkeyShortcut.swift`; registration in `HotkeyManager.swift`; the panel-local ⌘/ is the disclosure button's `keyboardShortcut` in `CapturePanel/CaptureView.swift`.

## Layout

```
apps/menubar/
├── project.yml                  # XcodeGen spec — generates pmdr-menubar.xcodeproj
├── Resources/
│   └── Info.plist               # LSUIElement = true (menubar-only app)
├── Sources/
│   ├── main.swift               # app entry point, installs AppDelegate
│   ├── AppDelegate.swift        # wiring: client, AppModel, status item, panels, windows, hotkeys
│   ├── AppRouting.swift         # AppDestination + router protocol surfaces use to open windows
│   ├── StatusItemController.swift # NSStatusItem (observes AppModel) + NSPopover host
│   ├── Popover/
│   │   └── PopoverView.swift    # SwiftUI popover: ring, controls, project picker, links
│   ├── Design/                  # shared SwiftUI tokens — use these, don't hard-code
│   │   ├── Tokens.swift         # colors (incl. phase), spacing, radii, type styles
│   │   ├── Motion.swift         # animation presets + transitions (see migration brief)
│   │   ├── OverlaySurfaceModifier.swift # .overlaySurface(): blur + tint + border + shadow
│   │   ├── CapturePanelTokens.swift # capture panel type styles + history motion
│   │   ├── Bezel.swift          # shared dial and phase palette, shared window palette
│   │   ├── FloatingTimerTokens.swift # tokens only the floating timer uses
│   │   ├── InsightsTokens.swift # Projects/Insights window palette, type, radii, card
│   │   ├── ProjectColors.swift  # ProjectColorID → colour, swatch order, menu dots
│   │   ├── SettingsTokens.swift # Settings window palette, metrics and type
│   │   └── BezelFont.swift      # bundled Geist Mono, SF Mono fallback
│   ├── FloatingTimer/
│   │   └── FloatingTimerView.swift # SwiftUI floating timer: ring, hover controls, project menu
│   ├── BrandIcon.swift          # Bezel template image + monospaced menu-bar title
│   ├── HotkeyManager.swift      # Carbon global-hotkey registration + ShortcutRecorderButton
│   ├── MainMenu.swift           # hidden Edit menu so ⌘C/⌘V work in text fields
│   ├── Settings/
│   │   ├── SettingsView.swift   # SwiftUI live-apply cards, cycle strip, sound cards, shortcut recorder
│   │   └── SettingsWindowController.swift # NSWindow shell hosting SettingsView
│   ├── Insights/
│   │   ├── InsightsWindowController.swift # window shell; loads once per open
│   │   └── InsightsView.swift   # weekly stacked bars (Hours/Share), hover tooltip, project trend rows
│   ├── ManageProjects/
│   │   ├── ManageProjectsWindowController.swift # window shell; re-lists on open
│   │   └── ManageProjectsView.swift # sidebar (Active/Archived/New) + detail: rename, colour, archive
│   ├── WindowPresentation.swift # frame autosave, bring-to-front, dark Bezel window chrome
│   ├── CapturePanel/
│   │   ├── CapturePanelController.swift # thin NSPanel shell: keyability, spaces, position, resize
│   │   └── CaptureView.swift    # SwiftUI capture content + "Today · N" history disclosure
│   ├── FloatingTimerPanelController.swift # thin NSPanel shell: position, hover, keyability
│   └── PmdrMenubarCore/         # framework consumed by the app + tests
│       ├── AppModel.swift       # @Observable single source of truth: status, projects, config, intents
│       ├── FloatingTimerState.swift # floating timer presentation + hover / new-project state
│       ├── ObservationLoop.swift # re-runs AppKit render code when observed AppModel state changes
│       ├── CountdownTickScheduler.swift # per-second tick aligned to the countdown
│       ├── HotkeyShortcut.swift  # shortcut/HotkeySettings value types, slots, persistence
│       ├── SettingsModel.swift   # Settings state: clamping, debounced live-apply writes, shortcut conflicts
│       ├── CyclePreview.swift    # one focus/break cycle: segments, total, strip widths
│       ├── LoginItemToggle.swift # cached launch-at-login state, toggled via `pmdr app login`
│       ├── LoginShellEnvironment.swift # resolves user login-shell PATH for CLI subprocesses
│       ├── MenuBarIconStyle.swift # Status → phase / dimming / VoiceOver label
│       ├── CapturePanelState.swift # capture draft, today's notes, history disclosure + sizing
│       ├── NoteHistory.swift     # newest-first ordering + localized capture times
│       ├── OptimisticTimerStatus.swift # expected Status after start/pause/resume/stop
│       ├── OverlaySurface.swift # shared dark surface for both floating overlays
│       ├── PhaseNotifier.swift  # maps poller events to native banners (focus end, break end)
│       ├── InsightsViewModel.swift # Insights state: week range, Hours/Share, axis labels, stale-load guard
│       ├── InsightsDateRange.swift # from/to day-key range passed to `pmdr log`
│       ├── WeeklyInsights.swift  # pure Monday-week aggregation for Insights: per-week hours/shares, project trends + sparklines
│       ├── ProjectColor.swift    # ProjectColorID palette ids (mirror of the CLI's PROJECT_COLORS) + stable fallback
│       ├── ProjectsViewModel.swift # Manage projects state: rename/archive/colour/add via CLI, validation, month totals
│       ├── PmdrClient.swift     # typed Swift client for the `pmdr` CLI
│       ├── StatusPoller.swift   # actor that polls PmdrClient + emits change/phase events
│       └── TitleFormatter.swift # pure Status → "M:SS" / "" formatter
└── Tests/
    └── PmdrMenubarCoreTests/    # XCTest bundle for PmdrMenubarCore
```

The generated `pmdr-menubar.xcodeproj` is git-ignored — regenerate with `xcodegen generate` after changing `project.yml`.

## Tests

Unit tests live under `Tests/PmdrMenubarCoreTests/` and run via the `pmdr-menubar` scheme:

```sh
xcodebuild -scheme pmdr-menubar -destination 'platform=macOS' test
```

`xcodebuild test` needs testmanagerd, which is unavailable in sandboxed or
headless environments. There it fails with `Sandbox restriction` before running a
single test — use the wrapper instead, which builds with `xcodebuild` and drives
the bundle through `xctest` directly:

```sh
./scripts/menubar-test.sh                  # all tests
./scripts/menubar-test.sh OverlaySurfaceTests   # one suite
```

Integration tests that shell out to the real `pmdr` binary are gated behind `PMDR_INTEGRATION=1` and require `pmdr` on PATH:

```sh
PMDR_INTEGRATION=1 xcodebuild -scheme pmdr-menubar -destination 'platform=macOS' test
```
