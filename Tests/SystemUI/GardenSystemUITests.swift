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

/// Each journey owns a new acceptance library. No real device, server or user records required.
@MainActor
final class PhoneExperienceTests: XCTestCase {
    private func launch(profile: String = "qa-" + UUID().uuidString, preview: String? = nil, album: Bool = false) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication(bundleIdentifier: "studio.shijing.focusgarden.acceptance")
        app.launchArguments = ["--profile", profile, "--library", profile,
                               "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        if let preview { app.launchArguments += ["--preview-header", preview] }
        if album { app.launchArguments += ["--preview-album", "two"] }
        app.launch()
        return app
    }

    private func shot(_ app: XCUIApplication, _ name: String) {
        // Let sheet and control transitions finish before capturing the visible state.
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func press(_ id: String, in app: XCUIApplication, scroll: Bool = false) {
        let button = app.buttons[id].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 8), "Missing button " + id)
        if scroll {
            for _ in 0..<4 where !button.isHittable { app.swipeUp() }
        }
        if id == "phone.confirmFinish" {
            let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == YES"), object: button)
            wait(for: [ready], timeout: 4)
        }
        XCTAssertTrue(button.isHittable, "Not reachable " + id)
        button.tap()
    }

    func testProjectForms() {
        let app = launch()
        press("phone.newProject", in: app)
        let field = app.textFields["项目名"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertGreaterThanOrEqual(app.buttons["关闭"].firstMatch.frame.height, 44)
        shot(app, "30-project-create")
        press("关闭", in: app)
        press("phone.quickStart", in: app)
        press("phone.pause", in: app)
        press("phone.settings", in: app)
        XCTAssertTrue(app.buttons["这个项目"].waitForExistence(timeout: 4))
        for (scope, name) in [("这个项目", "31-project-prefs"), ("个人默认", "32-defaults")] {
            if scope == "个人默认" { press(scope, in: app) }
            XCTAssertTrue(app.buttons[scope].isSelected)
            for id in ["这个项目", "个人默认", "关闭", "project.save"] {
                let frame = app.buttons[id].firstMatch.frame
                XCTAssertGreaterThanOrEqual(frame.height, 44, id)
                XCTAssertGreaterThanOrEqual(frame.minX, app.frame.minX + 15, id)
                XCTAssertLessThanOrEqual(frame.maxX, app.frame.maxX - 15, id)
            }
            XCTAssertFalse(app.buttons["这个项目"].frame.intersects(app.buttons["个人默认"].frame))
            shot(app, name)
        }
        press("关闭", in: app)
        XCTAssertTrue(app.buttons["phone.pause"].waitForExistence(timeout: 4))
        XCTAssertEqual(app.staticTexts["phone.mode"].label, "倒计时 · 已暂停")
    }

    func testFirstFocus() {
        let app = launch()
        XCTAssertTrue(app.buttons["phone.quickStart"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["时景"].exists)
        XCTAssertLessThanOrEqual(app.buttons["save-status"].frame.height, app.frame.height * 0.12)
        let status = app.buttons["save-status"]
        XCTAssertGreaterThanOrEqual(status.frame.width, 44)
        XCTAssertGreaterThanOrEqual(status.frame.height, 44)
        XCTAssertEqual(status.label, "连接 Mac")
        XCTAssertTrue((status.value as? String)?.contains("未连接 Mac") == true)
        let bottom = app.buttons["phone.history"].frame.minY
        for id in ["phone.quickStart", "phone.newProject"] {
            XCTAssertTrue(app.buttons[id].isHittable)
            XCTAssertLessThanOrEqual(app.buttons[id].frame.maxY, bottom, id)
        }
        XCTAssertGreaterThanOrEqual(app.buttons["phone.quickStart"].frame.height, 44)
        shot(app, "01-welcome")
        press("phone.history", in: app)
        XCTAssertEqual(app.textFields.count, 0)
        shot(app, "25-empty-history")
        press("history.focus", in: app, scroll: true)
        press("phone.quickStart", in: app, scroll: true)
        XCTAssertTrue(app.staticTexts["phone.clock"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["phone.mode"].label, "倒计时 · 专注中")
        let compact = status.frame
        XCTAssertEqual(compact.width, 44, accuracy: 1)
        shot(app, "02-running")
        press("phone.pause", in: app, scroll: true)
        XCTAssertEqual(app.staticTexts["phone.mode"].label, "倒计时 · 已暂停")
        press("phone.pause", in: app)
        XCTAssertEqual(status.frame, compact)
        let oldEnd = app.buttons["phone.finish"].frame
        press("phone.finish", in: app, scroll: true)
        let cancel = app.buttons["phone.cancelFinish"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 4))
        shot(app, "03-confirm")
        let tabs = app.buttons["phone.history"].frame
        for action in [cancel, app.buttons["phone.confirmFinish"]] {
            XCTAssertTrue(action.isHittable)
            XCTAssertLessThanOrEqual(action.frame.maxY, tabs.minY, "Show both choices above the tab bar")
        }
        let warning = app.staticTexts["phone.finishWarning"]
        XCTAssertGreaterThanOrEqual(warning.frame.minY, app.buttons["save-status"].frame.maxY)
        let confirm = app.buttons["phone.confirmFinish"]
        XCTAssertLessThanOrEqual(warning.frame.maxY, min(confirm.frame.minY, cancel.frame.minY) + 1)
        XCTAssertGreaterThanOrEqual(app.staticTexts["phone.clock"].frame.minY, status.frame.maxY)
        XCTAssertFalse(app.buttons["phone.editTask"].exists)
        XCTAssertEqual(status.frame, compact)
        print("GEOMETRY end=\(oldEnd) confirm=\(confirm.frame) cancel=\(cancel.frame) clock=\(app.staticTexts["phone.clock"].frame)")
        XCTAssertFalse(oldEnd.intersects(confirm.frame), "Moving the confirm button under a repeated tap can end the session")
        press("phone.cancelFinish", in: app)
        XCTAssertTrue(app.buttons["phone.pause"].waitForExistence(timeout: 3))
    }

    func testRepeatedTapDoesNotFinish() {
        let app = launch()
        press("phone.quickStart", in: app)
        let finish = app.buttons["phone.finish"]
        for position in [0.15, 0.5, 0.85] {
            XCTAssertTrue(finish.waitForExistence(timeout: 5))
            XCTAssertTrue(finish.isHittable)
            let frame = finish.frame
            let point = app.coordinate(withNormalizedOffset: .zero).withOffset(
                CGVector(dx: frame.midX, dy: frame.minY + frame.height * position))
            point.doubleTap()
            RunLoop.current.run(until: Date().addingTimeInterval(0.9))
            XCTAssertTrue(app.staticTexts["phone.clock"].exists)
            XCTAssertFalse(app.buttons["record.save"].exists)
            if app.buttons["phone.cancelFinish"].exists { press("phone.cancelFinish", in: app) }
            XCTAssertTrue(app.buttons["phone.pause"].isHittable)
        }
    }

    func testPausedTapsAfterScroll() {
        let app = launch()
        press("phone.quickStart", in: app)
        press("phone.pause", in: app)
        let clock = app.staticTexts["phone.clock"]
        let frozen = clock.label
        let finish = app.buttons["phone.finish"]
        let original = finish.frame
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.67))
        let end = start.withOffset(CGVector(dx: 0, dy: -132))
        for delay in [0.3, 0.5, 0.7] {
            start.press(forDuration: 0.12, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.45)
            let frame = finish.frame
            XCTAssertTrue(finish.isHittable)
            XCTAssertLessThan(frame.midY, original.midY - 12)
            let point = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: frame.midX, dy: frame.midY))
            if delay == 0.7 { shot(app, "13-paused-scrolled") }
            let before = ProcessInfo.processInfo.systemUptime
            point.tap()
            let left = delay - (ProcessInfo.processInfo.systemUptime - before)
            if left > 0 { Thread.sleep(forTimeInterval: left) }
            let interval = ProcessInfo.processInfo.systemUptime - before
            point.tap()
            let confirm = app.buttons["phone.confirmFinish"]
            let red = confirm.exists ? confirm.frame : CGRect.null
            print("REPEAT target=\(delay) calls=\(interval) end=\(frame) confirm=\(red)")
            XCTAssertTrue(clock.exists)
            XCTAssertFalse(app.buttons["record.save"].exists)
            if app.buttons["phone.cancelFinish"].exists {
                XCTAssertTrue(app.staticTexts["phone.finishWarning"].label.contains("仍在暂停"))
                if delay == 0.7 { shot(app, "14-paused-confirm") }
                press("phone.cancelFinish", in: app)
            }
            XCTAssertTrue(app.buttons["phone.editTask"].exists)
            XCTAssertTrue(app.progressIndicators["本次专注进度"].exists)
            XCTAssertEqual(app.staticTexts["phone.mode"].label, "倒计时 · 已暂停")
            XCTAssertEqual(clock.label, frozen)
            if delay == 0.7 { shot(app, "15-paused-back") }
            app.swipeDown()
        }
    }

    #if targetEnvironment(simulator)
    func testHeaderStates() {
        for (preview, text, name) in [("connected", "已连接 Mac", "11-connected"), ("offline", "未连上 Mac", "12-offline")] {
            let app = launch(preview: preview)
            press("phone.quickStart", in: app)
            let status = app.buttons["save-status"]
            XCTAssertEqual(status.label, text)
            if preview == "connected" {
                XCTAssertFalse((status.value as? String ?? "").contains("已连接"))
            }
            XCTAssertTrue(status.isHittable)
            XCTAssertGreaterThanOrEqual(status.frame.width, 44)
            XCTAssertGreaterThanOrEqual(status.frame.height, 44)
            XCTAssertLessThanOrEqual(status.frame.maxX, app.buttons["phone.settings"].frame.minX)
            print("HEADER \(status.label) value=\(status.value as? String ?? "") frame=\(status.frame)")
            shot(app, name)
            if preview == "offline" {
                let saved = "本次专注已存本机"
                XCTAssertEqual(status.value as? String, saved)
                press("save-status", in: app)
                let line = app.descendants(matching: .any)["sync.localSave"].firstMatch
                XCTAssertTrue(line.waitForExistence(timeout: 5))
                XCTAssertEqual(line.label, saved)
                let detail = app.staticTexts["sync.offline"]
                XCTAssertTrue(detail.label.hasPrefix(text))
                XCTAssertLessThanOrEqual(line.frame.maxY, detail.frame.minY + 1)
                XCTAssertLessThanOrEqual(detail.frame.maxY, app.frame.maxY)
                shot(app, "13-offline-info")
                press("关闭", in: app)
                XCTAssertEqual(app.staticTexts["phone.mode"].label, "倒计时 · 专注中")
            }
            app.terminate()
        }
    }

    func testProjectAlbumAtCompletionAndAfterLater() {
        let app = launch(album: true)
        let album = app.buttons["phone.projectAlbum"]
        let menu = app.buttons["phone.projectPicker"]
        let latest = app.buttons["phone.photo"]
        // Allow both two-second timers to settle before inspecting the second card.
        XCTAssertTrue(latest.waitForExistence(timeout: 15))
        RunLoop.current.run(until: Date().addingTimeInterval(3.5))
        XCTAssertTrue(latest.waitForExistence(timeout: 8))
        func verifyAlbum(_ state: String) {
            XCTAssertTrue(album.waitForExistence(timeout: 5))
            XCTAssertTrue(menu.exists)
            XCTAssertEqual(album.label, "项目相册")
            XCTAssertTrue(album.isHittable && menu.isHittable)
            XCTAssertGreaterThanOrEqual(album.frame.height, 44)
            XCTAssertGreaterThanOrEqual(album.frame.width, 44)
            XCTAssertFalse(album.frame.intersects(menu.frame))
            XCTAssertGreaterThanOrEqual(album.frame.minY, app.buttons["save-status"].frame.maxY)
            XCTAssertLessThanOrEqual(album.frame.maxY, app.buttons["phone.history"].frame.minY)
            XCTAssertTrue(app.frame.contains(album.frame))
            print("PROJECT \(state) menu=\(menu.frame) album=\(album.frame) label=\(album.label)")
            shot(app, state)
        }
        verifyAlbum("20-complete")
        let later = app.buttons["稍后再写"]
        let bottom = app.buttons["phone.history"].frame.minY
        for button in [latest, app.buttons["phone.addNote"], later] {
            print("COMPLETE \(button.identifier) \(button.frame) bottom=\(bottom)")
            XCTAssertTrue(button.isHittable)
            XCTAssertGreaterThanOrEqual(button.frame.height, 44)
            XCTAssertLessThanOrEqual(button.frame.maxY, bottom)
        }
        XCTAssertEqual(later.frame.width, app.buttons["phone.addNote"].frame.width, accuracy: 1)
        // Hit the padded part of the row, outside the text.
        later.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.5)).tap()
        XCTAssertTrue(app.buttons["phone.duration"].waitForExistence(timeout: 5))
        verifyAlbum("21-idle")
        album.tap()
        let photos = app.buttons.matching(identifier: "album.photo")
        XCTAssertTrue(photos.element(boundBy: 0).waitForExistence(timeout: 6))
        shot(app, "22-album")
        if photos.count < 2 || !photos.element(boundBy: 1).isHittable { app.swipeUp() }
        let second = photos.element(boundBy: 1)
        XCTAssertTrue(second.waitForExistence(timeout: 6))
        XCTAssertTrue(second.isHittable)
        shot(app, "23-second")
        second.tap()
        let details = app.staticTexts["photo.details"]
        XCTAssertTrue(details.waitForExistence(timeout: 5))
        XCTAssertTrue(details.label.contains("日常") && details.label.contains("2 秒"))
        XCTAssertTrue(app.staticTexts["读一章书"].exists)
        shot(app, "24-detail")
    }
    #endif

    func testAddTaskWhilePaused() {
        let app = launch()
        press("phone.quickStart", in: app)
        press("phone.pause", in: app)
        let frozen = app.staticTexts["phone.clock"].label
        press("phone.editTask", in: app, scroll: true)
        let field = app.textFields["本次任务"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("Chapter 12")
        shot(app, "09-task")
        press("phone.saveTask", in: app, scroll: true)
        let task = app.buttons["phone.editTask"]
        XCTAssertTrue(task.waitForExistence(timeout: 5))
        XCTAssertTrue(task.label.contains("Chapter 12"))
        shot(app, "09b-task-saved")
        XCTAssertEqual(app.staticTexts["phone.mode"].label, "倒计时 · 已暂停")
        XCTAssertEqual(app.staticTexts["phone.clock"].label, frozen)
        press("room.collapse", in: app, scroll: true)
        press("room.expand", in: app, scroll: true)
        press("phone.pause", in: app)
        XCTAssertEqual(app.staticTexts["phone.mode"].label, "倒计时 · 专注中")
    }

    func testEndAndProtectDraft() {
        let profile = "qa-" + UUID().uuidString
        var app = launch(profile: profile)
        press("phone.quickStart", in: app)
        press("phone.finish", in: app)
        press("phone.confirmFinish", in: app)
        let input = app.textFields["做了什么（可选）"]
        XCTAssertTrue(input.waitForExistence(timeout: 6))
        shot(app, "26-edit-record")
        input.tap()
        input.typeText("UX-1219")
        press("关闭", in: app)
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 3))
        shot(app, "04-draft")
        app.alerts.buttons["继续编辑"].tap()
        XCTAssertTrue(app.buttons["record.save"].exists)
        app.terminate()
        app = launch(profile: profile)
        press("phone.history", in: app)
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'history.row.'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        shot(app, "27-history")
        row.tap()
        XCTAssertTrue(app.buttons["record.restoreDraft"].waitForExistence(timeout: 4))
        shot(app, "28-read-record")
        press("record.restoreDraft", in: app)
        let reloaded = app.textFields["做了什么（可选）"]
        XCTAssertEqual(reloaded.value as? String, "UX-1219")
        press("record.save", in: app, scroll: true)
        XCTAssertTrue(app.staticTexts["UX-1219"].waitForExistence(timeout: 5))
    }

    private func prepareProject() -> XCUIApplication {
        let app = launch()
        press("phone.quickStart", in: app)
        press("phone.finish", in: app)
        press("phone.confirmFinish", in: app)
        press("关闭", in: app)
        return app
    }

    func testCountUpAndPause() {
        let app = prepareProject()
        press("phone.countUp", in: app, scroll: true)
        let clock = app.staticTexts["phone.clock"]
        XCTAssertTrue(clock.waitForExistence(timeout: 5))
        let first = clock.label
        XCTAssertTrue(first.hasPrefix("已专注 "), first)
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@", first), object: clock)
        wait(for: [changed], timeout: 6)
        XCTAssertEqual(app.progressIndicators.count, 0)
        press("phone.pause", in: app, scroll: true)
        XCTAssertEqual(app.staticTexts["phone.mode"].label, "正计时 · 已暂停")
        let frozen = clock.label
        shot(app, "08-countup-paused")
        RunLoop.current.run(until: Date().addingTimeInterval(1.5))
        XCTAssertEqual(clock.label, frozen)
        press("phone.finish", in: app)
        XCTAssertTrue(app.buttons["record.save"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["phone.confirmFinish"].exists)
    }

    private func waitForPreview(_ label: String, in app: XCUIApplication) {
        let preview = app.staticTexts["duration.preview"]
        let updated = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", label), object: preview)
        wait(for: [updated], timeout: 5)
        XCTAssertEqual(preview.label, label)
    }

    private func startShortTimer(in app: XCUIApplication) {
        press("phone.duration", in: app)
        let custom = app.textFields["自定义时长"]
        XCTAssertTrue(custom.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["duration.preset.25"].isSelected)
        shot(app, "05a-presets")
        custom.tap()
        custom.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 2) + "3")
        waitForPreview("本次 3 分钟", in: app)
        XCTAssertEqual(custom.value as? String, "3")
        custom.typeText(XCUIKeyboardKey.delete.rawValue + "0:03\n")
        waitForPreview("本次 3 秒", in: app)
        XCTAssertEqual(custom.value as? String, "0:03")
        XCTAssertFalse(app.buttons["duration.preset.25"].isSelected)
        shot(app, "05-duration")
        press("duration.apply", in: app, scroll: true)
        XCTAssertEqual(app.buttons["phone.duration"].value as? String, "00:03")
        press("phone.start", in: app, scroll: true)
    }

    func testReturnAfterDeadline() {
        let app = prepareProject()
        startShortTimer(in: app)
        XCUIDevice.shared.press(.home)
        RunLoop.current.run(until: Date().addingTimeInterval(4))
        app.activate()
        XCTAssertTrue(app.buttons["phone.addNote"].waitForExistence(timeout: 8))
        press("稍后再写", in: app)
        XCTAssertTrue(app.buttons["phone.duration"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["phone.projectAlbum"].label.contains("项目相册"))
        shot(app, "16-after-later")
        press("phone.projectAlbum", in: app)
        let photo = app.buttons["album.photo"].firstMatch
        XCTAssertTrue(photo.waitForExistence(timeout: 6))
        shot(app, "17-album")
        photo.tap()
        let details = app.staticTexts["photo.details"]
        XCTAssertTrue(details.waitForExistence(timeout: 6))
        let caption = details.label
        XCTAssertTrue(caption.contains("日常") && caption.contains("3 秒"))
        shot(app, "18-album-photo")
        // The album and its photo sheet both have a Close button. Only the top one is reachable.
        let closeButtons = app.buttons.matching(identifier: "关闭").allElementsBoundByIndex
        let visible = closeButtons.filter { $0.isHittable }
        print("ALBUM close buttons=\(closeButtons.count) hittable=\(visible.count)")
        XCTAssertEqual(visible.count, 1)
        visible.first?.tap()
        let returned = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == NO"), object: details)
        wait(for: [returned], timeout: 5)
        XCTAssertTrue(photo.isHittable)
        press("关闭", in: app)
        XCTAssertTrue(app.buttons["phone.duration"].waitForExistence(timeout: 4))
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertFalse(app.buttons["phone.addNote"].exists)
        press("phone.history", in: app)
        let thumbnail = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'history.photo.'")).firstMatch
        XCTAssertTrue(thumbnail.waitForExistence(timeout: 5))
        let row = app.buttons["history.row." + thumbnail.identifier.dropFirst("history.photo.".count)]
        XCTAssertTrue(row.isHittable)
        XCTAssertFalse(row.frame.intersects(thumbnail.frame))
        XCTAssertGreaterThanOrEqual(thumbnail.frame.height, 44)
        thumbnail.tap()
        XCTAssertTrue(details.waitForExistence(timeout: 5))
        XCTAssertEqual(details.label, caption)
        shot(app, "19-history-photo")
        press("关闭", in: app)
        XCTAssertTrue(thumbnail.waitForExistence(timeout: 5))
        row.tap()
        XCTAssertFalse(details.exists)
        press("关闭", in: app)
        press("history.editNote", in: app)
        XCTAssertTrue(app.buttons["record.save"].waitForExistence(timeout: 6))
    }

    func testDurationCompletionAndPairing() {
        let app = prepareProject()
        startShortTimer(in: app)
        press("phone.history", in: app)
        XCTAssertTrue(app.buttons["history.addNote"].waitForExistence(timeout: 12))
        XCTAssertFalse(app.buttons["phone.settings"].exists)
        XCTAssertFalse(app.buttons["phone.addNote"].exists)
        shot(app, "06a-complete-in-history")
        press("phone.focus", in: app)
        XCTAssertTrue(app.buttons["phone.photo"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.buttons["phone.focus"].isSelected)
        XCTAssertEqual(app.buttons["save-status"].frame.width, 44, accuracy: 1)
        XCTAssertTrue(app.staticTexts["房间相片已存入项目相册"].exists)
        XCTAssertFalse(app.staticTexts["去记录补写"].exists)
        let bottomGap = app.buttons["phone.history"].frame.minY - app.staticTexts["room.caption"].frame.maxY
        print("ROOM caption to tab button gap=\(bottomGap)")
        XCTAssertGreaterThanOrEqual(bottomGap, 14)
        shot(app, "06-complete")
        press("phone.photo", in: app)
        XCTAssertTrue(app.staticTexts["房间相片"].waitForExistence(timeout: 5))
        let details = app.staticTexts["photo.details"]
        XCTAssertTrue(details.waitForExistence(timeout: 5))
        XCTAssertTrue(details.label.contains("日常") && details.label.contains("3 秒"))
        XCTAssertLessThanOrEqual(details.frame.maxY, app.frame.maxY)
        shot(app, "10-photo")
        press("关闭", in: app)
        XCTAssertTrue(app.buttons["phone.photo"].waitForExistence(timeout: 5))
        press("phone.addNote", in: app)
        press("record.save", in: app, scroll: true)
        XCTAssertTrue(app.buttons["phone.duration"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["phone.addNote"].exists)
        press("save-status", in: app)
        XCTAssertFalse(app.textFields["nearby.entry"].exists)
        shot(app, "07-local-library")
        press("nearby.continue", in: app, scroll: true)
        XCTAssertTrue(app.textFields["nearby.entry"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["nearby.continue"].exists)
        shot(app, "29-pair-code")
    }
}
