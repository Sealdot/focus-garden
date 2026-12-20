import Foundation

// Standalone contract checks use the shipping projection and Focus intent in an isolated QA folder.
@main struct SystemEntriesCheck {
    static func check(_ name: String, _ value: Bool) {
        guard value else { fatalError(name) }
        print("PASS " + name)
    }

    static func main() async throws {
        guard let files = SystemFiles.installed, CommandLine.arguments.contains("--profile") else {
            throw CocoaError(.fileNoSuchFile)
        }
        let clock = Date(timeIntervalSince1970: 1_000)
        let scope = SystemFiles.scopeKey("local/test/library/instance")
        let items = [SystemProject(id: "reading", name: "阅读"), SystemProject(id: "build", name: "开发")]
        func sample(_ phase: SystemSnapshot.Phase, _ n: Int, _ end: Date?) -> SystemSnapshot {
            SystemSnapshot(scope: scope, projects: items, projectID: "reading", projectName: "阅读", sessionId: "active", revision: 4,
                           phase: phase, task: "读完第三章", latestId: "logged", latestNote: "第一张截图进库了",
                           frozenSeconds: n, deadline: end, savedAt: clock, lastSyncedAt: clock, pending: false)
        }
        let end = clock.addingTimeInterval(20)
        let active = sample(.running,20,end)
        check("running bounded, including backward display clock", active.seconds(at: clock.addingTimeInterval(-14)) == 20 && active.seconds(at: clock.addingTimeInterval(7.2)) == 13)
        check("zero boundary and overdue stay zero", active.seconds(at: end) == 0 && active.seconds(at: end.addingTimeInterval(3_600)) == 0 && active.phaseLabel(at: end) == "已到时，准备收工")
        let paused = sample(.paused,15,nil)
        check("paused remains 15 seconds after 24h", paused.seconds(at: clock.addingTimeInterval(86_400)) == 15)
        check("scheduled exact deadline and staleness boundaries", active.boundaries(after: clock) == [end,clock.addingTimeInterval(300)])
        check("stale sync source switches at five minutes", !active.isStale(at: clock.addingTimeInterval(299)) && active.isStale(at: clock.addingTimeInterval(300)))
        check("progress route targets historical record", active.link(forProgress: true) == .session("logged") && active.link(forProgress: false) == .session("active"))
        var countUp = active
        countUp.countUpStart = clock.addingTimeInterval(-83)
        check("count-up shows credited time, caps at deadline and never runs backwards before capture",
              countUp.displaySeconds(at: clock.addingTimeInterval(7.2)) == 90 &&
              countUp.displaySeconds(at: clock.addingTimeInterval(-30)) == 83 &&
              countUp.displaySeconds(at: end.addingTimeInterval(3600)) == 103 &&
              countUp.phaseLabel(at: clock) == "正计时 ↑" && !countUp.sameContent(as: active))
        var frozen = paused
        frozen.countUpStart = clock.addingTimeInterval(-90)
        frozen.localOnly = true
        check("paused count-up and offline-only status stay stable",
              frozen.displaySeconds(at: clock.addingTimeInterval(3600)) == 90 &&
              !frozen.isStale(at: clock.addingTimeInterval(3600)) && frozen.phaseLabel(at: clock).contains("已暂停"))
        check("legacy countdown snapshots decode without a count-up origin",
              try JSONDecoder().decode(SystemSnapshot.self, from: JSONEncoder().encode(active)).displaySeconds(at: clock) == 20)
        var daily = frozen
        daily.todaySummary = "今日 35 分钟 · 1 枚爪印"
        let midnight = Calendar.current.dateInterval(of: .day, for: clock)!.end
        check("daily label expires at midnight, and a new total refreshes the widget",
              daily.dailyText(at: clock) == daily.todaySummary && daily.dailyText(at: midnight) == nil &&
              daily.boundaries(after: clock).contains(midnight) && !daily.sameContent(as: frozen))
        let target = SystemLink.project("书 #4/a?")
        let url = target.url(scope: scope)!
        check("deep link round-trip for reserved characters", SystemLink.parse(url, scope: scope) == target)
        check("deep link rejects another library and repeated actions", SystemLink.parse(url, scope: "other") == nil &&
              SystemLink.parse(URL(string: "shijing://open?space=x&project=a&session=b")!,scope: "x") == nil)
        try files.publish(active)
        check("atomic snapshot round-trip", try files.snapshot() == active)
        let entity = GardenFocusProject(scope: scope, project: items[1])
        let query = GardenFocusProjectQuery()
        check("system entity query resolves only this library", try await query.entities(for: [entity.id,"foreign:gone"]).map(\.id) == [entity.id])
        let filter = GardenFocusFilter()
        filter.project = entity
        _ = try await filter.perform()
        let mapping = try files.choice()
        check("Focus perform writes selected project", mapping.preferred(scope: scope, projects: items, active: false, overridden: nil)?.id == "build")
        check("Focus does not move a running or paused session", mapping.preferred(scope: scope, projects: items, active: true, overridden: nil) == nil)
        check("Focus deleted, overridden and foreign fall back", mapping.preferred(scope: scope, projects: [SystemProject](), active: false, overridden: nil) == nil &&
              mapping.preferred(scope: scope, projects: items, active: false, overridden: mapping.eventID) == nil &&
              mapping.preferred(scope: "other", projects: items, active: false, overridden: nil) == nil)
        filter.project = nil
        _ = try await filter.perform()
        check("Focus off clears mapping without touching business projection", try files.choice().projectID == nil && files.snapshot() == active)
        let encoded = try Data(contentsOf: files.directory.appendingPathComponent("display.json"))
        let json = try JSONSerialization.jsonObject(with: encoded) as! [String:Any]
        check("display format contains revision, sessionId, lastSyncedAt and omits outbox / credentials", json["revision"] as? Int == 4 && json["sessionId"] as? String == "active" && json["lastSyncedAt"] != nil && json["pending"] as? Bool == false && json["token"] == nil)
    }
}
