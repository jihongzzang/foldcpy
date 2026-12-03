#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SVG="$SCRIPT_DIR/foldcpy-icon.svg"
MASTER="$SCRIPT_DIR/foldcpy-icon-1024.png"
OUTPUT="$SCRIPT_DIR/Foldcpy.icns"
TMP_DIR="$(mktemp -d "$SCRIPT_DIR/.foldcpy-icon.XXXXXX")"
ICONSET="$TMP_DIR/Foldcpy.iconset"

cleanup() {
    rm -rf "$TMP_DIR"
}
trap cleanup EXIT

mkdir -p "$ICONSET"

RENDERER=""
if command -v rsvg-convert >/dev/null 2>&1; then
    RENDERER="rsvg-convert"
    rsvg-convert --width 1024 --height 1024 --output "$MASTER" "$SVG"
else
  if command -v qlmanage >/dev/null 2>&1; then
    PREVIEW_DIR="$TMP_DIR/preview"
    mkdir -p "$PREVIEW_DIR"
    PREVIEW="$PREVIEW_DIR/$(basename "$SVG").png"
    if qlmanage -t -s 1024 -o "$PREVIEW_DIR" "$SVG" >/dev/null 2>&1 \
        && [[ -f "$PREVIEW" ]]; then
        cp "$PREVIEW" "$MASTER"
        RENDERER="qlmanage"
    fi
  fi
  if [[ -z "$RENDERER" ]] && command -v sips >/dev/null 2>&1; then
      if sips -s format png "$SVG" --out "$MASTER" >/dev/null 2>&1; then
          sips -z 1024 1024 "$MASTER" >/dev/null
          RENDERER="sips"
      fi
  fi
  if [[ -z "$RENDERER" ]] && command -v swift >/dev/null 2>&1; then
      SWIFT_RENDERER="$TMP_DIR/render-svg.swift"
      cat > "$SWIFT_RENDERER" <<'SWIFT'
import AppKit
import Foundation

guard CommandLine.arguments.count == 3 else { exit(2) }
let source = URL(fileURLWithPath: CommandLine.arguments[1])
let destination = URL(fileURLWithPath: CommandLine.arguments[2])
guard let image = NSImage(contentsOf: source),
      let bitmap = NSBitmapImageRep(
          bitmapDataPlanes: nil,
          pixelsWide: 1024,
          pixelsHigh: 1024,
          bitsPerSample: 8,
          samplesPerPixel: 4,
          hasAlpha: true,
          isPlanar: false,
          colorSpaceName: .deviceRGB,
          bytesPerRow: 0,
          bitsPerPixel: 0
      ) else { exit(3) }

bitmap.size = NSSize(width: 1024, height: 1024)
NSGraphicsContext.saveGraphicsState()
guard let context = NSGraphicsContext(bitmapImageRep: bitmap) else { exit(4) }
NSGraphicsContext.current = context
context.cgContext.clear(CGRect(x: 0, y: 0, width: 1024, height: 1024))
context.imageInterpolation = .high
image.draw(
    in: NSRect(x: 0, y: 0, width: 1024, height: 1024),
    from: .zero,
    operation: .copy,
    fraction: 1
)
NSGraphicsContext.restoreGraphicsState()

guard let png = bitmap.representation(using: .png, properties: [:]) else { exit(5) }
try png.write(to: destination)
SWIFT
      if swift -module-cache-path "$TMP_DIR/module-cache" \
          "$SWIFT_RENDERER" "$SVG" "$MASTER"; then
          RENDERER="AppKit (Swift fallback)"
      fi
  fi
  if [[ -z "$RENDERER" ]]; then
      echo "No working SVG renderer found (rsvg-convert, qlmanage, sips, or AppKit)." >&2
      exit 1
  fi
fi

if ! command -v sips >/dev/null 2>&1; then
    echo "sips is required to create the icon sizes." >&2
    exit 1
fi
if ! command -v iconutil >/dev/null 2>&1; then
    echo "iconutil is required to build Foldcpy.icns." >&2
    exit 1
fi

make_png() {
    local size="$1"
    local name="$2"
    sips -z "$size" "$size" "$MASTER" --out "$ICONSET/$name" >/dev/null
}

make_png 16 icon_16x16.png
make_png 32 icon_16x16@2x.png
make_png 32 icon_32x32.png
make_png 64 icon_32x32@2x.png
make_png 128 icon_128x128.png
make_png 256 icon_128x128@2x.png
make_png 256 icon_256x256.png
make_png 512 icon_256x256@2x.png
make_png 512 icon_512x512.png
make_png 1024 icon_512x512@2x.png

ICON_BUILDER="iconutil"
if ! iconutil -c icns "$ICONSET" -o "$OUTPUT" 2>/dev/null; then
    # Some restricted execution environments prevent iconutil from validating
    # even a complete iconset. Assemble the same PNG-backed ICNS chunks so the
    # script remains usable there; normal macOS runs still use iconutil above.
    ICNS_WRITER="$TMP_DIR/write-icns.swift"
    cat > "$ICNS_WRITER" <<'SWIFT'
import Foundation

guard CommandLine.arguments.count == 3 else { exit(2) }
let iconset = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let destination = URL(fileURLWithPath: CommandLine.arguments[2])
let entries = [
    ("icp4", "icon_16x16.png"),
    ("icp5", "icon_32x32.png"),
    ("icp6", "icon_32x32@2x.png"),
    ("ic07", "icon_128x128.png"),
    ("ic08", "icon_256x256.png"),
    ("ic09", "icon_512x512.png"),
    ("ic10", "icon_512x512@2x.png")
]

func bigEndian(_ value: UInt32) -> Data {
    var encoded = value.bigEndian
    return Data(bytes: &encoded, count: MemoryLayout<UInt32>.size)
}

var body = Data()
for (type, filename) in entries {
    let png = try Data(contentsOf: iconset.appendingPathComponent(filename))
    body.append(type.data(using: .ascii)!)
    body.append(bigEndian(UInt32(png.count + 8)))
    body.append(png)
}
var icns = Data("icns".utf8)
icns.append(bigEndian(UInt32(body.count + 8)))
icns.append(body)
try icns.write(to: destination)
SWIFT
    swift -module-cache-path "$TMP_DIR/module-cache" \
        "$ICNS_WRITER" "$ICONSET" "$OUTPUT"
    ICON_BUILDER="ICNS chunk fallback (iconutil unavailable in this environment)"
fi
echo "Created $OUTPUT and $MASTER using $RENDERER; builder: $ICON_BUILDER."
