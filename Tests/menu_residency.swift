import SwiftUI
@testable import FocusGarden

/// Sample the process hosting the actual menu views. No windows appear and no
/// device, account, external task or user library participates in the test.
@main @MainActor enum MenuResidency {
    struct Failure: Error { let message: String }
    static func require(_ condition: Bool, _ why: String) throws {
        if !condition { throw Failure(message: why) }
    }

    static func memory() throws -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        try require(result == KERN_SUCCESS, "Cannot read phys_footprint")
        return Double(info.phys_footprint) / 1_048_576
    }

    static func spin(_ delay: TimeInterval) {
        RunLoop.main.run(until: Date(timeIntervalSinceNow: delay))
    }

    static func mount(_ page: PawPage, studio: Studio, hosts: NSHashTable<NSView>) throws {
        let root = NSHostingView(rootView: MenuContent(page: page).environmentObject(studio)
            .frame(width: 348).fixedSize(horizontal: false, vertical: true))
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 348, height: 500),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.contentView = root
        hosts.add(root)
        root.layoutSubtreeIfNeeded()
        panel.setContentSize(root.fittingSize)
        spin(0.02)
        root.layoutSubtreeIfNeeded()
        try require(root.fittingSize.height > 40 && !panel.isVisible && !panel.isKeyWindow, "Unexpected panel")
        panel.contentView = nil
        panel.close()
    }

    static func main() throws {
        let args = CommandLine.arguments
        guard args.count == 6, let cycles = Int(args[1]), (10...200).contains(cycles),
              args[2] == "--profile", args[4] == "--library", let name = LibraryProfile.name,
              name.hasPrefix("qa-"), !FileManager.default.fileExists(atPath: args[3]) else {
            throw Failure(message: "Use 10...200 --profile NEW-DIR --library qa-UNIQUE")
        }
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        app.finishLaunching()
        defer { LibraryProfile.defaults.removePersistentDomain(forName: "studio.profile." + name) }
        var clock = ClockSample(wall: 1_800_000_000, uptime: 60, boot: "residency")
        let studio = Studio(directory: URL(fileURLWithPath: args[3], isDirectory: true), clock: { clock })
        studio.networkUp = false
        CoffeeBreak.shared.attach(studio)
        defer { CoffeeBreak.shared.skip() }
        guard let todo = studio.addTodo("核对提纲", nextStep: "对照两份初稿") else {
            throw Failure(message: "No to-do")
        }
        let hosts = NSHashTable<NSView>.weakObjects()
        let start = ProcessInfo.processInfo.systemUptime
        var opened = 0
        func sample(_ step: String) throws -> Double {
            let footprint = try memory()
            print(step, "seconds", Int(ProcessInfo.processInfo.systemUptime - start),
                  "panels", opened, "alive", hosts.allObjects.count, "sessions", studio.records.count,
                  "MiB", String(format: "%.2f", footprint))
            fflush(stdout)
            return footprint
        }
        _ = try sample("start")
        var warm = 0.0
        for cycle in 1...cycles {
            try autoreleasepool {
                @MainActor func show(_ page: PawPage) throws {
                    try autoreleasepool { try mount(page, studio: studio, hosts: hosts) }
                    opened += 1
                }
                for page in [PawPage.home, .duration, .todos, .more, .volume] { try show(page) }
                try require(studio.startTodo(todo.id, seconds: 60, countUp: false, includeTitle: false), "Start")
                guard let session = studio.active else { throw Failure(message: "Missing session") }
                try show(.home)
                clock.wall += 20; clock.uptime += 20
                try require(studio.pause(session.id), "Pause")
                try show(.home)
                clock.wall += 5; clock.uptime += 5
                try require(studio.resume(session.id), "Resume")
                clock.wall += 41; clock.uptime += 41
                try require(studio.settleDueSessions() == 1 && studio.settleDueSessions() == 0, "Settle once")
                try show(.records)
                WaitingGuide.shared.open(studio)
                try show(.home)
                WaitingGuide.shared.visible = false
                WaitingGuide.shared.discard()
                try show(.home)
            }
            spin(0.08)
            if cycle % 5 == 0 {
                let f = try sample(cycle == 5 ? "warm" : "cycle")
                if cycle == 5 { warm = f }
            }
        }
        spin(2)
        let end = try sample("settled")
        try require(studio.records.count == cycles && studio.todoSeconds(todo) == cycles * 60, "Credited sessions")
        try require(hosts.allObjects.count <= 2, "Hosts retained")
        try require(end - warm < 24, "Investigate footprint growth after warm-up")
        let idle = min(3600, max(0, Int(ProcessInfo.processInfo.environment["GARDEN_IDLE_SECONDS"] ?? "") ?? 0))
        let stop = ProcessInfo.processInfo.systemUptime + Double(idle)
        while stop - ProcessInfo.processInfo.systemUptime > 0.01 {
            spin(min(20, stop - ProcessInfo.processInfo.systemUptime))
            let current = try sample("idle")
            try require(current - end < 12, "Investigate idle growth")
        }
        print("PASS released menu hosts, bounded footprint and once-only multi-session credit")
    }
}
