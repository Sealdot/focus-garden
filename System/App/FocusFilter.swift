import AppIntents
import Foundation

struct GardenFocusProject: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "时景项目"
    static var defaultQuery = GardenFocusProjectQuery()
    let id: String
    let name: String

    init(scope: String, project: SystemProject) {
        id = scope + ":" + project.id
        name = project.name
    }
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct GardenFocusProjectQuery: EntityQuery {
    func suggestedEntities() async throws -> [GardenFocusProject] {
        guard let files = SystemFiles.installed,
              let snapshot = try? files.snapshot() else { return [] }
        return snapshot.projects.map { GardenFocusProject(scope: snapshot.scope, project: $0) }
    }
    func entities(for identifiers: [String]) async throws -> [GardenFocusProject] {
        let options = try await suggestedEntities()
        return options.filter { identifiers.contains($0.id) }
    }
}

struct GardenFocusFilter: SetFocusFilterIntent {
    static var title: LocalizedStringResource = "时景默认项目"
    static var description = IntentDescription("进入此专注模式后，预选下一次开工的项目。")
    @Parameter(title: "默认项目") var project: GardenFocusProject?
    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(project?.name ?? "最近使用的项目")")
    }

    var choice: FocusChoice {
        let parts = project?.id.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        if let parts, parts.count == 2 {
            return FocusChoice(scope: String(parts[0]), projectID: String(parts[1]))
        } else {
            return FocusChoice(scope: nil, projectID: nil)
        }
    }

    func perform() async throws -> some IntentResult {
        guard let files = SystemFiles.installed else { throw CocoaError(.fileNoSuchFile) }
        try files.setFocus(choice)
        NotificationCenter.default.post(name: Self.notificationName, object: nil)
        return .result()
    }

    static let notificationName = Notification.Name("ShijingFocusSelectionChanged")
}
