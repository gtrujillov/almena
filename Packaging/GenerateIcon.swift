//
//  GenerateIcon.swift
//  Almena
//
//  Created by Gonzalo Trujillo Vallejo on 29/12/2026.
//

import AppKit
import SwiftUI

// Render the same mark used in the title bar at every native icon size.
@main
struct GenerateIcon {
    static func main() throws {
        let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for size in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let name = "icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png"
                try render(size * scale).write(to: directory.appendingPathComponent(name))
            }
        }
    }

    static func render(_ pixels: Int) -> Data {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8,
                                bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let scale = CGFloat(pixels) / 1024
        context.translateBy(x: 0, y: CGFloat(pixels))
        context.scaleBy(x: scale, y: -scale)

        func gradient(_ top: CGColor, _ bottom: CGColor, from: CGPoint, to: CGPoint) {
            let paint = CGGradient(colorsSpace: space, colors: [top, bottom] as CFArray, locations: [0, 1])!
            context.drawLinearGradient(paint, start: from, end: to,
                                       options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }

        let tile = NSBezierPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824),
                                xRadius: 185, yRadius: 185).cgPath
        context.saveGState()
        context.addPath(tile)
        context.setShadow(offset: CGSize(width: 0, height: -12 * scale), blur: 20 * scale,
                          color: CGColor(gray: 0, alpha: 0.24))
        context.fillPath()
        context.restoreGState()

        context.addPath(tile)
        context.clip()
        // Night sky behind the wall, with a warmer horizon.
        gradient(CGColor(srgbRed: 0.07, green: 0.10, blue: 0.18, alpha: 1),
                 CGColor(srgbRed: 0.17, green: 0.27, blue: 0.47, alpha: 1),
                 from: CGPoint(x: 512, y: 100), to: CGPoint(x: 512, y: 924))
        context.addPath(tile)
        context.setStrokeColor(CGColor(gray: 1, alpha: 0.16))
        context.setLineWidth(8)
        context.strokePath()

        let area = CGRect(x: 212, y: 218, width: 600, height: 600)
        let wall = AlmenaWall().path(in: area).cgPath
        let light = AlmenaLight().path(in: area).cgPath
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: -14 * scale), blur: 30 * scale, color: CGColor(gray: 0, alpha: 0.4))
        context.addPath(wall)
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fillPath(using: .evenOdd)
        context.restoreGState()
        context.saveGState()
        context.addPath(wall)
        context.clip(using: .evenOdd)
        gradient(CGColor(srgbRed: 0.98, green: 0.97, blue: 0.94, alpha: 1), CGColor(srgbRed: 0.79, green: 0.83, blue: 0.90, alpha: 1),
                 from: CGPoint(x: 512, y: 290), to: CGPoint(x: 512, y: 760))
        context.restoreGState()
        // The only light in the scene: the cursor that is waiting for you.
        context.setShadow(offset: .zero, blur: 46 * scale, color: CGColor(srgbRed: 1, green: 0.66, blue: 0.2, alpha: 0.95))
        context.addPath(light)
        context.setFillColor(CGColor(srgbRed: 1, green: 0.71, blue: 0.28, alpha: 1))
        context.fillPath()
        return NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
    }
}
