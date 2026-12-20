import Foundation
import SwiftUI
import AppIntents
#if os(iOS)
import WidgetKit
#endif

@MainActor
final class StudioSystemEntries {
    private let files = SystemFiles.installed
    private var lastProjection: SystemSnapshot?
    private var choice: FocusChoice?
    private var observer: NSObjectProtocol?
    private var reportedError = false
    private var overrideEvent: UUID?
    private var didReadOverride = false

    func validatedDestination(_ url: URL, in studio: Studio) -> (target: SystemLink, scope: String)? {
        let scope = SystemFiles.scopeKey(studio.systemLibraryID)
        guard let target = SystemLink.parse(url, scope: scope) else {
            if url.scheme == SystemFiles.scheme { studio.notice = "此入口已失效或属于其他资料库，请重新打开对应的工作室。" }
            return nil
        }
        return (target, scope)
    }

    func preselected(in studio: Studio) -> Project? {
        guard let choice else { return nil }
        return choice.preferred(scope: SystemFiles.scopeKey(studio.systemLibraryID), projects: studio.data.snapshot.projects,
                                active: studio.active != nil, overridden: overrideEvent)
    }

    func focusStatus(in studio: Studio) -> String? {
        guard let choice, let id = choice.projectID, choice.scope == SystemFiles.scopeKey(studio.systemLibraryID) else { return nil }
        guard let target = studio.projects.first(where: { $0.id == id }) else {
            return "系统专注映射的项目已不可用，默认使用最近项目。"
        }
        if studio.active != nil { return "系统专注预选了「" + target.name + "」，当前场次照常进行。" }
        if choice.eventID == overrideEvent { return nil }
        return "系统专注默认项目 · " + target.name
    }

    func overrideForUserSelection(in studio: Studio) {
        guard preselected(in: studio) != nil, let choice else { return }
        overrideEvent = choice.eventID
        LibraryProfile.defaults.set(choice.eventID.uuidString, forKey: "garden.focus.manualOverride")
        studio.objectWillChange.send()
    }

    private func readChoice(_ studio: Studio) {
        if !didReadOverride {
            overrideEvent = LibraryProfile.defaults.string(forKey: "garden.focus.manualOverride").flatMap(UUID.init(uuidString:))
            didReadOverride = true
        }
        let incoming = try? files?.choice()
        guard choice != incoming else { return }
        choice = incoming
        studio.objectWillChange.send()
        publish(studio)
    }

    func foreground(_ studio: Studio) {
        guard files != nil else { return }
        if observer == nil {
            observer = NotificationCenter.default.addObserver(forName: GardenFocusFilter.notificationName, object: nil, queue: .main) { [weak self, weak studio] _ in
                Task { @MainActor in
                    if let studio { self?.readChoice(studio) }
                }
            }
        }
        readChoice(studio)
        publish(studio)
        // A filter can change while the host process is terminated. Query the actual
        // active filter on foreground, retaining a newer perform() event during the await.
        #if ACCEPTANCE
        if CommandLine.arguments.contains("--profile") { return }
        #endif
        Task { @MainActor [weak self, weak studio] in
            guard let self, let studio, let files else { return }
            let old = try? files.choice()
            let resolved: FocusChoice
            do {
                resolved = try await GardenFocusFilter.current.choice
            } catch SetFocusFilterIntentError.notFound {
                resolved = FocusChoice(scope: nil, projectID: nil)
            } catch SetFocusFilterIntentError.missingParameterValue {
                resolved = FocusChoice(scope: nil, projectID: nil)
            } catch { return }
            guard old?.eventID == (try? files.choice())?.eventID,
                  old?.scope != resolved.scope || old?.projectID != resolved.projectID else { return }
            do {
                try files.setFocus(resolved)
                readChoice(studio)
            } catch {
                studio.notice = "系统专注映射保存失败，请检查存储空间后重试。"
            }
        }
    }

    deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }

    func publish(_ studio: Studio, confirmedAt: Date? = nil) {
        guard let files else { return }
        let captured = Date()
        let scope = SystemFiles.scopeKey(studio.systemLibraryID)
        let projects = studio.projects
        let session = studio.active
        let project = projects.first(where: { $0.id == session?.projectID }) ?? studio.selected
        let recent = studio.records.first { $0.projectID == project?.id }
        let prior = lastProjection ?? (try? files.snapshot())
        let priorInScope = prior?.scope == scope ? prior : nil
        let lastSync = [confirmedAt, studio.data.lastSyncedAt.map(Date.init(timeIntervalSince1970:)), priorInScope?.lastSyncedAt].compactMap { $0 }.max()
        let now = studio.now
        let running = session?.phase == .running
        let deadline: Date? = session.flatMap { s in
            guard running else { return nil }
            let left = max(0, Double(s.duration) - s.elapsed(at: now))
            if left == 0, let priorInScope, priorInScope.sessionId == s.id, priorInScope.revision == s.version,
               let expired = priorInScope.deadline, expired <= captured { return expired }
            return captured.addingTimeInterval(left)
        }
        let localOnly = studio.data.identity == nil && studio.data.nearby == nil
        let countUpStart = session.flatMap { active in
            active.stopwatch ? captured.addingTimeInterval(-Double(active.displaySeconds(at: now))) : nil
        }
        let todaySummary: String?
        #if os(iOS)
        let midnight = Calendar.current.startOfDay(for: captured).timeIntervalSince1970
        let saved = studio.data.snapshot.sessions.filter { ($0.ended ?? 0) > midnight }
        let today = PawBook(saved, at: captured).current
        todaySummary = today.prints > 0 ? "今日 " + today.duration + " · " + today.countText :
            (today.seconds > 0 ? "今日已专注 " + today.duration : "每 25 分钟一枚爪印")
        #else
        todaySummary = nil
        #endif
        let state = SystemSnapshot(scope: scope, projects: projects.map { SystemProject(id: $0.id, name: $0.name) },
                                   projectID: project?.id, projectName: project?.name ?? "工作室",
                                   sessionId: session?.id, revision: session?.version ?? recent?.version ?? project?.version ?? 0,
                                   phase: running ? .running : (session == nil ? .idle : .paused),
                                   task: String((session?.task ?? recent?.task ?? "").prefix(160)), latestId: recent?.id,
                                   latestNote: String((recent?.note ?? "").prefix(200)), frozenSeconds: session?.remaining(at: now) ?? 0,
                                   deadline: deadline, savedAt: captured, lastSyncedAt: localOnly ? nil : lastSync,
                                   pending: !localOnly && !studio.data.pending.isEmpty,
                                   countUpStart: countUpStart, localOnly: localOnly, todaySummary: todaySummary)
        if let prior, prior.sameContent(as: state) {
            let changed = abs((lastSync?.timeIntervalSince1970 ?? 0) - (prior.lastSyncedAt?.timeIntervalSince1970 ?? 0))
            if changed < 120 { return }
        }
        do {
            try files.publish(state)
            lastProjection = state
            reportedError = false
            #if os(iOS)
            WidgetCenter.shared.reloadTimelines(ofKind: SystemSnapshot.kind)
            #endif
        } catch {
            if !reportedError {
                studio.notice = "工作室资料已保存在本机。系统入口快照更新失败，请检查可用空间后重新打开工作室。"
                reportedError = true
            }
        }
    }
}

private struct StudioSystemRouting: ViewModifier {
    @ObservedObject var studio: Studio
    @Environment(\.scenePhase) var scenePhase
    @State private var requestID: UUID?
    var route: (String?) -> Void

    func body(content: Content) -> some View {
        content
            .onAppear { studio.systemEntries.foreground(studio) }
            .onChange(of: scenePhase) { _, stage in
                if stage == .active { studio.systemEntries.foreground(studio) }
            }
            .onOpenURL { url in
                guard let (target, scope) = studio.systemEntries.validatedDestination(url, in: studio) else { return }
                let token = UUID()
                requestID = token
                let routed = open(target)
                Task {
                    await studio.sync()
                    guard !routed, requestID == token, SystemFiles.scopeKey(studio.systemLibraryID) == scope else { return }
                    if !open(target) { studio.notice = "当前资料库没有找到这条记录，稍后可从工作室同步并重试。" }
                }
            }
    }

    private func open(_ target: SystemLink) -> Bool {
        switch target {
        case .project(let id):
            guard studio.projects.contains(where: { $0.id == id }) else { return false }
            studio.select(id)
            route(nil)
        case .session(let id):
            guard let session = studio.data.snapshot.sessions.first(where: { $0.id == id }),
                  studio.projects.contains(where: { $0.id == session.projectID }) else { return false }
            studio.select(session.projectID)
            route(session.active ? nil : id)
        }
        #if ACCEPTANCE
        if CommandLine.arguments.contains("--profile"), let files = SystemFiles.installed {
            // Proves simctl openurl reached the app route after target lookup/navigation.
            // This file is absent in Debug and Release builds.
            let ack = ["id": target.id, "scope": SystemFiles.scopeKey(studio.systemLibraryID)]
            if let bytes = try? JSONEncoder().encode(ack) {
                try? bytes.write(to: files.directory.appendingPathComponent("acceptance-route.json"), options: .atomic)
            }
        }
        #endif
        return true
    }
}

extension View {
    func studioSystemRoutes(_ studio: Studio, navigate: @escaping (String?) -> Void) -> some View {
        modifier(StudioSystemRouting(studio: studio, route: navigate))
    }
}
