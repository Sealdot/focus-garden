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
        let samples = [(GardenWidgetMode.time,paused,date), (.time,expired,date), (.task,paused,date), (.progress,expired,date),
                       (.time,delayed,prior)]
        let out = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        for (index, sample) in samples.enumerated() {
            let view = GardenWidgetView(entry: GardenWidgetEntry(date: sample.2, mode: sample.0, state: sample.1))
                .padding(14).frame(width: 164, height: 164).background(Color.white)
                .environment(\.locale, Locale(identifier: "zh_CN"))
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            guard let cg = renderer.cgImage,
                  let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) else {
                throw CocoaError(.fileWriteUnknown)
            }
            try png.write(to: out.appendingPathComponent("widget-\(index).png"))
            print("PASS offscreen widget view", sample.0.rawValue, sample.1.phaseLabel(at: date), cg.width, cg.height)
        }
        let expected = try Data(contentsOf: out.appendingPathComponent("widget-1.png"))
        let late = try Data(contentsOf: out.appendingPathComponent("widget-4.png"))
        guard expected == late else { fatalError("A late running entry must render exactly the expired display") }
        print("PASS delayed running entry after deadline renders the same 00:00 pixels as zero entry")
    }
}
