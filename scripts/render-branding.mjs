#!/usr/bin/env node
// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only
//
// Renders every bundled branding PNG from the SVG sources in assets/branding.
// Requires: npm install sharp   (run once in the repository root)
//
// Size contract (NSImage derives points from the PNG density: pt = px / dpi * 72):
//   app-icon-light.svg / app-icon-dark.svg -> AppIconLight/Dark.png  1024x1024 px @ 72 dpi  (= 1024 pt)
//   menubar-icon.svg                       -> MenuBarIcon.png          trimmed to 60x36 px @ 144 dpi (= 30x18 pt, @2x)
// The menu bar PNG is trimmed to the glyph content and shipped in both MacGlanzUI and MacGlanzAgent.

import sharp from "sharp";
import { fileURLToPath } from "node:url";
import path from "node:path";
import fs from "node:fs";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");

const jobs = [
  {
    svg: "assets/branding/app-icon-light.svg",
    out: "macos/Sources/MacGlanzUI/Resources/AppIconLight.png",
    size: 1024,
    dpi: 72,
  },
  {
    svg: "assets/branding/app-icon-dark.svg",
    out: "macos/Sources/MacGlanzUI/Resources/AppIconDark.png",
    size: 1024,
    dpi: 72,
  },
  {
    svg: "assets/branding/menubar-icon.svg",
    out: "macos/Sources/MacGlanzUI/Resources/MenuBarIcon.png",
    trim: true,
    height: 36,
    dpi: 144,
  },
  {
    svg: "assets/branding/menubar-icon.svg",
    out: "macos/Sources/MacGlanzAgent/Resources/MenuBarIcon.png",
    trim: true,
    height: 36,
    dpi: 144,
  },
];

for (const job of jobs) {
  const src = path.join(root, job.svg);
  // Rasterize at 2x the output so downscaling stays crisp, then stamp the contract dpi.
  const renderDpi = job.dpi * 2;
  let pipeline = sharp(src, { density: renderDpi });
  if (job.trim) {
    pipeline = pipeline.trim();
  }
  pipeline = job.size ? pipeline.resize(job.size, job.size) : pipeline.resize({ height: job.height });
  const buf = await pipeline.withMetadata({ density: job.dpi }).png().toBuffer();
  const meta = await sharp(buf).metadata();
  fs.writeFileSync(path.join(root, job.out), buf);
  console.log(`${job.out}  ${meta.width}x${meta.height} px @ ${job.dpi} dpi (${(meta.width / job.dpi * 72).toFixed(1)}x${(meta.height / job.dpi * 72).toFixed(1)} pt)`);
}

// AppIcon.icns for the bundled .app (CFBundleIconFile). The system segments this bitmap into
// foreground/background layers and derives the Dark/Tinted icon styles itself (HIG: app icons).
const ICNS_TYPES = { ic07: 128, ic08: 256, ic09: 512, ic10: 1024, ic11: 32, ic12: 64, ic13: 256, ic14: 512 };
const icnsEntries = [];
for (const [type, size] of Object.entries(ICNS_TYPES)) {
  const png = await sharp(path.join(root, "assets/branding/app-icon-light.svg"), { density: size / 512 * 72 * 2 })
    .resize(size, size)
    .png()
    .toBuffer();
  const header = Buffer.alloc(8);
  header.write(type, 0, "ascii");
  header.writeUInt32BE(8 + png.length, 4);
  icnsEntries.push(header, png);
}
const icnsBody = Buffer.concat(icnsEntries);
const icns = Buffer.alloc(8 + icnsBody.length);
icns.write("icns", 0, "ascii");
icns.writeUInt32BE(8 + icnsBody.length, 4);
icnsBody.copy(icns, 8);
fs.writeFileSync(path.join(root, "macos/AppIcon.icns"), icns);
console.log(`macos/AppIcon.icns  ${icns.length} bytes (${Object.keys(ICNS_TYPES).length} PNG entries)`);
