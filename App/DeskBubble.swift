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

    static func position(_ size: CGSize, anchor: CGRect, screen: CGRect, below: Bool) -> CGPoint {
        let above = anchor.maxY + 4
        let y = below || above + size.height > screen.maxY ? anchor.minY - size.height - 4 : above
        return CGPoint(x: min(max(anchor.midX - size.width / 2, screen.minX), screen.maxX - size.width),
                       y: min(max(y, screen.minY), screen.maxY - size.height))
    }

    @discardableResult
    func present(_ kind: Kind, desk: TaskDesk, alert: TaskAlert? = nil, question: String? = nil, story: FrontierStory? = nil, tip: FeatureTip? = nil) -> Bool {
        if kind == .report || kind == .automatic || kind == .invitation || kind == .interest || kind == .computer || kind == .suggestion || kind == .queue {
            guard DesktopCompanion.shared.studio?.active?.phase != .running else { return false }
        }
        if (kind == .invitation || kind == .interest || kind == .computer || kind == .suggestion || kind == .queue) && panel != nil { return false }
        dismiss()
        let pet = DesktopCompanion.shared
        guard let studio = pet.studio, pet.environment != .meeting else { return false }
        let menu = pet.panelHidden || pet.mouseThrough
        if menu && kind != .report && kind != .automatic && kind != .preview { return false }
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
        let wasBusy = kind == .computer && ComputerCare.shared.hasNotice
        expiry = Task { [weak self, weak window] in
            var remaining = kind == .report || kind == .automatic || kind == .suggestion ? 12 : 8
            while remaining > 0 {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled, let window else { return }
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
                close()
                guide.open(studio, invited: true)
                MenuPresentation.shared.showTask?()
            } label: {
                VStack(alignment: .leading, spacing: GardenSpace.label) {
                    HStack {
                        Text(verbatim: story.source.rawValue)
                        Spacer()
                        Text(verbatim: String(story.dateLabel.suffix(5)))
                        Image(systemName: "chevron.right")
                    }.font(.gardenMeta.weight(.semibold)).foregroundStyle(Color.moss)
                    Text(verbatim: story.invitation).lineLimit(4).lineSpacing(2).multilineTextAlignment(.leading)
                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.help(tr("查看这条消息和出处", "Read this story and see the source"))
                .accessibilityIdentifier("bubble.open")
            HStack(spacing: GardenSpace.label) {
                Button {
                    close()
                    guide.open(studio, invited: true, explainStoryID: story.id)
                    MenuPresentation.shared.showTask?()
                } label: {
                    Label(tr("让 Codex 讲讲", "Ask Codex"), systemImage: "bubble.left")
                        .font(.gardenDetail.weight(.semibold)).foregroundStyle(Color.moss)
                        .frame(minHeight: 28).contentShape(Rectangle())
                }.help(tr("使用订阅额度，直接在小卡里回答", "Uses your allowance to reply in the card"))
                    .accessibilityIdentifier("bubble.explain")
                Spacer(minLength: 0)
                quiet
                dismiss
            }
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
                    Label(kind == .invitation || kind == .interest || kind == .chat ? tr("聊一句", "Let’s talk") : kind == .preview ? tr("知道了", "Got it") : alert != nil ? tr("查看消息", "View updates") : desk.pending ? tr("去核对", "Review") : desk.isWaiting ? tr("看看进度", "Check progress")
                          : tr("打开小卡", "Open card"), systemImage: "pawprint.fill")
                        .font(.gardenMeta.weight(.semibold)).foregroundStyle(Color.moss)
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
        }.help(tr("今天安静", "Quiet today")).accessibilityLabel(tr("今天安静", "Quiet today"))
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
