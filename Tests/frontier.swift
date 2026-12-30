import Foundation
@testable import FocusGarden

@main @MainActor enum FrontierTests {
    /// Hold even cancelled callbacks, so late responses can be delivered in any order.
    @MainActor final class Client: TaskStatusReading {
        var pending = [(StatusResult) -> Void]()
        var sent = [String]()
        let offer = ChatOffer(ticket: UUID(), model: "fixture")
        func read(_ request: StatusRequest, reply: @escaping (StatusResult) -> Void) {
            switch request {
            case .prepareChat: break
            case .ask(let id, let text):
                precondition(id == offer.ticket)
                sent.append(text)
            default: preconditionFailure("A private label or live account was requested")
            }
            pending.append(reply)
        }
        func close() {}
        func finish(_ value: StatusResult) { pending.removeFirst()(value) }
    }

    static func main() async throws {
        let suite = "studio.frontier-test." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let old = try JSONEncoder().encode(WaitingPreferences())
        let original = try JSONDecoder().decode(WaitingPreferences.self, from: old)
        precondition(!original.invites && !WaitingPreferences.isAI("painting") && WaitingPreferences.isAI("AI 前沿"))
        let raw = """
        [{"paper":{"id":"2607.12345","publishedAt":"2026-07-15T10:00:00.000Z","title":"A shared cross-layer KV cache","summary":"A synthetic abstract."}},
        {"paper":{"id":"2607.54321","publishedAt":"2026-07-15T10:00:00Z","title":"An office opening","summary":"attention"}},
        {"paper":{"id":"2507.12345","publishedAt":"2026-07-15T10:00:00Z","title":"An older transformer","summary":"old"}},
        {"paper":{"id":"2607.13245/../","publishedAt":"2026-07-15T10:00:00Z","title":"KV cache","summary":"bad URL"}}]
        """
        let papers = try FrontierNews.parse(Data(raw.utf8), from: .paper)
        precondition(papers.count == 1 && papers[0].angle == .sharedCache)
        let row = """
        <item><title><![CDATA[LoRA fine-tuning]]></title><link>https://huggingface.co/blog/example</link>
        <description><![CDATA[One <b>thing</b> &#8230;]]></description><pubDate>Wed, 15 Jul 2026 10:00:00 GMT</pubDate></item>
        """
        let rss = "<rss><channel>" + row + row.replacingOccurrences(of: "co/blog", with: "co.invalid/blog") +
            row.replacingOccurrences(of: "https:", with: "http:") + "</channel></rss>"
        let posts = try FrontierNews.parse(Data(rss.utf8), from: .blog)
        precondition(posts.count == 1 && posts[0].excerpt == "One thing")
        precondition((try? FrontierNews.parse(Data("<!DOCTYPE x><rss/>".utf8), from: .blog)) == nil)
        precondition((try? FrontierNews.parse(Data(repeating: 0, count: 1_200_001), from: .blog)) == nil)
        let published = papers[0].published
        let combined = papers + posts + papers
        precondition(FrontierNews.ranked(combined, now: published) == papers + posts)
        precondition(FrontierNews.ranked(combined, now: published.addingTimeInterval(-1)).isEmpty)
        precondition(FrontierNews.ranked(combined, now: published.addingTimeInterval(14 * 86400 + 1)).isEmpty)
        let awsFeed = rss.replacingOccurrences(of: "huggingface.co/blog/", with: "aws.amazon.com/blogs/machine-learning/")
            .replacingOccurrences(of: "LoRA fine-tuning", with: "Designing an MCP Gateway")
        let aws = try FrontierNews.parse(Data(awsFeed.utf8), from: .aws)
        let googleFeed = rss.replacingOccurrences(of: "huggingface.co", with: "research.google")
        let google = try FrontierNews.parse(Data(googleFeed.utf8), from: .google)
        let mismatch = try FrontierNews.parse(Data(awsFeed.utf8), from: .google)
        precondition(aws.count == 1 && aws[0].angle == .agent && google.count == 1 && mismatch.isEmpty)
        precondition(papers[0].fresh(at: published.addingTimeInterval(72 * 3600)))
        precondition(!papers[0].fresh(at: published.addingTimeInterval(72 * 3600 + 1)))
        let ninthDay = published.addingTimeInterval(9 * 86400)
        precondition(FrontierNews.ranked(combined, now: ninthDay).isEmpty && papers[0].recent(at: ninthDay))
        precondition(posts[0].source.publisher == papers[0].source.publisher)
        precondition(FrontierNews.pick(posts + aws, after: [papers[0].source.publisher], angle: .vision) == aws[0])
        print("PASS 72h limit, history, new feed host restrictions and publisher rotation")
        print("PASS old preferences opt out, RSS/JSON, source restriction, dedup, date, ranking, size and markup")

        let client = Client()
        let live = FrontierStory(source: .paper, url: papers[0].url, published: Date().addingTimeInterval(-60),
                                 title: "Example paper", excerpt: "Public sample", angle: .cache)
        let guide = WaitingGuide(defaults: defaults, news: { [live] in [live] }, client: { client })
        guide.load("local")
        let job = WaitingWork(id: "task", source: .codex, session: "private-session",
                              started: Date(), note: "do not send")
        guide.choose(job)
        guide.prefs.frontier = true
        guide.readFrontier()
        for _ in 0..<100 where guide.readingNews { try await Task.sleep(nanoseconds: 10_000_000) }
        precondition(guide.story == live && guide.unseenStory(at: Date()) == nil && client.pending.isEmpty)
        guide.post()
        guide.startQuestion()
        guide.post()
        precondition(guide.asking && client.pending.isEmpty && !guide.canPrepare)
        precondition(guide.recentStories == [live] && !guide.wasOpened(live))
        guide.openedSource(live, accepted: false)
        precondition(guide.linkFailed && !guide.wasOpened(live))
        guide.openedSource(live, accepted: true)
        precondition(!guide.linkFailed && guide.wasOpened(live))
        guide.clearRecent()
        precondition(guide.recentStories.isEmpty && !guide.wasOpened(live) && guide.unseenStory(at: Date()) == nil)
        let unsafe = FrontierStory(source: .paper, url: live.url, published: live.published,
                                   title: "Long \"title\"\nnext", excerpt: "", angle: .cache)
        precondition(!unsafe.material.contains("excerpt") && !unsafe.material.contains(live.url.absoluteString))
        precondition(unsafe.material.split(separator: "\n").count == 3 && unsafe.material.contains("\\nnext"))
        guide.reply = "User-selected excerpt. Explain this part."
        guide.post()
        guide.post()
        precondition(guide.busy && guide.canResume && guide.preview == nil && client.pending.count == 1 && client.sent.isEmpty)
        let first = client.pending[0]
        client.finish(.offer(client.offer))
        first(.offer(client.offer))
        precondition(guide.sending && client.sent.count == 1 && client.sent[0].contains("Public sample"))
        precondition(client.sent[0].contains(guide.reply) && !client.sent[0].contains(live.url.absoluteString))
        precondition(!client.sent[0].contains("do not send") && !client.sent[0].contains("private-session"))
        client.finish(.answer("reply A"))
        guide.readingProgress = 0.5
        guide.reply = "my follow-up"
        guide.post()
        client.finish(.offer(client.offer))
        precondition(client.sent[1].contains("reply A") && client.sent[1].hasSuffix("my follow-up") &&
                     client.sent[1].contains("Example paper") && guide.preview == nil)
        client.finish(.answer("reply B"))
        precondition(guide.readingProgress == nil && guide.canResume)
        guide.reply = "which one?"
        guide.post()
        client.finish(.offer(client.offer))
        precondition(client.sent[2].contains("reply A") && client.sent[2].contains("my follow-up") &&
                     client.sent[2].contains("reply B") && client.sent[2].utf8.count <= WaitingGuide.maxBytes)
        client.finish(.answer("reply C"))
        precondition(guide.exchanges.count == 3 && guide.reply.isEmpty)
        print("PASS public article, no automatic model or project metadata, two direct follow-ups with context")

        guide.reply = "unsent draft"
        guide.readingProgress = 0.75
        guide.post()
        guide.cancel()
        guide.post()
        client.finish(.offer(client.offer))
        precondition(client.sent.count == 3 && guide.busy)
        client.finish(.exhausted)
        precondition(guide.reply == "unsent draft" && guide.readingProgress == 0.75 && !guide.busy && !guide.issue.isEmpty &&
                     guide.answer == "reply C" && guide.preview == nil && client.pending.isEmpty)
        guide.post()
        client.finish(.offer(client.offer))
        precondition(!client.sent[3].contains("reply A") && client.sent[3].contains("reply B"))
        guide.load("other")
        client.finish(.answer("late response"))
        precondition(!guide.canResume && guide.readingProgress == nil)
        precondition(guide.answer.isEmpty && guide.story == nil && guide.prefs.seenStories == nil)
        guide.load("local")
        precondition(guide.prefs.frontier == true && guide.prefs.seenStories == [live.id])
        let stored = String(decoding: defaults.data(forKey: "garden.companion.v1.local")!, as: UTF8.self)
        precondition(!stored.contains("reply A") && !stored.contains(live.title) && !stored.contains("unsent draft"))
        print("PASS double click, cancellation during prep, quota error, delayed answers, scope isolation and no stored chat")

        guide.prefs.frontier = false
        guide.choose(job)
        guide.post()
        client.finish(.offer(client.offer))
        precondition(guide.preview != nil && client.sent.count == 4)
        guide.cancel()
        guide.personal("AI 前沿")
        guide.reply = "Only this question"
        guide.post()
        client.finish(.offer(client.offer))
        precondition(client.sent.last == "Only this question")
        client.finish(.unavailable)
        precondition(guide.reply == "Only this question" && !guide.busy && !guide.issue.isEmpty)
        guide.reply = String(repeating: "问", count: 1066) + "123"
        guide.post()
        client.finish(.offer(client.offer))
        precondition(guide.excessBytes == 1 && !guide.canSend && client.sent.count == 5)
        guide.cancel()
        guide.reply.removeLast()
        guide.post()
        client.finish(.offer(client.offer))
        precondition(client.sent.last?.utf8.count == 3200)
        client.finish(.answer("OK"))
        print("PASS private note review, unrelated starter removed, failure keeps draft, 3200/3201 bytes")

        guide.reply = "Keep my draft"
        guide.prepare()
        client.finish(.offer(client.offer))
        guide.preview = "Only this edited text"
        guide.send()
        precondition(guide.sending && client.sent.last == "Only this edited text")
        let sent = client.sent.count
        guide.stopWaiting()
        precondition(guide.previewEdited && guide.preview == "Only this edited text" && !guide.canSend)
        client.finish(.answer("late"))
        precondition(guide.previewEdited && guide.answer == "OK" && client.sent.count == sent)
        guide.prepareOnce(guide.preview!)
        client.finish(.exhausted)
        precondition(guide.previewEdited && guide.preview == "Only this edited text" && client.sent.count == sent)
        guide.cancel()
        print("PASS stopped and expired previews retain user edits and never replay a delayed send")

        let alternate = FrontierStory(source: .blog, url: posts[0].url, published: live.published,
                                      title: "Alternate post", excerpt: "", angle: .tuning)
        let once = WaitingGuide(defaults: defaults, news: { [live, alternate] in [live, alternate] }, client: { client })
        once.load("once")
        once.choose(job)
        once.readFrontier()
        for _ in 0..<100 where once.readingNews { try await Task.sleep(nanoseconds: 10_000_000) }
        let initial = once.story
        once.findAnotherStory()
        precondition(once.story != initial && once.recentStories.count == 2 && once.prefs.seenStories == nil)
        once.load("other")
        precondition(once.recentStories.isEmpty && !once.canResume && client.pending.isEmpty)
        print("PASS one-time recommendations rotate without subscriptions or cross-library history")

        let news = FrontierStory(source: .aws, url: aws[0].url, published: live.published.addingTimeInterval(-3600),
                                 title: "AI agents", excerpt: "", angle: .agent)
        let oldNews = FrontierStory(source: .google, url: google[0].url, published: live.published.addingTimeInterval(-90000),
                                    title: "Older story", excerpt: "", angle: .training)
        precondition(FrontierNews.pick([live, oldNews], after: [live.source.publisher], angle: .cache) == live)
        let follow = WaitingGuide(defaults: defaults, news: { [live, alternate, news] in [live, alternate, news] }, client: { client })
        follow.load("rotation")
        follow.choose(job)
        follow.prefs.frontier = true
        follow.readFrontier()
        for _ in 0..<100 where follow.readingNews { try await Task.sleep(nanoseconds: 10_000_000) }
        precondition(follow.story == live && follow.unseenStory(at: Date()) == news)
        follow.another()
        precondition(follow.story == news)
        follow.prefs.lastNewsInvite = Date()
        follow.prefs.lastNewsPublisher = live.source.publisher
        precondition(!follow.inviteFrontier(at: Date(), target: "x", batch: []) { _ in preconditionFailure() })
        follow.prefs.lastNewsInvite = Date().addingTimeInterval(-12 * 3600)
        precondition(follow.inviteFrontier(at: Date(), target: "x", batch: []) { $0 == alternate })
        precondition(follow.unseenStory(at: Date()) == nil)
        print("PASS fresh-first manual rotation, single-publisher cooldown, unseen invitations")
        let offline = WaitingGuide(defaults: defaults, news: { throw URLError(.notConnectedToInternet) }, client: { client })
        offline.choose(job)
        offline.readFrontier()
        for _ in 0..<100 where offline.readingNews { try await Task.sleep(nanoseconds: 10_000_000) }
        precondition(offline.newsIssue != nil && offline.story == nil && client.pending.isEmpty)
        offline.readFrontier(refresh: true)
        offline.load("other")
        await Task.yield()
        precondition(!offline.readingNews && offline.newsIssue == nil && offline.story == nil)
        print("PASS unreachable feeds and cancelling a refresh on library change")
    }
}
