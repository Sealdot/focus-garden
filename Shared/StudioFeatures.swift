import Foundation
import AVFAudio

@MainActor extension Studio {
    static let personalID = "__personal_defaults__"

    var personalProject: Project? { data.snapshot.projects.first { $0.id == Self.personalID } }
    var personalPreset: StudioPreset { StudioPreset.standard.overlay(personalProject?.preset) }

    func effectivePreset(for project: Project) -> StudioPreset { personalPreset.overlay(project.preset) }

    func captureScene(for project: Project) -> SessionScene {
        SessionScene(projectName: project.name, cat: project.cat, coat: project.coat,
                     theme: effectivePreset(for: project).theme ?? .daylight,
                     previousPhotos: data.snapshot.rewards.filter { $0.projectID == project.id }.count,
                     projectRevision: project.version, personalRevision: personalProject?.version ?? 0)
    }

    func makeScenePhoto(for session: FocusSession) throws -> String? {
        guard let scene = session.scene else { return nil }
        return try storeFile(StudioPicture.png(scene))
    }

    func playCompletionSound(for id: String) {
        guard let session = data.snapshot.sessions.first(where: { $0.id == id }),
              let project = projects.first(where: { $0.id == session.projectID }),
              effectivePreset(for: project).sound == true else { return }
        StudioChime.play()
    }

    func photos(for project: Project) -> [FocusSession] {
        let ids = Set(data.snapshot.rewards.lazy.filter { $0.projectID == project.id }.map(\.sessionID))
        return records.filter { ids.contains($0.id) && $0.projectID == project.id }
    }

    func continuation(for project: Project) -> FocusSession? {
        if let id = project.continuationSessionID,
           let match = records.first(where: { $0.projectID == project.id && $0.id == id }) { return match }
        return records.first(where: { $0.projectID == project.id })
    }

    @discardableResult func updateProject(_ id: String, _ update: (inout Project) -> Void) -> Bool {
        guard var project = data.snapshot.projects.first(where: { $0.id == id }) else { return false }
        let original = project
        update(&project)
        guard !project.name.trimmed.isEmpty, !project.cat.trimmed.isEmpty else { return false }
        if project == original { return true }
        project.version += 1
        return commit(Change(project: project))
    }

    @discardableResult func savePreferences(projectID: String?, name: String, cat: String, coat: Coat,
                                             preset: StudioPreset) -> Bool {
        let id = projectID ?? Self.personalID
        let original = data.snapshot.projects.first { $0.id == id }
        guard original != nil || id == Self.personalID else { return false }
        var result = original ?? Project(id: id, name: "个人默认", cat: cat, coat: coat)
        if id != Self.personalID { result.name = name.trimmed }
        result.cat = cat.trimmed
        result.coat = coat
        result.preset = preset
        return savePreferenceProject(result, replacing: original)
    }

    /// The chosen project and both sides of reviewed conflicts become durable together.
    func savePreferenceProject(_ result: Project, replacing original: Project?, archiving issues: [SyncIssue] = []) -> Bool {
        guard storageReady, !result.name.trimmed.isEmpty, !result.cat.trimmed.isEmpty else { return false }
        if let seconds = result.preset?.seconds, !(1...86400).contains(seconds) { return false }
        let alreadySaved = Set((data.issues ?? []).map(\.id))
        let newIssues = issues.filter { !alreadySaved.contains($0.id) }
        if result == original {
            if newIssues.isEmpty { return true }
            var next = data
            next.issues = (next.issues ?? []) + newIssues
            return save(next)
        }
        var proposed = result
        proposed.version = (original?.version ?? 0) + 1
        return commit(Change(project: proposed), archiving: newIssues)
    }

    func pinPhoto(_ session: FocusSession) -> Bool {
        guard session.phase == .completed, data.snapshot.rewards.contains(where: { $0.sessionID == session.id }) else { return false }
        return updateProject(session.projectID) { p in p.pinnedSessionID = p.pinnedSessionID == session.id ? nil : session.id }
    }

    func setContinuation(_ session: FocusSession, pinned: Bool) -> Bool {
        guard !session.active else { return false }
        return updateProject(session.projectID) { $0.continuationSessionID = pinned ? session.id : nil }
    }
}

@MainActor private enum StudioChime {
    private static var player: AVAudioPlayer?
    static func play() {
        if player == nil, let url = Bundle.main.url(forResource: "Chime", withExtension: "wav") {
            player = try? AVAudioPlayer(contentsOf: url)
        }
        let volume = UserDefaults.standard.object(forKey: "studio.audio.level") as? Double ?? 0.35
        player?.volume = Float(min(1, max(0, volume)))
        player?.currentTime = 0
        player?.play()
    }
}
