#!/usr/bin/env swift
// Renders the Dockimizer app icon to icon_1024.png in the same directory.
// Run from project root: swift scripts/make_icon.swift
import AppKit
import CoreGraphics

let size = CGFloat(1024)
let scriptDir = URL(fileURLWithPath: #file, isDirectory: false).deletingLastPathComponent()
let outputURL = scriptDir.appendingPathComponent("icon_1024.png")

// Create 32-bit RGBA context
let cs = CGColorSpaceCreateDeviceRGB()
guard let ctx = CGContext(
    data: nil, width: Int(size), height: Int(size),
    bitsPerComponent: 8, bytesPerRow: 0, space: cs,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
) else { fatalError("Failed to create CGContext") }

// Flip to screen coords: origin top-left, Y increases downward
ctx.translateBy(x: 0, y: size)
ctx.scaleBy(x: 1, y: -1)

// ── Background ──────────────────────────────────────────────────────────────
ctx.setFillColor(CGColor(red: 26/255, green: 27/255, blue: 46/255, alpha: 1))
ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))

// ── Window (upper-center) ───────────────────────────────────────────────────
let wW: CGFloat = 390, wH: CGFloat = 258
let wX = (size - wW) / 2, wY: CGFloat = 158

let winRect = CGRect(x: wX, y: wY, width: wW, height: wH)
let winPath = CGPath(roundedRect: winRect, cornerWidth: 22, cornerHeight: 22, transform: nil)

// Glass fill
ctx.addPath(winPath); ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.11)); ctx.fillPath()
// Border
ctx.addPath(winPath); ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.72))
ctx.setLineWidth(3.5); ctx.strokePath()

// Title bar separator
ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.22))
ctx.setLineWidth(1.5)
ctx.beginPath()
ctx.move(to: CGPoint(x: wX + 22, y: wY + 46))
ctx.addLine(to: CGPoint(x: wX + wW - 22, y: wY + 46))
ctx.strokePath()

// Traffic-light dots
let dotCY = wY + 23
zip([wX + 24, wX + 48, wX + 72],
    [(CGFloat(1.00), 0.37, 0.35),
     (CGFloat(0.98), 0.73, 0.25),
     (CGFloat(0.27), 0.79, 0.37)]).forEach { (dotX, rgb) in
    ctx.setFillColor(CGColor(red: rgb.0, green: rgb.1, blue: rgb.2, alpha: 0.88))
    ctx.fillEllipse(in: CGRect(x: dotX - 8, y: dotCY - 8, width: 16, height: 16))
}

// ── Downward chevron (∨) ─────────────────────────────────────────────────────
// Sits between window bottom (~416) and dock top (~618)
ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.95))
ctx.setLineWidth(13)
ctx.setLineCap(.round)
ctx.setLineJoin(.round)
ctx.beginPath()
ctx.move(to:    CGPoint(x: size/2 - 88, y: 490))
ctx.addLine(to: CGPoint(x: size/2,      y: 560))
ctx.addLine(to: CGPoint(x: size/2 + 88, y: 490))
ctx.strokePath()

// ── Dock bar (lower third) ───────────────────────────────────────────────────
let dW: CGFloat = 564, dH: CGFloat = 76
let dX = (size - dW) / 2, dY: CGFloat = 620

let dockRect = CGRect(x: dX, y: dY, width: dW, height: dH)
let dockPath = CGPath(roundedRect: dockRect, cornerWidth: 38, cornerHeight: 38, transform: nil)

ctx.addPath(dockPath); ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.83)); ctx.fillPath()

// ── Save ─────────────────────────────────────────────────────────────────────
guard let cgImage = ctx.makeImage() else { fatalError("Failed to make CGImage") }
let rep = NSBitmapImageRep(cgImage: cgImage)
guard let png = rep.representation(using: .png, properties: [:]) else { fatalError("PNG encode failed") }
try! png.write(to: outputURL)
print("✓ \(outputURL.path)")
