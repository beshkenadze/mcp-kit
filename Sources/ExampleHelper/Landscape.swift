import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Generate every frame in memory. The helper needs no window or source files.
enum Landscape {
    enum Failure: Error { case drawing, encoding }

    static func render(frame: Int, format: Format) throws -> Data {
        let space = CGColorSpaceCreateDeviceRGB()
        guard let c = CGContext(data: nil, width: 960, height: 540, bitsPerComponent: 8,
                                bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { throw Failure.drawing }

        let t = CGFloat(frame) / 239
        let sun = CGPoint(x: 355 + 345 * t, y: 460 - 310 * t)
        func color(_ rgb: Int, _ alpha: CGFloat = 1) -> CGColor {
            func channel(_ shift: Int) -> CGFloat { CGFloat((rgb >> shift) & 255) / 255 }
            return CGColor(red: channel(16), green: channel(8), blue: channel(0), alpha: alpha)
        }
        func gradient(_ bottom: CGFloat, _ top: CGFloat, _ colors: [CGColor]) throws {
            guard let fill = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: nil)
            else { throw Failure.drawing }
            c.drawLinearGradient(fill, start: CGPoint(x: 0, y: bottom), end: CGPoint(x: 0, y: top), options: [])
        }
        func polygon(_ points: [(CGFloat, CGFloat)], _ fill: CGColor) {
            c.setFillColor(fill)
            c.addLines(between: points.map { CGPoint(x: $0.0, y: $0.1) })
            c.closePath()
            c.fillPath()
        }
        try gradient(160, 540, [color(0xffcf80), color(0xff8664), color(0xb05985), color(0x463870)])
        c.setFillColor(color(0x211c58, t * 0.53))
        c.fill(CGRect(x: 0, y: 160, width: 960, height: 380))
        for i in 1...96 {
            let x = (i * 193 + i * i * 7) % 960
            let y = 357 + (i * 73) % 183
            c.setFillColor(color(0xfff9cd, t * 0.85))
            c.fillEllipse(in: CGRect(x: x, y: y, width: 1 + i % 3, height: 1 + i % 3))
        }
        for radius: CGFloat in [121, 93, 66] {
            c.setFillColor(color(0xffedac, radius == 66 ? 1 : 0.10))
            c.fillEllipse(in: CGRect(x: sun.x-radius, y: sun.y-radius, width: radius*2, height: radius*2))
        }
        for i in 0..<7 {
            let x = CGFloat((i * 313 + frame) % 1160) - 160
            let y = CGFloat(312 + i * 19)
            polygon([(x,y), (x+64,y+7), (x+165,y+2), (x+82,y-2)], color(0xffcb98, 0.4))
        }
        polygon([(0,160),(0,284),(190,345),(311,244),(379,278),(522,198),(667,260),
                 (704,244),(814,334),(960,287),(960,160)], color(0x97507b))
        polygon([(0,166),(0,288),(135,373),(326,222),(379,230),(488,166)], color(0x603e72))
        polygon([(135,373),(326,222),(228,260),(202,295),(176,296)], color(0xc16483))
        polygon([(480,160),(643,207),(674,196),(847,322),(960,256),(960,160)], color(0x52366a))
        polygon([(0,160),(0,310),(208,209),(262,215),(440,160)], color(0x382e5b))
        try gradient(0, 164, [color(0x342f62), color(0x975586), color(0xf19278)])
        for i in 1...95 {
            let y = CGFloat((i * 47) % 162)
            let width = CGFloat(2 + (i * 17) % 106)
            let x = sun.x + sin(CGFloat(i) * 7.8 + t * 24) * (180 - y) * 0.49
            c.setFillColor(color(0xffdf96, (1 - t) * (0.25 + y / 180)))
            c.fill(CGRect(x: x - width / 2, y: y, width: width, height: i % 4 == 0 ? 3 : 1))
        }
        let ink = color(0x171c3a)
        polygon([(0,0),(0,190),(166,120),(193,101),(405,57),(253,38),(344,0)], ink)
        polygon([(960,0),(960,233),(846,155),(701,122),(867,102),(767,62),(615,0)], ink)
        for i in 0..<48 {
            let x = CGFloat(i * 6)
            let left = i % 2 == 0
            let center = left ? x : 960 - x * 0.82
            let base = left ? 144 - x * 0.36 : 168 - x * 0.17
            let height = (1 - x / 340) * CGFloat(66 + (i * 53) % 173)
            for level in 0..<5 {
                let half = height * (0.12 - CGFloat(level) * 0.017)
                let y = base + CGFloat(level) * height * 0.16
                polygon([(center-half,y),(center,y+height*0.36),(center+half,y)], ink)
            }
        }
        let data = NSMutableData()
        let type: UTType = format == .png ? .png : .jpeg
        guard let image = c.makeImage(),
              let destination = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil)
        else { throw Failure.encoding }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw Failure.encoding }
        return data as Data
    }
}
