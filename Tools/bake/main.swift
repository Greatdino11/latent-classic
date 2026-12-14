import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

// Bakes Latent's film stocks into small 3D LUTs for Latent Classic.
//
// Input of each table is a JPEG's own sRGB value (what the iPhone 4S camera gives), so the phone needs no colour
// maths at all: it looks the pixel up and gets the print. The baking follows Latent's path for JPEG/SDR sources
// exactly: sRGB -> linear, the stock's exposure bias, expand back toward scene light, then LUT.transform.
//
// Layout: an N*N by N RGBA8 image, blue slices side by side: texel (r + b*N, g). Written raw (no PNG decode on the phone).
//
// Usage: bake <output Resources dir>

let N = 32
let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Resources")
let lutDir = out.appendingPathComponent("LUTs")
try FileManager.default.createDirectory(at: lutDir, withIntermediateDirectories: true)

func bake(_ stock: FilmStock) -> Data {
    var bytes = [UInt8](repeating: 255, count: N * N * N * 4)
    let gain = pow(2.0, stock.exposureBias)
    var axis = [Double](repeating: 0, count: N)
    for i in 0..<N { axis[i] = LUT.expand(LUT.srgbToLinear(Double(i) / Double(N - 1)) * gain) }
    for b in 0..<N {
        for g in 0..<N {
            for r in 0..<N {
                let c = LUT.transform(RGB(axis[r], axis[g], axis[b]), stock)
                let o = (g * N * N + b * N + r) * 4
                bytes[o] = UInt8((c.x * 255).rounded())
                bytes[o + 1] = UInt8((c.y * 255).rounded())
                bytes[o + 2] = UInt8((c.z * 255).rounded())
            }
        }
    }
    return Data(bytes)
}

func components(_ c: RGB) -> [Double] { [c.x, c.y, c.z] }

var list: [[String: Any]] = []
for stock in FilmStock.all {
    try bake(stock).write(to: lutDir.appendingPathComponent("\(stock.id).lut"))
    // A small swatch of the stock's colour chart for the picker chip (sRGB 0-1).
    let chart = LUT.chart.map { components(LUT.preview($0, stock)) }
    list.append([
        "id": stock.id, "name": stock.name, "iso": stock.iso, "blurb": stock.blurb,
        "mono": stock.isMonochrome, "exposureBias": stock.exposureBias,
        "grain": stock.grain, "grainSize": stock.grainSize,
        "halation": stock.halation, "halationTint": components(stock.halationTint),
        "bloom": stock.bloom, "softness": stock.softness, "vignette": stock.vignette,
        "chart": chart,
    ])
    print("baked \(stock.id)")
}
let plist = try PropertyListSerialization.data(fromPropertyList: list, format: .xml, options: 0)
try plist.write(to: out.appendingPathComponent("Stocks.plist"))

// App icons and the launch image, drawn here so the repo needs no image editor.
func png(_ w: Int, _ h: Int, _ name: String, _ draw: (CGContext) -> Void) {
    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    draw(ctx)
    let dest = CGImageDestinationCreateWithURL(out.appendingPathComponent(name) as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
    CGImageDestinationFinalize(dest)
}
func icon(_ s: Int, _ name: String) {
    png(s, s, name) { c in
        let f = CGFloat(s)
        c.setFillColor(CGColor(srgbRed: 0.09, green: 0.08, blue: 0.075, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: f, height: f))
        // a film canister's window: an orange ring around a dark lens
        c.setFillColor(CGColor(srgbRed: 0.96, green: 0.55, blue: 0.16, alpha: 1))
        c.fillEllipse(in: CGRect(x: f * 0.2, y: f * 0.2, width: f * 0.6, height: f * 0.6))
        c.setFillColor(CGColor(srgbRed: 0.09, green: 0.08, blue: 0.075, alpha: 1))
        c.fillEllipse(in: CGRect(x: f * 0.32, y: f * 0.32, width: f * 0.36, height: f * 0.36))
        c.setFillColor(CGColor(srgbRed: 0.98, green: 0.92, blue: 0.80, alpha: 1))
        c.fillEllipse(in: CGRect(x: f * 0.52, y: f * 0.52, width: f * 0.08, height: f * 0.08))
    }
}
icon(57, "Icon.png"); icon(114, "Icon@2x.png")
png(640, 960, "Default@2x.png") { c in c.setFillColor(CGColor(gray: 0, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: 640, height: 960)) }
png(320, 480, "Default.png") { c in c.setFillColor(CGColor(gray: 0, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: 320, height: 480)) }
print("wrote \(list.count) stocks to \(out.path)")
