# pmdr Bezel

`pmdr-app-icon.svg` is the source for the README and the macOS app icon.
The Bezel tile from Paper is 256 units wide with a centered 204-unit dial.
It scales to 824 px on the 1024 px macOS canvas, leaving 100 px on each side
for the shadow and the spacing between icons in Finder.

Run `pnpm brand:assets` after editing the SVG. The script uses
`@resvg/resvg-js` to render the sizes in `AppIcon.appiconset`. Xcode compiles
the icon into the bundle and `verify-menubar-zip.sh` checks for
`AppIcon.icns` in release builds.

`BrandIcon.templateImage(_:remaining:size:)` draws a separate 16 pt
monochrome template for the menu bar. AppKit supplies the tint. The arc
drains with the countdown, with a heavier stroke for focus and a hairline
for breaks. Pausing dims the arc and digits while leaving the pause bars
at full contrast. Idle shows only the empty ring.
