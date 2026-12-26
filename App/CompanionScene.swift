import SwiftUI

struct CompanionScene: View {
    @EnvironmentObject private var studio: Studio
    @ObservedObject var language = AppLanguage.shared
    let project: Project?
    var fallbackCoat: Coat = .honey
    var closeUp: Bool
    var openPhoto: ((String) -> Void)? = nil

    var body: some View {
        let live = studio.active.flatMap { $0.projectID == project?.id ? $0 : nil }
        let photos = project.map { studio.photos(for: $0) } ?? []
        let prefs = project.map { studio.effectivePreset(for: $0) } ?? studio.personalPreset
        let recent = studio.response.flatMap { event in
            studio.records.contains { $0.id == event.session && $0.projectID == project?.id } ? event.date : nil
        }
        let wall = Date()
        var transitions = [wall]
        if let recent, recent.addingTimeInterval(5) > wall { transitions.append(recent.addingTimeInterval(5)) }
        if let session = live, session.phase == .running, session.remaining(at: studio.now) > 0 {
            transitions.append(wall.addingTimeInterval(Double(session.remaining(at: studio.now)) + 0.05))
        }
        return TimelineView(.explicit(transitions.sorted())) { tick in
            let pose = Self.pose(for: live, logicalTime: studio.now, response: recent, at: tick.date)
            VStack(alignment: .leading, spacing: 0) {
                StudioArt(coat: project?.coat ?? fallbackCoat, theme: prefs.theme ?? .daylight, pose: pose,
                          growth: photos.count, motion: prefs.motion ?? true, closeUp: closeUp)
                    .overlay {
                        if !closeUp, let openPhoto, let record = photos.first(where: { $0.id == project?.pinnedSessionID }) ?? photos.first {
                            GeometryReader { g in
                                Button { openPhoto(record.id) } label: { Color.clear.contentShape(Rectangle()) }
                                    .buttonStyle(.plain)
                                    .frame(width: g.size.width * 0.21, height: max(30,g.size.height * 0.17))
                                    .position(x: g.size.width * 0.79, y: g.size.height * 0.18)
                                    .accessibilityLabel(tr("打开书架相框，", "Open framed photo, ") + record.task)
                            }
                        }
                    }
                if !closeUp {
                    #if os(iOS)
                    let caption = project.map { $0.cat + " · " + pose.caption } ?? pose.caption
                    Text(caption).font(.gardenMeta).foregroundStyle(Color.muted)
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .accessibilityIdentifier("room.caption")
                    #else
                    Text(pose.caption).font(.gardenMeta).foregroundStyle(Color.muted).padding(.horizontal, 12).padding(.top, 6)
                    #endif
                }
            }.accessibilityElement(children: .contain).environment(\.locale, language.locale)
        }
    }

    static func pose(for session: FocusSession?, logicalTime: Double, response: Date?, at date: Date) -> CatPose {
        if let session {
            if session.remaining(at: logicalTime) == 0 { return .due }
            return session.phase == .paused ? .paused : .working
        }
        if let response, date.timeIntervalSince(response) < 5 { return .finished }
        return .waiting
    }
}
