#if os(macOS)
import SwiftUI

private final class BubbleHost: NSHostingView<BubbleLabel> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// A transient, non-key panel. Only explicit clicks open the existing popover.
/// Only the explicit close button acknowledges an informational alert.
/// Timeouts, replacement, and window management are passive.
@MainActor final class DeskBubble {
    enum Kind { case hello, cup, report, automatic, preview, invitation, interest, chat, computer, suggestion, queue }
    private var panel: CompanionWindow?
    private var expiry: Task<Void, Never>?
    private var decisionID: UUID?

    static func position(_ size: CGSize, anchor: CGRect, screen: CGRect, below: Bool) -> CGPoint {
        let above = anchor.maxY + 4
        let y = below || above + size.height > screen.maxY ? anchor.minY - size.height - 4 : above
        return CGPoint(x: min(max(anchor.midX - size.width / 2, screen.minX), screen.maxX - size.width),
                       y: min(max(y, screen.minY), screen.maxY - size.height))
    }

    @discardableResult
    func present(_ kind: Kind, desk: TaskDesk, alert: TaskAlert? = nil, question: String? = nil, story: FrontierStory? = nil, tip: FeatureTip? = nil, decision: UUID? = nil) -> Bool {
        // An actionable request has its own lifetime. Routine alerts and
        // greetings cannot evict it before the user has a chance to see it.
        if decisionID != nil { return false }
        if decision == nil {
            if (kind == .computer || kind == .queue) && ComputerCare.shared.alertsPaused { return false }
            if [.report, .automatic, .invitation, .interest, .computer, .suggestion, .queue].contains(kind) {
                guard DesktopCompanion.shared.studio?.active?.phase != .running else { return false }
            }
            if [.invitation, .interest, .computer, .suggestion, .queue].contains(kind) && panel != nil { return false }
        } else if panel != nil { return false }
        dismiss()
        let pet = DesktopCompanion.shared
        guard let studio = pet.studio, pet.environment != .meeting else { return false }
        let menu = pet.panelHidden || pet.mouseThrough || (decision != nil && pet.window?.isOnActiveSpace != true)
        if menu && decision == nil && kind != .report && kind != .automatic && kind != .preview { return false }
        let parent = menu ? MenuPresentation.shared.paw?.window : pet.window
        guard let parent, parent.isVisible, parent.isOnActiveSpace, let screen = parent.screen else { return false }
        let view = BubbleLabel(kind: kind, desk: desk, studio: studio, close: { [weak self] in self?.dismiss() }, alert: alert, question: question, story: story, tip: tip)
        let host = BubbleHost(rootView: view)
        let size = host.fittingSize
        let origin = Self.position(size, anchor: parent.frame, screen: screen.visibleFrame, below: menu)
        let window = CompanionWindow(contentRect: CGRect(origin: origin, size: size),
            styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        window.level = .floating
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hidesOnDeactivate = false
        window.animationBehavior = .none
        window.isReleasedWhenClosed = false
        window.contentView = host
        if !menu { parent.addChildWindow(window, ordered: .above) }
        window.orderFrontRegardless()
        panel = window
        decisionID = decision
        let wasBusy = kind == .computer && ComputerCare.shared.hasNotice
        expiry = Task { [weak self, weak window] in
            var remaining = decision != nil ? 15 : kind == .report || kind == .automatic || kind == .suggestion ? 12 : 8
            while remaining > 0 {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled, let window else { return }
                if let decision {
                    guard CareCoordination.shared.pendingDecisions.contains(where: { $0.id == decision }) else { break }
                    if pet.environment == .meeting || !ComputerCare.screenAvailable ||
                        !parent.isOnActiveSpace || !parent.isVisible || (!menu && (pet.panelHidden || pet.mouseThrough)) {
                        CareCoordination.shared.retryDecision(decision)
                        break
                    }
                    if !window.frame.contains(NSEvent.mouseLocation) { remaining -= 1 }
                    continue
                }
                if (kind == .computer || kind == .queue) && ComputerCare.shared.alertsPaused { break }
                if kind == .computer && (!ComputerCare.shared.enabled || ComputerCare.shared.hasNotice != wasBusy) { break }
                if let tip, !FeatureTips.shared.eligible(tip) || pet.environment == .meeting ||
                    pet.panelHidden || pet.mouseThrough || studio.active != nil || !ComputerCare.screenAvailable ||
                    CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown) < 1 { break }
                if kind == .queue && !CareCoordination.shared.hasLiveJobs { break }
                if let alert, !LiveInbox.shared.feed.unread.contains(where: { $0.notice == alert.notice }) { break }
                if !window.frame.contains(NSEvent.mouseLocation) { remaining -= 1 }
            }
            self?.dismiss()
        }
        return true
    }

    func dismiss() {
        decisionID = nil
        expiry?.cancel()
        expiry = nil
        if let panel {
            panel.parent?.removeChildWindow(panel)
            panel.orderOut(nil)
            panel.contentView = nil
        }
        panel = nil
    }
}

struct BubbleLabel: View {
    let kind: DeskBubble.Kind
    @ObservedObject var desk: TaskDesk
    @ObservedObject var studio: Studio
    let close: () -> Void
    var alert: TaskAlert? = nil
    var question: String? = nil
    var story: FrontierStory? = nil
    var tip: FeatureTip? = nil
    @Environment(\.openURL) private var openURL
    var guide: WaitingGuide = .shared
    var inbox: LiveInbox = .shared

    var body: some View {
        Group {
            if let tip { FeatureSuggestion(tip: tip, close: close, tips: .shared) }
            else if let story { news(story) }
            else { regular }
        }
        .buttonStyle(.plain)
        .font(.gardenLink)
        .foregroundStyle(Color.ink)
        .padding(GardenSpace.related).frame(width: 222)
        .fixedSize(horizontal: false, vertical: true)
        .background(Color.paper, in: RoundedRectangle(cornerRadius: GardenRadius.card))
        .overlay(RoundedRectangle(cornerRadius: GardenRadius.card).strokeBorder(Color.ink, lineWidth: 1.5))
    }

    private func news(_ story: FrontierStory) -> some View {
        VStack(alignment: .leading, spacing: GardenSpace.label) {
            Button {
                read(story)
            } label: {
                VStack(alignment: .leading, spacing: GardenSpace.label) {
                    HStack {
                        Text(verbatim: story.source.rawValue)
                        Spacer()
                        Text(verbatim: String(story.dateLabel.suffix(5)))
                    }.font(.gardenMeta.weight(.semibold)).foregroundStyle(Color.moss)
                    Text(verbatim: story.invitation).lineLimit(3).lineSpacing(2).multilineTextAlignment(.leading)
                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.help(story.title).accessibilityLabel(tr("读原文 ", "Open article ") + story.title)
                .accessibilityIdentifier("bubble.open")
            HStack(spacing: GardenSpace.label) {
                Button { read(story) } label: {
                    HStack(spacing: GardenSpace.label) {
                        Text(tr("读原文", "Read"))
                        Image(systemName: "arrow.up.right")
                    }.font(.gardenDetail.weight(.semibold)).foregroundStyle(Color.paper)
                        .padding(.horizontal, GardenSpace.related).frame(minHeight: 30)
                        .background(Color.moss, in: RoundedRectangle(cornerRadius: GardenRadius.control))
                }.accessibilityIdentifier("bubble.source")
                Button {
                    close()
                    if !guide.selectInvitation(story, in: studio, ask: true) { guide.openNews(studio) }
                    MenuPresentation.shared.showTask?()
                } label: {
                    Text(tr("问 AI", "Ask AI")).font(.gardenDetail.weight(.medium))
                        .frame(minHeight: 30).contentShape(Rectangle())
                }.help(tr("在小卡里写问题，不会自动发送", "Write a question. Nothing is sent yet."))
                    .accessibilityIdentifier("bubble.explain")
                Spacer(minLength: 0)
                quiet
                dismiss
            }
        }
    }

    private func read(_ story: FrontierStory) {
        close()
        let selected = guide.selectInvitation(story, in: studio, ask: false)
        openURL(story.url) { accepted in
            guide.openedSource(story, accepted: accepted)
            if !accepted && (guide.story == story || guide.recentStories.contains(story)) {
                if !selected || guide.story != story { guide.openNews(studio) }
                else { guide.visible = true }
                MenuPresentation.shared.showTask?()
            }
        }
    }

    private var destinationLabel: String {
        switch kind {
        case .computer: return tr("查看电脑状态", "Check Mac status")
        case .queue: return tr("查看重任务队列", "View job queue")
        case .invitation, .interest, .chat: return tr("聊一句", "Let’s talk")
        case .preview: return tr("知道了", "Got it")
        default:
            if let alert {
                return alert.kind == .decision ? tr("查看待确认事项", "View request") : tr("查看消息", "View updates")
            }
            if desk.pending { return tr("去核对", "Review") }
            return desk.isWaiting ? tr("看看进度", "Check progress") : tr("打开小卡", "Open card")
        }
    }

    private var regular: some View {
        HStack(alignment: .top, spacing: GardenSpace.related) {
            Button {
                close()
                if kind == .preview { return }
                if kind == .chat { guide.open(studio) }
                if kind == .invitation || kind == .interest { guide.open(studio, invited: true) }
                if let alert { guide.visible = false; inbox.open(alert) }
                if kind == .report { WaitingGuide.shared.visible = false }
                if kind == .queue { MenuPresentation.shared.showPage?(.queue) }
                else if kind == .computer { MenuPresentation.shared.showPage?(.care) }
                else { MenuPresentation.shared.showTask?() }
            } label: {
                VStack(alignment: .leading, spacing: GardenSpace.label) {
                    if kind == .computer || kind == .queue {
                        Text(question ?? tr("电脑有点忙，点这里看看。", "Your Mac is busy. Check details."))
                    } else if kind == .chat {
                        Text(guide.prefs.frontier == true
                             ? tr("有空？来聊聊 AI 前沿。", "Got a moment for some AI news?")
                             : tr("还在等？我在呢。", "Still waiting? I’m here."))
                    } else if kind == .invitation {
                        Text(question ?? tr("结果出来，你最想先看什么？", "While we wait, what should we check first?"))
                    } else if kind == .interest {
                        Text(tr("换个话题，放松一下？", "Change the subject for a bit?"))
                    } else if kind == .preview {
                        Text(tr("测试成功，消息会出现在这里。", "Test only · You’ll see updates here."))
                    } else if let alert {
                        Text(alert.source.rawValue + " · " + alert.message).lineLimit(3)
                    } else if desk.pending, let turn = desk.round?.turn {
                        Text("Codex · " + turn.caption)
                    } else if kind == .cup {
                        TimelineView(.periodic(from: .now, by: 1)) { time in
                            let progress = BrewProgress.read(studio, breakLeft: CoffeeBreak.shared.remaining, at: time.date)
                            Text(DesktopCompanion.peekLabel(progress, studio: studio))
                                .monospacedDigit().lineLimit(2)
                        }
                    } else if desk.isWaiting {
                        Text(tr("我陪你等，想起什么就记下来。", "Take your time. Leave a note if you like."))
                    } else {
                        Text(tr("呼噜，我是", "Purr, I’m ") + DesktopCompanion.shared.catName +
                             tr("。点这里或菜单栏的爪印找我。", ". Find me here or in the paw menu."))
                    }
                    Label(destinationLabel, systemImage: "pawprint.fill")
                        .font(.gardenDetail.weight(.medium)).foregroundStyle(Color.moss)
                }
                .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }
            .accessibilityIdentifier("bubble.open")
            if kind == .invitation || kind == .interest { quiet }
            if kind == .cup && !desk.pending && !DeskCoffee.shared.hasCoffee {
                Button {
                    close()
                    DeskCoffee.shared.brew()
                } label: {
                    Image(systemName: "cup.and.saucer.fill")
                        .padding(GardenSpace.related).background(Color.moss.opacity(0.12), in: Circle())
                }
                .accessibilityLabel(DeskCoffee.shared.title)
                .help(DeskCoffee.shared.title)
                .accessibilityIdentifier("bubble.brew")
            }
            dismiss
        }
    }

    private var quiet: some View {
        Button { close(); guide.quiet(today: true) } label: {
            Image(systemName: "moon").frame(width: 28, height: 28).contentShape(Rectangle())
        }.help(tr("今天不再搭话", "No more invitations today")).accessibilityLabel(tr("今天不再搭话", "No more invitations today"))
            .accessibilityIdentifier("waiting.quiet")
    }

    private var dismiss: some View {
        let label = alert.map { inbox.canAcknowledge($0) } == true
            ? tr("知道了，关闭这条提醒", "Mark as read and close")
            : tr("关闭气泡", "Dismiss bubble")
        return Button {
            if let alert { inbox.acknowledge(alert) }
            close()
        } label: { Image(systemName: "xmark").frame(width: 28, height: 28).contentShape(Rectangle()) }
            .help(label).accessibilityLabel(label)
            .accessibilityIdentifier("bubble.dismiss")
    }
}
#endif
