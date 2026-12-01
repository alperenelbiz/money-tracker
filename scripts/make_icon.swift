// Draws the app icon — five months of net results as bars on a baseline, the
// summary's green/red net bars: four profits and one loss — into the asset
// catalog's three appearances: light (white), dark (black) and tinted (greys
// the system recolours). Opaque 1024 px PNGs.
//
//     swift scripts/make_icon.swift
//
// Run from the repo root after changing the drawing; commit the PNGs.

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

typealias RGB = (CGFloat, CGFloat, CGFloat)

struct Appearance {
    let file: String
    let background: RGB
    let profit: RGB
    let loss: RGB
}

func rgb(_ hex: UInt32) -> RGB {
    (CGFloat((hex >> 16) & 0xFF) / 255, CGFloat((hex >> 8) & 0xFF) / 255, CGFloat(hex & 0xFF) / 255)
}

// FinanceColor.income / .expense: the deep shades on white, the bright ones on black.
let appearances = [
    Appearance(file: "AppIcon.png", background: (1, 1, 1), profit: rgb(0x1F8A3B), loss: rgb(0xC9252F)),
    Appearance(file: "AppIcon-Dark.png", background: (0, 0, 0), profit: rgb(0x32D74B), loss: rgb(0xFF453A)),
    Appearance(file: "AppIcon-Tinted.png", background: (0, 0, 0), profit: (1, 1, 1), loss: (0.55, 0.55, 0.55)),
]

let size = 1024
let unit = CGFloat(size) / 100
// On a 100-unit square: five bars across a 70-unit band inset 15, 4 apart,
// on a baseline 61 from the top, so the drawing sits centred (23 to 77).
let inset: CGFloat = 15, gap: CGFloat = 4, corner: CGFloat = 3, baseline: CGFloat = 61
let nets: [CGFloat] = [18, 26, -16, 30, 38]
let barWidth = (100 - 2 * inset - CGFloat(nets.count - 1) * gap) / CGFloat(nets.count)

let folder = URL(fileURLWithPath: "MoneyTracker/Resources/Assets.xcassets/AppIcon.appiconset")

for appearance in appearances {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    guard let context = CGContext(
        data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: space,
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
    ) else { fatalError("no context") }

    let (r, g, b) = appearance.background
    context.setFillColor(red: r, green: g, blue: b, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: size, height: size))

    for (index, net) in nets.enumerated() {
        let (cr, cg, cb) = net >= 0 ? appearance.profit : appearance.loss
        context.setFillColor(red: cr, green: cg, blue: cb, alpha: 1)
        let x = inset + CGFloat(index) * (barWidth + gap)
        let top = net >= 0 ? baseline - net : baseline
        // CoreGraphics counts y from the bottom.
        let rect = CGRect(x: x * unit, y: (100 - top - abs(net)) * unit, width: barWidth * unit, height: abs(net) * unit)
        context.addPath(CGPath(roundedRect: rect, cornerWidth: corner * unit, cornerHeight: corner * unit, transform: nil))
        context.fillPath()
    }

    let url = folder.appendingPathComponent(appearance.file)
    guard let image = context.makeImage(),
          let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
    else { fatalError("cannot write \(url.path)") }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else { fatalError("cannot write \(url.path)") }
    print("wrote \(url.path)")
}
