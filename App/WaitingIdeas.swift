#if os(macOS)
import Foundation

/// No keystrokes, app names or screenshots. One invitation per overlapping batch.
struct WaitGate {
    private(set) var members = Set<String>()
    private(set) var invited = false
    private var emptyAt: Date?

    mutating func observe(_ ids: Set<String>, now: Date) {
        if ids.isEmpty {
            if emptyAt == nil { emptyAt = now }
            // The two sources finish polling at slightly different times.
            if let emptyAt, now.timeIntervalSince(emptyAt) > 25 { members = []; invited = false }
            return
        }
        emptyAt = nil
        if members.isDisjoint(with: ids) { invited = false }
        members = ids
    }

    mutating func consumed() { invited = true }

    func ready(now: Date, began: Date, idle: TimeInterval, allowed: Bool,
               quietUntil: Date?, last: Date?, busy: Bool) -> Bool {
        allowed && !busy && !members.isEmpty && !invited &&
        now.timeIntervalSince(began) >= 300 && (30...150).contains(idle) &&
        (quietUntil ?? .distantPast) <= now && now.timeIntervalSince(last ?? .distantPast) >= 1800
    }
}

struct WaitingPreferences: Codable {
    var enabled = false
    // Optional so that older library preferences decode without opting in.
    var frontier: Bool?
    var seenStories: [String]?
    var recentPublishers: [String]?
    var lastNewsInvite: Date?
    var lastNewsPublisher: String?
    var invites: Bool { enabled || frontier == true }
    var labels = false
    enum Style: String, Codable, CaseIterable {
        case natural, short, example, question
        var name: String {
            switch self {
            case .natural: return tr("自然", "Default")
            case .short: return tr("简短", "Brief")
            case .example: return tr("举例", "Example")
            case .question: return tr("反问", "Question")
            }
        }
        var instruction: String? {
            switch self {
            case .natural: return nil
            case .short: return tr("请只回一句，直接说重点。", "Reply with one short sentence.")
            case .example: return tr("先举一个贴近日常的例子，再说建议。", "Start with an everyday example, then give advice.")
            case .question: return tr("先问一个能帮我想清楚的问题，留给我回答。", "Ask one clarifying question and wait for my response.")
            }
        }
    }
    var style: Style?
    var topics: [String] = []
    var preferred: [String] = []
    var less: [String] = []
    var quietUntil: Date?
    var last: Date?
    var rotation = 0
    var recentBatch: [String]?
    var reminders: [String: String] = [:]

    mutating func add(_ text: String) {
        let trimmed = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(30))
        guard !trimmed.isEmpty, topics.count < 12, !topics.contains(trimmed) else { return }
        topics.append(trimmed)
    }

    mutating func remove(_ topic: String) {
        topics.removeAll { $0 == topic }
        preferred.removeAll { $0 == topic }
        less.removeAll { $0 == topic }
    }

    mutating func feedback(_ topic: String, more: Bool) {
        guard topics.contains(topic) else { return }
        preferred.removeAll { $0 == topic }
        less.removeAll { $0 == topic }
        if more { preferred.append(topic) } else { less.append(topic) }
    }

    static func isAI(_ name: String) -> Bool {
        let words = name.lowercased()
        return ["人工智能", "大模型", "机器学习", "深度学习"].contains(where: words.contains)
            || words.range(of: "(?<![a-z])ai(?![a-z])", options: .regularExpression) != nil
    }

    var candidates: [String] {
        let pool = topics.filter { !less.contains($0) }
        return preferred.filter { pool.contains($0) } + pool
    }
}

struct WaitingWork: Equatable {
    let id: String
    let source: WatchSource?
    let session: String?
    let started: Date
    var manual = false
    var label: WorkLabel?
    var note = ""
    var projectKey: String? { label?.scope }
    var project: String { label?.project ?? "" }
    var title: String { label?.title ?? "" }
}

struct WaitingIdea: Equatable {
    let topic: String?
    let question: String
    var check: String
    let reason: String
    var openEnded = false
    // Only fixed local questions can appear outside the popover.
    var publicQuestion: String? = nil

    static func project(_ work: WaitingWork, reminder: String?, variant: Int) -> WaitingIdea {
        let words = (work.title + " " + work.project + " " + work.note).lowercased()
        func has(_ options: [String]) -> Bool { options.contains { words.contains($0) } }
        let reason = !work.note.isEmpty ? tr("来自这轮留下的纸条", "From this wait’s note") :
            work.title.isEmpty ? tr("从这次等待出发", "A question for this wait") :
            tr("参考了你允许使用的任务标题", "Based on the shared task title")
        func pair(_ q: String, _ c: String, safe: Bool = true) -> WaitingIdea {
            .init(topic:nil, question:q, check:c, reason:reason, publicQuestion:safe ? q : nil)
        }
        if variant == 0, let reminder, !reminder.isEmpty {
            let excerpt = reminder.count > 38 ? String(reminder.prefix(38)) + "…" : reminder
            return .init(topic:nil, question:tr("上次提到「", "Last time you saved “") + excerpt +
                         tr("」。这次还适用吗？", "”. Still relevant?"), check:reminder,
                         reason:tr("你为这个项目保存的提醒", "Your reminder for this project"))
        }
        if variant == 0, !work.note.isEmpty {
            return pair(tr("你提到「", "You mentioned “") + String(work.note.prefix(44)) +
                        tr("」。用哪一个具体例子能验出来？", "”. Which example would prove it?"), work.note, safe:false)
        }
        if work.source == nil && !work.manual && work.project.isEmpty && work.title.isEmpty {
            let topics = [tr("这会儿，想聊点什么？", "What’s on your mind?"),
                          tr("今天有什么小事让你开心？", "What made you smile today?"),
                          tr("如果多出半小时，你想怎么过？", "How would you spend a spare half hour?")]
            return .init(topic: nil, question: topics[variant % topics.count], check: "",
                         reason: reason, openEnded: true)
        }
        if variant == 0 || variant % 3 == 1 {
            if has(["个人兴趣","主动","陪伴","personal agent","搭话","栗子","桌宠","等待","互动","companion"]) {
                return pair(tr("假如你正在读一段长文，桌宠怎么知道此刻该不该开口？", "If you’re reading, how should the pet know when to stay quiet?"),
                            tr("忽略一次邀请，同一批任务不再追问。", "Ignore an invitation and check it stays quiet for this batch."))
            }
            if has(["quota","额度","用量","限额"]) {
                return pair(tr("预计重置时间到了，但余额没变。这时应该告诉你什么？", "The reset time passed but the balance didn’t change. What should the app say?"),
                            tr("余额没恢复时，不提示重置。", "No reset alert until the balance recovers."))
            }
            if has(["通知","气泡","提醒","审批","授权","notification","permission","alert"]) {
                return pair(tr("如果关掉所有弹窗，怎么知道还有事等你决定？", "With pop-ups off, how would you know a decision is still pending?"),
                            tr("关闭气泡后，从原入口找回未处理事项。", "Dismiss the bubble and recover the pending item."))
            }
            if has(["指标","分析","报表","数据","实验","analytics","metric","data"]) {
                return pair(tr("如果只换一个对照组，结论还会成立吗？", "Would the conclusion survive a different comparison group?"),
                            tr("核对时间范围、分母和对照组，再确认结论。", "Verify dates, denominator and comparison group."))
            }
            if has(["设计","交互","页面","海报","界面","原型","design","layout","poster"]) {
                return pair(tr("第一次看到这个页面的人，三秒内会点哪里？", "Where would a newcomer click in the first three seconds?"),
                            tr("缩小到最窄宽度，核对首屏主操作和文案。", "Check the primary action at the narrowest width."))
            }
            if has(["文案","写","方案","文章","总结","报告","copy","draft","report"]) {
                return pair(tr("读者只看第一段，能说出你希望他做什么吗？", "Could a reader name the next action after the first paragraph?"),
                            tr("第一段能说清给谁、做什么和为什么。", "Check the opening names the reader, action and purpose."))
            }
            if has(["修复","bug","crash","fix","故障","异常","回归"]) {
                return pair(tr("上一次出错的最短操作路径是什么？", "What was the shortest path to the original failure?"),
                            tr("重走原来的复现路径，再测一个正常场景。", "Reproduce the original case and one normal case."))
            }
        }
        if variant % 3 == 2 {
            return pair(tr("先猜一下，哪种边界情况最容易漏？", "Which edge case is most likely to be missed?"),
                        tr("用空输入和一个重复操作试一次。", "Try an empty input and a repeated action."))
        }
        // The card shows the project once, and the preview lists the permitted
        // metadata separately. Never splice private labels into the question.
        if variant % 3 == 1 {
            return pair(tr("什么结果会让你觉得这次没白等？", "What would make this worth the wait?"),
                        tr("和最初的目标对照一下。", "Compare the result with the original goal."), safe: false)
        }
        return pair(tr("结果出来，你最想先看什么？", "What will you check first?"),
                    tr("拿一个真实例子试试。", "Try one real example."), safe: false)
    }

    static func personal(_ topic: String, variant: Int, preferred: Bool) -> WaitingIdea {
        let t = topic.lowercased()
        let reason = preferred ? tr("你点过「多来点」", "You asked for more like this") : tr("来自你自己选的兴趣", "From your chosen interests")
        let q: String
        if ["英语","english","俚语"].contains(where: t.contains) {
            q = variant % 2 == 0
                ? tr("朋友约你喝咖啡，怎么用 “rain check” 说改天再约？", "How would you take a rain check on a coffee invitation?")
                : tr("“Call it a day” 是今天就到这儿。试着用它写一句轻松的收工消息？", "“Call it a day” means to stop working for now. Write a friendly sign-off using it.")
        } else if WaitingPreferences.isAI(t) {
            q = variant % 2 == 0
                ? tr("模型读得下整本书，为什么还会漏掉中间的一句话？", "Why can a model read a whole book and still miss a sentence in the middle?")
                : tr("同样是大模型，为什么有的能装进手机，有的要用机房？", "Why can some models run on a phone while others need a data center?")
        } else if ["阅读","书","book"].contains(where: t.contains) {
            q = variant % 2 == 0
                ? tr("读《清单革命》时想想，越熟练的事，哪一步越容易漏？", "Try Atul Gawande’s The Checklist Manifesto. Which step do you skip when a task feels familiar?")
                : tr("读《设计心理学》时看看身边的门。怎么知道该推还是拉？", "Try Don Norman’s The Design of Everyday Things. How does a door tell you to push or pull?")
        } else if ["植物","花","园艺","薄荷","garden","plant"].contains(where: t.contains) {
            q = variant % 2 == 0
                ? tr("同一盆植物，向光和背光的叶子有什么不同？", "How do the leaves facing the light differ from those in the shade?")
                : tr("给窗台添一盆植物，你会选哪种？", "Which plant would you grow on your windowsill?")
        } else {
            q = variant % 2 == 0
                 ? tr("带新手入门，你会先教他做什么？", "What would you have a beginner try first?")
                 : tr("最近哪件小事改变了你的看法？", "What small experience changed your mind recently?")
        }
        return .init(topic:topic, question:q, check:"", reason:reason)
    }

    // A bridge is a project prompt, never a private chat. Its visible
    // question explicitly names the chosen perspective before AI review.
    func connecting(_ interest: String) -> WaitingIdea {
        let t = interest.lowercased()
        let q: String
        if ["英语","english","俚语"].contains(where: t.contains) {
            q = tr("用 “I’ll sign off once…” 说出你的验收条件，怎么接？",
                   "Try describing the check below with “I’ll sign off once…”. How would you finish it?")
        } else if WaitingPreferences.isAI(t) {
            q = tr("如果让 AI 再查一次，什么证据能说服你？",
                   "If a second AI had to verify this check independently, what evidence would you require?")
        } else if ["阅读","书","book"].contains(where: t.contains) {
            q = tr("借用《清单革命》的思路，这条检查还能再精简吗？",
                   "Borrow a trick from The Checklist Manifesto. How would you simplify this check to one action?")
        } else {
            q = tr("从「", "Thinking about “") + interest + tr("」里借一个辨别好坏的方法。能用它来验证下面这条吗？",
                "”, what test of quality could you borrow for this check?")
        }
        return .init(topic: nil, question: q, check: check, reason: tr("换个角度 · ", "Perspective · ") + interest)
    }

    func preview(work: WaitingWork, reply: String) -> String {
        if openEnded {
            return reply.trimmed.isEmpty ? question : reply
        }
        var lines = [String]()
        if let topic {
            lines.append(tr("个人话题：", "Personal topic: ") + topic)
        } else {
            if !work.project.isEmpty { lines.append(tr("项目：", "Project: ") + work.project) }
            if !work.title.isEmpty { lines.append(tr("任务标题：", "Task title: ") + work.title) }
        }
        lines.append(question)
        if topic == nil && !check.isEmpty && !question.contains(check) { lines.append(tr("核对点：", "Check: ") + check) }
        if !reply.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty { lines.append(reply) }
        lines.append(topic == nil ? tr("给我一条可直接验证的建议。", "Suggest one concrete check.") :
                        tr("接着聊一句，给一个具体例子。", "Continue with one concrete example."))
        return lines.joined(separator:"\n")
    }
}
#endif
