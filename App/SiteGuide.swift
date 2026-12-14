#if os(macOS)
import SwiftUI
import NaturalLanguage

enum SiteRules {
    static let safari = "com.apple.Safari"
    static let chrome = "com.google.Chrome"

    // Only DNS names. A path, password, query or pasted URL is never saved.
    static func domain(_ input: String) -> String? {
        let host = input.trimmed.lowercased()
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...253).contains(host.count), parts.count >= 2,
              parts.allSatisfy({ part in
                  (1...63).contains(part.count) && part.first != "-" && part.last != "-" &&
                  part.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
              }) else { return nil }
        return host
    }

    static func match(_ address: String, rules: [String: String]) -> String? {
        guard let url = URL(string: address), let scheme = url.scheme?.lowercased(),
              ["http", "https"].contains(scheme), let host = url.host()?.lowercased() else { return nil }
        return rules.keys.filter { host == $0 || host.hasSuffix("." + $0) }.max { $0.count < $1.count }
    }

    static func related(_ task: String, to purpose: String) -> Bool {
        let task = String(task.trimmed.prefix(256))
        let purpose = String(purpose.trimmed.prefix(128))
        guard !task.isEmpty, !purpose.isEmpty else { return false }
        if task.localizedCaseInsensitiveContains(purpose) { return true }
        guard let language = NLLanguageRecognizer.dominantLanguage(for: task),
              let embedding = NLEmbedding.sentenceEmbedding(for: language),
              embedding.vector(for: task) != nil, embedding.vector(for: purpose) != nil else { return false }
        let distance = embedding.distance(between: task, and: purpose)
        return distance.isFinite && distance < 0.25
    }

    // Address a running PID, never launch a browser. The target's scripting
    // dictionary specifies the tab and URL properties. No page or title query.
    static func request(for browser: String, pid: pid_t) -> NSAppleEventDescriptor? {
        guard [safari, chrome].contains(browser), pid > 0 else { return nil }
        typealias Descriptor = NSAppleEventDescriptor
        func code(_ text: String) -> UInt32 {
            text.utf8.reduce(0) { ($0 << 8) | UInt32($1) }
        }
        func object(_ kind: String, _ form: String, _ value: Descriptor, _ container: Descriptor) -> Descriptor? {
            let record = Descriptor.record()
            record.setDescriptor(Descriptor(typeCode: code(kind)), forKeyword: code("want"))
            record.setDescriptor(Descriptor(enumCode: code(form)), forKeyword: code("form"))
            record.setDescriptor(value, forKeyword: code("seld"))
            record.setDescriptor(container, forKeyword: code("from"))
            return record.coerce(toDescriptorType: code("obj "))
        }
        guard let window = object("cwin", "indx", Descriptor(int32: 1), .null()),
              let tab = object("prop", "prop", Descriptor(typeCode: code(browser == safari ? "cTab" : "acTa")), window),
              let url = object("prop", "prop", Descriptor(typeCode: code(browser == safari ? "pURL" : "URL ")), tab)
        else { return nil }
        let event = Descriptor(eventClass: code("core"), eventID: code("getd"), targetDescriptor: Descriptor(processIdentifier: pid),
                               returnID: -1, transactionID: 0)
        event.setParam(url, forKeyword: code("----"))
        return event
    }

    struct Result {
        var domain: String?
        var denied = false
    }

    // Run off the UI thread. Return only a matching, user-specified rule.
    static func read(_ browser: String, pid: pid_t, rules: [String: String]) -> Result {
        guard let event = request(for: browser, pid: pid) else { return Result() }
        do {
            let reply = try event.sendEvent(options: [.waitForReply, .neverInteract, .dontRecord], timeout: 0.8)
            if reply.paramDescriptor(forKeyword: 0x6572726e)?.int32Value == -1743 { return Result(denied: true) }
            guard let address = reply.paramDescriptor(forKeyword: 0x2d2d2d2d)?.stringValue else { return Result() }
            return Result(domain: match(address, rules: rules))
        } catch {
            return Result(denied: (error as NSError).code == -1743)
        }
    }
}

struct WebsitePreferences: View {
    @ObservedObject var guide = FocusGuide.shared
    @State private var domain = ""
    @State private var purpose = ""
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(tr("网站提醒 · 试用", "Website alerts · Beta")).font(.headline)
                Spacer()
                Button(tr("返回", "Back"), action: close).buttonStyle(.bordered)
            }
            Text(tr("开启并添加域名后，仅专注时向前台的 Safari 或 Chrome 请求当前标签页地址。系统可能询问自动化权限。只匹配域名和子域名，不读取网页正文，不保留访问记录。", "During focus, request the front tab URL from Safari or Chrome only if enabled with domains. macOS may ask for Automation access. Matches hosts and subdomains locally. No page text or browsing log."))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Toggle(tr("匹配指定网站", "Match selected sites"), isOn: $guide.options.sites)
            if guide.options.sites {
                TextField(tr("域名，如 example.com", "Domain, e.g. example.com"), text: $domain)
                    .textFieldStyle(.roundedBorder)
                HStack {
                    TextField(tr("工作用途，如查财报（选填）", "Work topic (optional)"), text: $purpose)
                        .textFieldStyle(.roundedBorder)
                    Button(tr("添加", "Add")) {
                        guard let name = SiteRules.domain(domain) else { return }
                        guide.options.domains[name] = String(purpose.trimmed.prefix(128))
                        domain = ""
                        purpose = ""
                    }.buttonStyle(.bordered).disabled(SiteRules.domain(domain) == nil)
                }
                if !guide.options.domains.isEmpty {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(guide.options.domains.keys.sorted(), id: \.self) { host in
                                HStack {
                                    Text(host).lineLimit(1)
                                    Text(guide.options.domains[host] ?? "").foregroundStyle(.secondary).lineLimit(1)
                                    Spacer()
                                    Button { guide.options.domains.removeValue(forKey: host) } label: {
                                        Image(systemName: "minus.circle")
                                    }.accessibilityLabel(tr("移除 ", "Remove ") + host)
                                }.font(.callout)
                            }
                        }
                    }.frame(height: min(100, CGFloat(guide.options.domains.count) * 25))
                }
                Toggle(tr("用本机模型减少误提醒", "On-device relevance check"), isOn: $guide.options.localMatching)
                Text(tr("比较任务与填写的工作用途，明显相关时跳过提醒。没有可用模型时只匹配文字。网站规则优先于整个浏览器的设置。", "Skip reminders for a task matching the site's work topic. Without a model, only literal matches count. Site rules override whole-browser rules."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if !guide.denied.isEmpty {
                    Text(tr("缺少浏览器权限，可在系统设置的「隐私与安全性 → 自动化」中检查后重新开启。", "Check Privacy & Security → Automation, then turn this option off and on."))
                        .font(.caption).foregroundStyle(Color.terra).fixedSize(horizontal: false, vertical: true)
                }
            }
        }.toggleStyle(.switch).controlSize(.small)
    }
}
#endif
