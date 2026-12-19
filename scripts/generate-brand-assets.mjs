#!/usr/bin/env node

import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { Resvg } from "@resvg/resvg-js";

const root = resolve(dirname(fileURLToPath(import.meta.url)), "..");
const brandDir = resolve(root, "design/brand");

/// The renditions macOS asks for, as `[point size, scale]` pairs.
const appIconRenditions = [
  [16, 1],
  [16, 2],
  [32, 1],
  [32, 2],
  [128, 1],
  [128, 2],
  [256, 1],
  [256, 2],
  [512, 1],
  [512, 2],
];

function write(path, contents) {
  mkdirSync(dirname(path), { recursive: true });
  writeFileSync(path, contents);
}

function renderPng(svg, pngPath, width) {
  const png = new Resvg(svg, { fitTo: { mode: "width", value: width } })
    .render()
    .asPng();
  write(pngPath, png);
}

const appIcon = readFileSync(resolve(brandDir, "pmdr-app-icon.svg"), "utf8");
const appIconDir = resolve(
  root,
  "apps/menubar/Resources/Assets.xcassets/AppIcon.appiconset",
);
for (const [size, scale] of appIconRenditions) {
  const pixels = size * scale;
  renderPng(appIcon, resolve(appIconDir, `pmdr-${pixels}.png`), pixels);
}
write(
  resolve(appIconDir, "Contents.json"),
  `${JSON.stringify(
    {
      images: appIconRenditions.map(([size, scale]) => ({
        filename: `pmdr-${size * scale}.png`,
        idiom: "mac",
        scale: `${scale}x`,
        size: `${size}x${size}`,
      })),
      info: { author: "xcode", version: 1 },
    },
    null,
    2,
  )}\n`,
);

write(
  resolve(root, "apps/menubar/Resources/Assets.xcassets/Contents.json"),
  `${JSON.stringify({ info: { author: "xcode", version: 1 } }, null, 2)}\n`,
);

console.log("Generated the macOS app icon set.");
