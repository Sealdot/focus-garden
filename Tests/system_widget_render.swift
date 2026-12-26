import AppKit
import SwiftUI

// Offscreen test of the production Widget view; the WidgetKit home-screen host is a separate device gate.
@main struct WidgetRenderCheck {
    @MainActor static func main() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let date = Date()
        func snapshot(_ phase: SystemSnapshot.Phase, seconds: Int, lastSync: Date, captured: Date) -> SystemSnapshot {
            SystemSnapshot(scope: "isolated", projects: [.init(id: "p", name: "开发见想")],
                           projectID: "p", projectName: "开发见想", sessionId: "s", revision: 3, phase: phase,
                           task: "做截图导入", latestId: "done", latestNote: "第一张截图进库了", frozenSeconds: seconds,
                           deadline: phase == .running ? captured.addingTimeInterval(Double(seconds)) : nil,
                           savedAt: captured, lastSyncedAt: lastSync, pending: false)
        }
        let paused = snapshot(.paused, seconds: 17, lastSync: date, captured: date)
        let expired = snapshot(.running, seconds: 0, lastSync: date.addingTimeInterval(-301), captured: date)
        let prior = date.addingTimeInterval(-12)
        let delayed = snapshot(.running, seconds: 10, lastSync: date.addingTimeInterval(-301), captured: prior)
        var countUp = paused
        countUp.countUpStart = date.addingTimeInterval(-91)
        countUp.localOnly = true
        countUp.todaySummary = "今日 35 分钟 · 1 枚爪印"
        let samples: [(GardenWidgetMode, SystemSnapshot?, Date)] = [(.time,paused,date), (.time,expired,date), (.task,paused,date), (.progress,expired,date),
                       (.time,delayed,prior), (.time,countUp,date), (.time,nil,date)]
        let out = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        var bitmaps = [NSBitmapImageRep]()
        for width in [164, 348] {
            for (index, sample) in samples.enumerated() {
                let view = GardenWidgetView(entry: GardenWidgetEntry(date: sample.2, mode: sample.0, state: sample.1))
                    .padding(14).frame(width: CGFloat(width), height: 164)
                    .background(Color(red: 247/255, green: 245/255, blue: 238/255))
                    .environment(\.locale, Locale(identifier: "zh_CN"))
                let renderer = ImageRenderer(content: view)
                renderer.scale = 2
                guard let cg = renderer.cgImage else { throw CocoaError(.fileWriteUnknown) }
                let bitmap = NSBitmapImageRep(cgImage: cg)
                guard cg.width == width * 2, cg.height == 328 else { throw CocoaError(.fileReadCorruptFile) }
                if width == 164 { bitmaps.append(bitmap) }
                guard let png = bitmap.representation(using: .png, properties: [:]) else {
                    throw CocoaError(.fileWriteUnknown)
                }
                let prefix = width == 164 ? "widget-" : "widget-medium-"
                try png.write(to: out.appendingPathComponent(prefix + "\(index).png"))
                print("PASS offscreen widget view", sample.0.rawValue, sample.1?.phaseLabel(at: date) ?? "empty", cg.width, cg.height)
            }
        }
        guard expired.displaySeconds(at: date) == 0, delayed.displaySeconds(at: date) == 0,
              delayed.phaseLabel(at: date) == expired.phaseLabel(at: date),
              sameDisplay(bitmaps[1], bitmaps[4]), !sameDisplay(bitmaps[1], bitmaps[0]) else {
            fatalError("A late running entry must render the expired display, distinct from paused")
        }
        print("PASS delayed entry and zero show 00:00 and the same status; paused is visibly different")
    }

    // SwiftUI can round antialiased edges one 8-bit level differently across renders.
    // Compare every visible channel, reject even a single larger change, and bound the area.
    private static func sameDisplay(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep) -> Bool {
        guard a.pixelsWide == b.pixelsWide, a.pixelsHigh == b.pixelsHigh,
              a.bitsPerSample == 8, b.bitsPerSample == 8, a.samplesPerPixel == b.samplesPerPixel,
              a.samplesPerPixel >= 3, a.colorSpace == b.colorSpace else { return false }
        var lhs = [Int](repeating: 0, count: a.samplesPerPixel)
        var rhs = lhs
        var different = 0
        for y in 0..<a.pixelsHigh {
            for x in 0..<a.pixelsWide {
                a.getPixel(&lhs, atX: x, y: y)
                b.getPixel(&rhs, atX: x, y: y)
                if lhs == rhs { continue }
                different += 1
                guard different * 200 <= a.pixelsWide * a.pixelsHigh,
                      lhs.indices.allSatisfy({ abs(lhs[$0] - rhs[$0]) <= 1 }) else { return false }
            }
        }
        print("PASS near-identical widget display, \(different) pixels vary by at most 1/255")
        return true
    }
}
