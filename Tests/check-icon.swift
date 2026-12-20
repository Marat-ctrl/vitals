import AppKit

let url = URL(fileURLWithPath: CommandLine.arguments[1])
let data = try Data(contentsOf: url)
guard let bitmap = NSBitmapImageRep(data: data) else { exit(1) }
let x = bitmap.pixelsWide
let y = bitmap.pixelsHigh
guard let corner = bitmap.colorAt(x: 0, y: 0),
      let tile = bitmap.colorAt(x: x / 4, y: y / 4)?.usingColorSpace(.sRGB),
      let pulse = bitmap.colorAt(x: Int(Double(x) * 0.28), y: Int(Double(y) * 0.52))?.usingColorSpace(.sRGB),
      corner.alphaComponent < 0.03, tile.alphaComponent > 0.97,
      max(tile.redComponent, tile.greenComponent, tile.blueComponent) < 0.12,
      min(pulse.redComponent, pulse.greenComponent, pulse.blueComponent) > 0.8 else { exit(2) }
print("Icon: transparent corner, black tile, white pulse")
