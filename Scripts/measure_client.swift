import Foundation

// Compile alongside the actual shared Codable types. Measure filtering the same
// in-memory record fields as Journal. SwiftUI layout and scrolling are separate device checks.
@main enum MeasureClient {
    static func main() throws {
        let bytes = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
        var decodedMs = [Double]()
        var filteredMs = [Double]()
        var count = 0
        for _ in 0..<5 {
            let start = ProcessInfo.processInfo.systemUptime
            let value = try JSONDecoder().decode(Snapshot.self, from: bytes)
            let decoded = ProcessInfo.processInfo.systemUptime
            precondition(value.sessions.count == 3650 && value.projects.count == 12 && value.rewards.count == 2920)
            let recent = value.sessions.filter { !$0.active }.sorted { ($0.ended ?? 0) > ($1.ended ?? 0) }
            let matches = recent.filter { $0.projectID == "p0" && $0.task == "任务0" &&
                $0.tags.contains("开发") && $0.note.localizedStandardContains("导入") }
            count = matches.count
            precondition(count > 0)
            let finished = ProcessInfo.processInfo.systemUptime
            decodedMs.append((decoded - start) * 1000)
            filteredMs.append((finished - decoded) * 1000)
        }
        let result: [String: Any] = [
            "type":"actual_local", "scope":"macOS CLI, production Snapshot Codable, in-memory sort and filter",
            "snapshotBytes":bytes.count, "sessions":3650, "projects":12, "photos":2920, "matchingRows":count,
            "jsonDecodeMs":decodedMs, "sortAndFilterMs":filteredMs
        ]
        FileHandle.standardOutput.write(try JSONSerialization.data(withJSONObject: result,options: [.prettyPrinted,.sortedKeys]))
    }
}
