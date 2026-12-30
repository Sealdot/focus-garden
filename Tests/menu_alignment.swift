// Check rendered ink separately from the AX hit areas in workspace_render.swift.
// Run with the menu_render and volume_acceptance screenshot directories.
import AppKit

struct Card {
    let name: String
    let bitmap: NSBitmapImageRep
    let scale: Int
    let background: CGFloat
    var height: Int { bitmap.pixelsHigh / scale }

    init(_ directory: String, _ name: String) throws {
        self.name = name
        let data = try Data(contentsOf: URL(fileURLWithPath: directory).appendingPathComponent(name + ".png"))
        guard let bitmap = NSBitmapImageRep(data: data), bitmap.pixelsWide.isMultiple(of: 348),
              let paper = bitmap.colorAt(x: 5, y: 5)?.usingColorSpace(.sRGB) else {
            fatalError("Invalid menu image: " + name)
        }
        self.bitmap = bitmap
        scale = bitmap.pixelsWide / 348
        background = paper.greenComponent
    }

    // Read a narrow band in points. Ignore anti-aliasing, hairlines and shadows.
    func ink(_ x: Range<Int>, _ y: Range<Int>) -> (left: Double, right: Double) {
        var first = bitmap.pixelsWide, last = -1
        for column in (x.lowerBound * scale)..<(x.upperBound * scale) {
            for row in (y.lowerBound * scale)..<(y.upperBound * scale) {
                if let color = bitmap.colorAt(x: column, y: row)?.usingColorSpace(.sRGB),
                   abs(color.greenComponent - background) > 0.28 {
                    first = min(first, column)
                    last = max(last, column)
                    break
                }
            }
        }
        precondition(last >= first, "\(name): no ink at \(x), \(y)")
        return (Double(first) / Double(scale), Double(last + 1) / Double(scale))
    }

    func checkHeader() {
        let back = ink(10..<36, 16..<44).left
        let close = ink(316..<338, 16..<44).right
        let title = ink(36..<80, 16..<44).left
        precondition(abs(back - 16) <= 1 && abs(close - 332) <= 1 && abs(title - 44) <= 2,
                     "\(name): back \(back), title \(title), close \(close)")
    }

    func checkRow(center: Int) {
        let band = (center - 10)..<(center + 10)
        let icon = ink(12..<38, band)
        let text = ink(38..<80, band).left
        let mid = (icon.left + icon.right) / 2
        precondition(abs(mid - 26) <= 1.5 && abs(text - 44) <= 2,
                     "\(name): row \(center) icon \(mid), text \(text)")
    }
}

precondition(CommandLine.arguments.count == 3, "Expected menu and volume screenshot directories")
let menu = CommandLine.arguments[1], volume = CommandLine.arguments[2]
for suffix in ["", "-dark", "-en", "-en-dark"] {
    for route in ["more", "duration", "todos", "records", "desktop", "help", "settings",
                  "preferences", "care", "queue", "volume", "volumeRules", "volumeHistory", "quit"] {
        try Card(menu, "page-" + route + suffix).checkHeader()
    }
    try Card(menu, "page-more" + suffix).checkRow(center: 76)
}
for suffix in ["", "-dark", "-en", "-en-dark"] {
    let card = try Card(volume, "headset-default" + suffix)
    card.checkHeader()
    card.checkRow(center: 74)
    card.checkRow(center: card.height - 80)
    card.checkRow(center: card.height - 36)
    let body = card.ink(10..<80, 91..<109).left
    precondition(abs(body - 16) <= 1, "\(card.name): body \(body)")
}
print("PASS 56 menu headers, More rows and headset alignment in English and Chinese, light and dark")
