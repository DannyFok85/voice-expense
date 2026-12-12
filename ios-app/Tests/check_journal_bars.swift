import AppKit
import Foundation

let image = NSBitmapImageRep(data: try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])))!
for fraction in [0.07, 0.965] {
    var blue = 0
    for step in 1...80 {
        let x = image.pixelsWide * step / 81
        let y = Int(Double(image.pixelsHigh) * fraction)
        guard let color = image.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
        if color.blueComponent - color.redComponent > 0.28 && color.greenComponent > 0.40 {
            blue += 1
        }
    }
    print("Journal bar at", fraction, "blue samples:", blue, "/ 80")
    guard blue >= 40 else { exit(1) }
}
