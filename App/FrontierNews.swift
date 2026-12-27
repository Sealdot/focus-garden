#if os(macOS)
import Foundation
import CryptoKit

/// Only public feeds. Interest names, project metadata and chat are never inputs.
struct FrontierStory: Equatable, Sendable {
    enum Source: String, Sendable {
        case paper = "Hugging Face · Papers"
        case blog = "Hugging Face"
        case nvidia = "NVIDIA"
    }

    let source: Source
    let url: URL
    let published: Date
    let title: String
    let excerpt: String
    let angle: Angle

    var id: String { Data(SHA256.hash(data: Data(url.absoluteString.utf8)).prefix(12)).base64EncodedString() }

    func recent(at now: Date) -> Bool {
        (0...14 * 86400).contains(now.timeIntervalSince(published))
    }

    /// Match the headline, not incidental mentions in an abstract. These are
    /// discussion questions, never generated claims about the authors' results.
    enum Angle: CaseIterable, Sendable {
        case sharedCache, cache, experts, attention, quantization, speculation, tuning
        case distillation, context, transformer, world, vision, inference, training, agent

        var terms: [String] {
            switch self {
            case .sharedCache: return ["shared cross-layer kv cache", "cross-layer kv cache sharing", "跨层共享 kv 缓存"]
            case .cache: return ["kv cache", "kv-cache", "kv 缓存", "kv缓存"]
            case .experts: return ["mixture of experts", "mixture-of-experts", " moe ", "混合专家"]
            case .attention: return ["attention", "注意力机制"]
            case .quantization: return ["quantization", "quantized", "量化推理", "模型量化"]
            case .speculation: return ["speculative decoding", "drafters", "投机解码", "推测解码"]
            case .tuning: return [" lora ", "fine-tun", "finetuning", "微调"]
            case .distillation: return ["distillation", "模型蒸馏", "知识蒸馏"]
            case .context: return ["long context", "long-context", "长上下文"]
            case .transformer: return ["transformer", "state space model", "模型架构"]
            case .world: return ["world model", "世界模型", "video diffusion"]
            case .vision: return ["vision-language", "multimodal", "多模态"]
            case .inference: return ["inference engine", "llm inference", "vllm", "推理加速", "推理引擎"]
            case .training: return ["reinforcement learning", "pretraining", "pre-training", "强化学习", "预训练"]
            case .agent: return ["multi-agent", "agent harness", "智能体架构", "多智能体", "ai 智能体"]
            }
        }

        var question: String {
            switch self {
            case .sharedCache: return tr("长对话很占显存。如果让模型的不同层共用一份 KV 缓存，会怎样？", "Long chats eat up memory. What if several layers shared one KV cache?")
            case .cache: return tr("聊得越久，KV 缓存就越大。哪些内容值得留在显存里？", "The KV cache grows as we chat. What actually needs to stay in memory?")
            case .experts: return tr("混合专家模型每次只用一部分参数。谁来决定该请哪位专家？", "A mixture of experts uses only some weights at a time. Who picks the experts?")
            case .attention: return tr("读一段长文时，模型需要把每两个词都比较一遍吗？", "Does attention really need to compare every pair of tokens in a long text?")
            case .quantization: return tr("用更少的位数存模型，最容易丢掉什么？", "What gets lost when a model uses fewer bits?")
            case .speculation: return tr("让小模型先打草稿，再请大模型核对，为什么反而更快？", "Why can a small model drafting for a larger one save time?")
            case .tuning: return tr("想教模型一门新本事，只改一小部分参数够吗？", "Can changing a few weights teach a model a new skill?")
            case .distillation: return tr("模型蒸馏像带徒弟。只学老师的答案，能学会它的思路吗？", "Can a student model learn how to reason from a teacher’s answers alone?")
            case .context: return tr("能读下一整本书，和记得书里每个细节，差在哪儿？", "Why is reading a whole book easier than recalling every detail?")
            case .transformer: return tr("处理一串很长的输入时，模型的哪部分最费力？", "Which part of a model does the most work on a long sequence?")
            case .world: return tr("预测下一帧画面，能让模型学会推演接下来会发生什么吗？", "Can predicting the next frame teach a model how the world works?")
            case .vision: return tr("模型同时读图和文字时，怎么知道一句话指的是图里哪一块？", "How does a model connect a phrase with the right part of a picture?")
            case .inference: return tr("同一个模型，换个推理引擎为什么就能更快？", "Why can a different inference engine speed up the very same model?")
            case .training: return tr("模型在训练时得到的反馈，会怎么改变下一次回答？", "How does feedback during training change the next answer?")
            case .agent: return tr("把任务交给智能体，哪一步最值得单独做一次判断？", "Which decision in an agent’s workflow deserves a separate check?")
            }
        }

        static func match(_ title: String) -> Self? {
            let text = " " + title.lowercased() + " "
            return allCases.first { angle in angle.terms.contains(where: text.contains) }
        }
    }

    var dateLabel: String {
        published.formatted(.iso8601.year().month().day().dateSeparator(.dash))
    }

    var invitation: String {
        if angle == .sharedCache {
            return tr("这篇研究让模型的不同层共用一份 KV 缓存。聊得久了，能省多少显存？",
                      "This paper shares one KV cache across layers. How much memory could that save in a long chat?")
        }
        let name = title.components(separatedBy: ": ").first ?? ""
        if name != title, (2...22).contains(name.count), name.range(of: "^[A-Za-z0-9][A-Za-z0-9 .+_-]+$", options: .regularExpression) != nil {
            return tr("看到《\(name)》。", "I found “\(name)”. ") + angle.question
        }
        if title.unicodeScalars.contains(where: { $0.properties.isIdeographic }) { return title }
        return (source == .paper ? tr("有篇新论文。", "New paper. ") : tr("看到一篇技术博客。", "New blog post. ")) + angle.question
    }

    var material: String {
        // Keep all untrusted content in one delimited data field. No fetching
        // linked pages, model-generated titles or automatic tool requests.
        let fields = ["source": source.rawValue, "date": dateLabel, "title": title, "excerpt": excerpt]
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let encoded = (try? encoder.encode(fields)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        return tr("公开资料（仅标题和已有节选）：", "Source data (title and available excerpt only): ") + encoded
    }
}

enum FrontierNews {
    typealias Fetch = @Sendable () async throws -> [FrontierStory]
    private enum Failure: Error { case invalidResponse }
    private static let limit = 1_200_000

    static func fetch() async throws -> [FrontierStory] {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 8
        configuration.timeoutIntervalForResource = 12
        let session = URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let feeds: [(FrontierStory.Source, String)] = [
            (.paper, "https://huggingface.co/api/daily_papers"),
            (.blog, "https://huggingface.co/blog/feed.xml"),
            (.nvidia, "https://developer.nvidia.cn/blog/feed/")
        ]
        var results = [FrontierStory]()
        var reached = false
        await withTaskGroup(of: [FrontierStory]?.self) { group in
            for (source, endpoint) in feeds {
                group.addTask {
                    do {
                        let (bytes, response) = try await session.bytes(from: URL(string: endpoint)!)
                        guard (response as? HTTPURLResponse)?.statusCode == 200,
                              response.expectedContentLength <= limit else { return nil }
                        var data = Data()
                        for try await byte in bytes {
                            guard data.count < limit else { return nil }
                            data.append(byte)
                        }
                        return try parse(data, from: source)
                    } catch { return nil }
                }
            }
            for await list in group {
                if let list { reached = true; results += list }
            }
        }
        try Task.checkCancellation()
        guard reached else { throw Failure.invalidResponse }
        return ranked(results, now: Date())
    }

    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    static func ranked(_ items: [FrontierStory], now: Date) -> [FrontierStory] {
        var titles = Set<String>(), links = Set<URL>()
        func score(_ item: FrontierStory) -> Double {
            let priority: Double
            switch item.angle {
            case .sharedCache, .cache, .experts, .attention, .quantization, .speculation: priority = 3
            case .agent, .vision, .training: priority = 0
            default: priority = 1
            }
            return item.published.timeIntervalSince1970 / 86400 + priority + (item.excerpt.isEmpty ? 0 : 1)
        }
        let sorted = items.filter { $0.recent(at: now) }.sorted {
            let a = score($0), b = score($1)
            return a == b ? $0.url.absoluteString < $1.url.absoluteString : a > b
        }.filter { links.insert($0.url).inserted && titles.insert($0.title.lowercased()).inserted }
        // Offer different lines of discussion before repeating a topic.
        var angles = Set<FrontierStory.Angle>()
        var rest = [FrontierStory]()
        let first = sorted.filter {
            if angles.insert($0.angle).inserted { return true }
            rest.append($0)
            return false
        }
        return first + rest
    }

    private struct Entry: Decodable {
        struct Paper: Decodable { let id, title, publishedAt, summary: String }
        let paper: Paper
    }

    static func parse(_ data: Data, from source: FrontierStory.Source) throws -> [FrontierStory] {
        guard data.count <= limit else { throw Failure.invalidResponse }
        if source == .paper {
            let iso = ISO8601DateFormatter()
            iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            let seconds = ISO8601DateFormatter()
            return try JSONDecoder().decode([Entry].self, from: data).compactMap { item in
                let row = item.paper
                guard row.id.range(of: #"^[0-9]{4}\.[0-9]{4,5}$"#, options: .regularExpression) != nil,
                      let date = iso.date(from: row.publishedAt) ?? seconds.date(from: row.publishedAt),
                      // Resubmissions of old papers sometimes carry a new date.
                      row.id.prefix(4) == row.publishedAt.dropFirst(2).prefix(5).replacingOccurrences(of: "-", with: ""),
                      let url = URL(string: "https://huggingface.co/papers/" + row.id) else { return nil }
                return story(source, url, date, row.title, row.summary)
            }
        }
        guard let xml = String(data: data, encoding: .utf8),
              !xml.localizedCaseInsensitiveContains("<!DOCTYPE"),
              !xml.localizedCaseInsensitiveContains("<!ENTITY") else { throw Failure.invalidResponse }
        let parser = XMLParser(data: data)
        let reader = RSS()
        parser.shouldResolveExternalEntities = false
        parser.delegate = reader
        guard parser.parse(), reader.isFeed else { throw Failure.invalidResponse }
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "EEE, dd MMM yyyy HH:mm:ss Z"
        return reader.rows.compactMap { row in
            guard let link = row["link"]?.trimmed, let url = URL(string: link),
                  url.scheme == "https", url.user == nil, url.password == nil, url.port == nil,
                  url.host == (source == .blog ? "huggingface.co" : "developer.nvidia.cn"),
                  url.path.hasPrefix("/blog/"), url.path.count > 6,
                  let raw = row["pubDate"], let date = format.date(from: raw.trimmed) else { return nil }
            return story(source, url, date, row["title"] ?? "", row["description"] ?? "")
        }
    }

    private static func story(_ source: FrontierStory.Source, _ url: URL, _ date: Date,
                              _ title: String, _ excerpt: String) -> FrontierStory? {
        func plain(_ raw: String, _ limit: Int) -> String {
            let text = String(raw.prefix(3000))
                .replacingOccurrences(of: "<[^>]*>|&(#?[a-zA-Z0-9]+);", with: " ", options: .regularExpression)
                .replacingOccurrences(of: #"[\p{Cc}\p{Cf}\s]+"#, with: " ", options: .regularExpression)
            return String(text.trimmed.prefix(limit))
        }
        let headline = plain(title, 180)
        guard let angle = FrontierStory.Angle.match(headline) else { return nil }
        return .init(source: source, url: url, published: date, title: headline, excerpt: plain(excerpt, 600), angle: angle)
    }

    private final class RSS: NSObject, XMLParserDelegate {
        var rows = [[String: String]]()
        var isFeed = false
        private var item: [String: String]?
        private var field: String?
        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                    qualifiedName: String?, attributes attributeDict: [String: String] = [:]) {
            if name == "rss" { isFeed = true }
            if name == "item" { item = [:] }
            if item != nil, ["title","link","pubDate","description"].contains(name) { field = name }
        }
        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if let field { item?[field, default: ""] += string }
        }
        func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
            self.parser(parser, foundCharacters: String(decoding: CDATABlock, as: UTF8.self))
        }
        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            if name == field { field = nil }
            if name == "item", let row = item { rows.append(row); item = nil }
        }
    }
}
#endif
