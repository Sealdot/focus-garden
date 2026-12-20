#if ACCEPTANCE
import SwiftUI
import Foundation

// Included only in the Acceptance configuration. Drives the same Studio actions as the visible controls.
// Each runner has its own data directory. Request/response files also survive process replacement.
@MainActor enum AcceptanceBridge {
    static func arg(_ name: String) -> String? {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
        return args[i+1]
    }
    #if os(iOS) && targetEnvironment(simulator)
    // Illustrate the phone header without changing the library or initiating a connection.
    static var headerPreview: SaveStatus? {
        guard arg("--profile")?.hasPrefix("qa-") == true else { return nil }
        switch arg("--preview-header") {
        case "connected": return SaveStatus(kind: .synced, title: "已连接", detail: "已存本机", icon: "wifi")
        case "offline": return SaveStatus(kind: .offline, title: "已存本机", detail: "", icon: "wifi.slash")
        default: return nil
        }
    }
    #endif

    static func makeStudio() -> Studio {
        guard let profile = arg("--profile") else { return Studio() }
        #if os(macOS)
        let base = URL(fileURLWithPath: profile, isDirectory: true)
        let store = Studio(directory: base)
        #else
        let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent(profile)
        let store = Studio(directory: base, vault: SecureDeviceSecrets())
        #endif
        if let url = arg("--endpoint"), store.data.endpoint != url { _ = store.setEndpoint(url) }
        return store
    }

    static func attach(to store: Studio) {
        guard arg("--profile") != nil else { return }
        store.activate()
        #if os(iOS) && targetEnvironment(simulator)
        // Prepare two real completed sessions in a fresh, isolated UI-test library.
        if arg("--profile")?.hasPrefix("qa-") == true, arg("--preview-album") == "two", store.projects.isEmpty {
            Task { @MainActor in
                for task in ["读一章书", "整理笔记"] {
                    guard store.quickStart(seconds: 2, task: task) else { return }
                    try? await Task.sleep(for: .milliseconds(2300))
                    store.settleDueSessions()
                }
            }
        }
        #endif
        let request = store.directory.appendingPathComponent("command.json")
        let response = store.directory.appendingPathComponent("response.json")
        Task {
            var preferences: PreferenceDraft?
            while !Task.isCancelled {
                if let bytes = try? Data(contentsOf: request),
                   let cmd = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any],
                   let action = cmd["action"] as? String, let token = cmd["token"] as? String {
                    try? FileManager.default.removeItem(at: request)
                    let id = cmd["id"] as? String ?? ""
                    let note = cmd["note"] as? String ?? ""
                    var ok = true
                    var errorText = ""
                    var preferenceResult = ""
                    var openedRoute = ""
                    var linkDecision: [String: String]?
                    switch action {
                    case "prefs-open":
                        preferences = PreferenceDraft.restore(in: store, projectID: id.isEmpty ? nil : id)
                    case "prefs-edit":
                        guard var draft = preferences else { ok = false; break }
                        if let cat = cmd["cat"] as? String { draft.cat = cat }
                        if let theme = cmd["theme"] as? String { draft.preset.theme = RoomTheme(rawValue: theme) }
                        if let seconds = cmd["seconds"] as? String { draft.seconds = seconds }
                        if let sound = cmd["sound"] as? Bool { draft.preset.sound = sound }
                        draft.persist(in: store, projectID: id.isEmpty ? nil : id)
                        preferences = draft
                    case "prefs-choose":
                        guard let field = (cmd["field"] as? String).flatMap(PreferenceField.init(rawValue:)),
                              let choice = (cmd["choice"] as? String).flatMap(PreferenceChoice.init(rawValue:)),
                              preferences != nil else { ok = false; break }
                        preferences?.choose(choice, for: field)
                    case "prefs-save":
                        guard var draft = preferences else { ok = false; break }
                        switch draft.save(in: store, projectID: id.isEmpty ? nil : id) {
                        case .saved: preferenceResult = "saved"
                        case .conflicts: preferenceResult = "conflicts"
                        case .failed: preferenceResult = "failed"
                        }
                        preferences = draft
                    case "recover":
                        do { try store.recoverLocalState(from: store.directory.appendingPathComponent("restore-input.json")) }
                        catch { ok = false; errorText = error.localizedDescription }
                    case "pair":
                        do {
                            try await store.pair(address: cmd["address"] as? String ?? store.data.endpoint,
                                code: cmd["code"] as? String ?? "", attachCurrent: cmd["attach"] as? Bool ?? true)
                        } catch { ok = false; errorText = error.localizedDescription }
                    case "retry": store.retry()
                    case "restore-space":
                        if let state = store.archivedStates().first(where: { $0.identity?.key == id }) {
                            do { try store.openArchive(state) } catch { ok = false }
                        } else { ok = false }
                    case "resolve": ok = store.resolveIssue(id, keepLocal: cmd["local"] as? Bool ?? false, note: cmd["note"] as? String)
                    case "fetch":
                        do { _ = try await store.fetchFile(id) } catch { errorText = error.localizedDescription; ok = false }
                    case "create": ok = store.create(name: cmd["name"] as? String ?? "开发见想", cat: "栗子", coat: .calico)
                    case "start":
                        ok = store.start(projectID: store.selected?.id ?? "", task: cmd["task"] as? String ?? "",
                                         tags: tagList(cmd["tags"] as? String ?? ""), duration: cmd["seconds"] as? Int ?? 10)
                    case "pause": ok = store.pause(id)
                    case "resume": ok = store.resume(id)
                    case "finish": ok = store.finish(id, note: note)
                    case "edit": ok = store.annotate(id, task: cmd["task"] as? String ?? "", tags: tagList(cmd["tags"] as? String ?? ""), note: note)
                    case "append-progress": ok = store.appendProgress(id, text: note)
                    case "sync": await store.sync()
                    case "state": break
                    case "validate-system-link":
                        guard let text = cmd["url"] as? String, let url = URL(string: text) else { ok = false; break }
                        if let (target, scope) = store.systemEntries.validatedDestination(url, in: store) {
                            linkDecision = ["status": "accepted", "id": target.id, "scope": scope]
                        } else {
                            linkDecision = ["status": "rejected"]
                        }
                    #if os(macOS)
                    case "capture": ok = capture(store, kind: cmd["view"] as? String ?? "studio")
                    case "open-save-status":
                        openedRoute = pressSaveStatus(store) ?? ""
                        ok = openedRoute == "sync"
                    #endif
                    default: ok = false
                    }
                    let now = store.now
                    guard let bytes = try? JSONEncoder().encode(store.data.snapshot),
                          let snap = try? JSONSerialization.jsonObject(with: bytes) else { continue }
                    let issueBytes = (try? JSONEncoder().encode(store.data.issues ?? [])) ?? Data("[]".utf8)
                    var reply: [String: Any] = ["token": token, "ok": ok, "snapshot": snap, "connection": store.connection,
                        "scope": store.systemLibraryID, "faults": store.faultCount, "retryIn": max(0, store.retryAt.timeIntervalSinceNow),
                        "issues": (try? JSONSerialization.jsonObject(with: issueBytes)) ?? [], "error": errorText,
                        "pending": store.data.pending.count, "remaining": store.active?.remaining(at: now) ?? -1,
                        "recent": store.selected?.id ?? "", "now": now, "notice": store.notice ?? ""]
                    #if os(macOS)
                    reply["menuClock"] = ["caption": store.menuClockCaption]
                    #if ACCEPTANCE
                    reply["menuClock"] = ["caption": store.menuClockCaption, "timerActive": store.menuClockTimerActive,
                                          "refreshes": store.menuClockRefreshes, "publishes": store.menuClockPublishes,
                                          "timerStarts": store.menuClockTimerStarts, "timerStops": store.menuClockTimerStops]
                    #endif
                    #endif
                    reply["saveStatus"] = ["kind": store.saveStatus.kind.rawValue, "title": store.saveStatus.title,
                                           "detail": store.saveStatus.detail]
                    reply["retainedInputs"] = store.retainedProgress.map { ["sessionID": $0.id, "text": $0.text] }
                    if action == "open-save-status" { reply["openedRoute"] = openedRoute }
                    if let linkDecision { reply["linkDecision"] = linkDecision }
                    if action.hasPrefix("prefs-"), let preferences {
                        reply["preferenceResult"] = preferenceResult
                        reply["conflicts"] = try? JSONSerialization.jsonObject(with: JSONEncoder().encode(preferences.conflicts))
                        reply["draftCat"] = preferences.cat
                    }
                    do {
                        try JSONSerialization.data(withJSONObject: reply).write(to: response, options: .atomic)
                    } catch {
                        NSLog("验收结果写入失败 %@", error.localizedDescription)
                    }
                }
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
        }
    }
    #if os(iOS)
    // An iOS-runtime process for hosts that cannot keep a booted SpringBoard in memory.
    static func runStandalone() {
        guard let path = arg("--profile"), let endpoint = arg("--endpoint") else { return }
        let store = Studio(directory: URL(fileURLWithPath: path, isDirectory: true))
        _ = store.setEndpoint(endpoint)
        attach(to: store)
        RunLoop.main.run()
    }
    #endif
    #if os(macOS)
    static var window: NSWindow?
    static let navigation = WorkspaceNavigation()
    static func runMac() {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        app.finishLaunching()
        let store = makeStudio()
        let host = NSHostingView(rootView: WorkspaceView(navigation: navigation).environmentObject(store)
            .environment(\.accessibilityEnabled, true))
        let win = NSWindow(contentRect: NSRect(x: 0,y: 0,width: 980,height: 720), styleMask: [.borderless], backing: .buffered, defer: false)
        win.contentView = host
        window = win
        attach(to: store)
        app.run()
    }
    static func pressSaveStatus(_ studio: Studio) -> String? {
        guard let window, !window.isVisible, let root = window.contentView else { return nil }
        let label = studio.saveStatus.uiTitle
        var visited = Set<ObjectIdentifier>()
        func locate(_ node: AnyObject) -> AnyObject? {
            guard visited.insert(ObjectIdentifier(node)).inserted else { return nil }
            if node.accessibilityRole?() == .button,
               [node.accessibilityLabel?(), node.accessibilityTitle?()].compactMap({ $0 }).contains(label) { return node }
            for child in node.accessibilityChildren?() ?? [] {
                if let button = locate(child as AnyObject) { return button }
            }
            return nil
        }
        root.layoutSubtreeIfNeeded()
        var button = locate(root)
        // SwiftUI may expose the control through AX point lookup rather than its child list.
        for y in stride(from: root.bounds.maxY-5, to: root.bounds.minY, by: -12) where button == nil {
            for x in stride(from: 8.0, to: root.bounds.width, by: 18) where button == nil {
                let point = window.convertPoint(toScreen: root.convert(CGPoint(x:x,y:y), to: nil))
                if let hit = root.accessibilityHitTest(point) { button = locate(hit as AnyObject) }
            }
        }
        guard button?.accessibilityPerformPress?() == true else { return nil }
        let route = navigation.panel?.id
        navigation.panel = nil
        return route
    }
    static func capture(_ store: Studio, kind: String) -> Bool {
        let view: NSView?
        if kind == "sync-status" {
            let host = NSHostingView(rootView: SyncSettings(address: store.data.endpoint).environmentObject(store))
            host.frame = NSRect(x: 0, y: 0, width: 500, height: 620)
            view = host
        } else if kind == "companion" {
            // The 3.0 companion surface is the transparent desktop pet itself.
            let host = NSHostingView(rootView: DesktopPetView().environmentObject(store))
            host.frame = NSRect(origin: .zero, size: PetMetrics.grid)
            view = host
        } else { view = window?.contentView }
        guard let view else { return false }
        view.layoutSubtreeIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return false }
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else { return false }
        do { try png.write(to: store.directory.appendingPathComponent(kind + ".png")); return true } catch { return false }
    }
    #endif
}
#endif
