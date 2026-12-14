#!/usr/bin/env python3
"""Export Game Center achievement images for WordFlora badges.

Writes one 1024 x 1024 RGB PNG (no alpha, 72 dpi) per achievement, named after its achievement ID:
  wf.badge.<id>.t1.png  (bronze art, badge_<id>_t1)
  wf.badge.<id>.t3.png  (gold art,   badge_<id>_t3)
for every badge in WordFlora/Resources/Badges.json except the excluded ones (see docs/setup/game-center-records.md).

Art sources:
  - Image badges: the SVG in WordFlora/Assets.xcassets/BadgeArt/badge_<id>_t<n>.imageset, rasterised by AppKit (NSImage).
  - Drawn badges (BadgeArtView.drawn, today only "weathered"): WeatheredBadgeArt from
    WordFlora/Components/WeatherKitArt.swift, rendered with SwiftUI's ImageRenderer.
Both are drawn on the app's light background (appBackground, #FAF7F0), so the PNG has no transparency.

Needs macOS with Xcode command line tools (swiftc) and Pillow. Usage:
  python3 tools/export_gc_badge_png.py --out /path/to/output/dir
"""

import argparse
import json
import pathlib
import subprocess
import sys
import tempfile

from PIL import Image

ROOT = pathlib.Path(__file__).resolve().parent.parent
BADGES = ROOT / "WordFlora/Resources/Badges.json"
BADGE_ART = ROOT / "WordFlora/Assets.xcassets/BadgeArt"
KIT_ART = ROOT / "WordFlora/Components/WeatherKitArt.swift"
EXCLUDED = {"sharer", "lantern_keeper"}
DRAWN = {"weathered"}
TIERS = (1, 3)
SIZE = 1024
BACKGROUND = (0xFA, 0xF7, 0xF0)

RENDERER = r"""
import AppKit
import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

let size = CGFloat(Int(CommandLine.arguments[1])!)
let bg = NSColor(srgbRed: 0xFA / 255.0, green: 0xF7 / 255.0, blue: 0xF0 / 255.0, alpha: 1)

func writePNG(_ cg: CGImage, _ path: String) {
    let rep = NSBitmapImageRep(cgImage: cg)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}

func flattened(_ draw: (CGContext) -> Void) -> CGImage {
    let ctx = CGContext(data: nil, width: Int(size), height: Int(size), bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    ctx.setFillColor(bg.cgColor)
    ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))
    draw(ctx)
    return ctx.makeImage()!
}

@MainActor func run() {
    // Arguments: size, then pairs of "svg:<in>|<out>" or "drawn:<tier>|<out>".
    for job in CommandLine.arguments.dropFirst(2) {
        let parts = job.split(separator: "|", maxSplits: 1).map(String.init)
        let (kind, out) = (parts[0], parts[1])
        if kind.hasPrefix("svg:") {
            guard let img = NSImage(contentsOf: URL(fileURLWithPath: String(kind.dropFirst(4)))) else {
                FileHandle.standardError.write("cannot load \(kind)\n".data(using: .utf8)!); exit(1)
            }
            let cg = flattened { ctx in
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
                img.draw(in: NSRect(x: 0, y: 0, width: size, height: size))
                NSGraphicsContext.restoreGraphicsState()
            }
            writePNG(cg, out)
        } else if kind.hasPrefix("drawn:") {
            let tier = Int(kind.dropFirst(6))!
            let renderer = ImageRenderer(content: WeatheredBadgeArt(tier: tier).frame(width: size, height: size))
            renderer.scale = 1
            guard let art = renderer.cgImage else { FileHandle.standardError.write("render failed\n".data(using: .utf8)!); exit(1) }
            writePNG(flattened { $0.draw(art, in: CGRect(x: 0, y: 0, width: size, height: size)) }, out)
        }
    }
}

MainActor.assumeIsolated { run() }
"""


def kit_art_subset():
    """WeatherKitArt.swift without the views that need other app types (helpers, stickers, BadgeArtView)."""
    drop = ("struct HelperArt", "struct StickerArt", "struct BadgeArtView")
    kept, skipping = [], False
    for line in KIT_ART.read_text().splitlines():
        if line.startswith(drop):
            skipping = True
            while kept and kept[-1].startswith("///"):
                kept.pop()
        if not skipping:
            kept.append(line)
        elif line == "}":
            skipping = False
    return "\n".join(kept) + "\n"


def achievements():
    badges = json.loads(BADGES.read_text())
    return [b["id"] for b in badges if b["id"] not in EXCLUDED]


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--out", required=True, type=pathlib.Path, help="output directory (created if missing)")
    args = ap.parse_args()
    out = args.out.resolve()
    out.mkdir(parents=True, exist_ok=True)

    jobs, files = [], []
    for badge in achievements():
        for tier in TIERS:
            png = out / f"wf.badge.{badge}.t{tier}.png"
            if badge in DRAWN:
                jobs.append(f"drawn:{tier}|{png}")
            else:
                svg = BADGE_ART / f"badge_{badge}_t{tier}.imageset" / f"badge_{badge}_t{tier}.svg"
                if not svg.exists():
                    sys.exit(f"missing art: {svg}")
                jobs.append(f"svg:{svg}|{png}")
            files.append(png)

    with tempfile.TemporaryDirectory() as tmp:
        tmp = pathlib.Path(tmp)
        (tmp / "main.swift").write_text(RENDERER)
        (tmp / "WeatherKitArt.swift").write_text(kit_art_subset())
        exe = tmp / "render"
        subprocess.run(["xcrun", "swiftc", "-O", "-o", str(exe),
                        str(tmp / "main.swift"), str(tmp / "WeatherKitArt.swift")], check=True)
        subprocess.run([str(exe), str(SIZE), *jobs], check=True)

    # Normalise: 8-bit RGB, no alpha, 72 dpi.
    for png in files:
        with Image.open(png) as im:
            rgb = Image.new("RGB", im.size, BACKGROUND)
            rgb.paste(im.convert("RGBA"), mask=im.convert("RGBA").split()[3])
        if rgb.size != (SIZE, SIZE):
            sys.exit(f"{png.name}: size {rgb.size}")
        rgb.save(png, "PNG", dpi=(72, 72))
    print(f"wrote {len(files)} PNGs to {out}")


if __name__ == "__main__":
    main()
