import Foundation
import XCTest

/// The host sends a real simctl openurl after this runner is ready.
final class GardenSystemUITests: XCTestCase {
    @MainActor func testOpenJournalFromSystem() throws {
        continueAfterFailure = false
        let env = ProcessInfo.processInfo.environment
        let value = try XCTUnwrap(env["GARDEN_PROBE"] ?? env["TEST_RUNNER_GARDEN_PROBE"])
        let probe = try XCTUnwrap(UUID(uuidString: value))
        let documents = try XCTUnwrap(FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first)
        try FileManager.default.createDirectory(at: documents, withIntermediateDirectories: true)
        let marker = documents.appendingPathComponent(probe.uuidString.lowercased() + ".ready")
        try Data("ready".utf8).write(to: marker, options: .atomic)
        defer { try? FileManager.default.removeItem(at: marker) }

        let app = XCUIApplication(bundleIdentifier: "studio.shijing.focusgarden.acceptance")
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let reader = app.buttons["补写进展"]
        let deadline = Date().addingTimeInterval(75)
        var accepted = false
        while Date() < deadline {
            if reader.exists { break }
            let alert = springboard.alerts.firstMatch
            if !accepted && alert.exists {
                let texts = alert.staticTexts.allElementsBoundByIndex.map(\.label)
                if ([alert.label] + texts).contains(where: { $0.contains("时景") }) {
                    let open = alert.buttons.matching(NSPredicate(format: "label IN %@", ["打开", "Open"])).firstMatch
                    if open.exists && open.isHittable {
                        open.tap()
                        accepted = true
                    }
                }
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        }
        XCTAssertTrue(reader.exists, "系统链接应直接打开手记阅读页。")
        let expectedTask = env["GARDEN_EXPECTED_TASK"] ?? "回归导入"
        XCTAssertTrue(app.staticTexts[expectedTask].exists,
                      "应显示第三场提前收工后的实际任务。")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "从系统链接打开对应手记"
        shot.lifetime = .keepAlways
        add(shot)
        print("PASS iPhone system link opened the journal reader; expected task present; system confirmation tapped: \(accepted)")
    }
}
