import Foundation

// Translate known presentation strings only. Keep storage, journal text,
// generated identifiers, conflict payloads and the wire format untouched.
extension SaveStatus {
    var uiTitle: String { uiMessage(title) }
    var uiDetail: String { uiMessage(detail) }
}

extension RoomTheme {
    var uiTitle: String {
        switch self {
        case .daylight: return tr(title, "Afternoon")
        case .dusk: return tr(title, "Dusk")
        case .night: return tr(title, "Lamplight")
        }
    }
}

extension PreferenceField {
    var uiTitle: String {
        switch self {
        case .name: return tr(title, "Project name")
        case .cat: return tr(title, "Cat name")
        case .coat: return tr(title, "Coat")
        case .theme: return tr(title, "Room")
        case .seconds: return tr(title, "Focus length")
        case .motion: return tr(title, "Motion")
        case .sound: return tr(title, "End sound")
        }
    }

    func uiDisplay(_ raw: String?) -> String {
        guard uiEnglish else { return display(raw) }
        guard let raw else { return "Use default" }
        switch self {
        case .name, .cat: return raw
        case .coat: return Coat(rawValue: raw).map(uiCoat) ?? raw
        case .theme: return RoomTheme(rawValue: raw)?.uiTitle ?? raw
        case .motion, .sound: return raw == "true" ? "On" : "Off"
        case .seconds: return Int(raw).map(uiDuration) ?? raw
        }
    }
}

func uiQueue(_ count: Int) -> String {
    tr("待同步的更改 \(count) 项", count == 1 ? "1 change pending" : "\(count) changes pending")
}

private let messages: [String: String] = [
    "连接需处理": "Connection needs attention",
    "未能连接 Mac。请检查两端的 Wi-Fi 和本地网络权限，再用新的匹配码重试。": "Couldn't connect. Check Wi-Fi and local network access, then use a new code.",
    "已存本机": "Saved locally",
    "本机无记录": "No local records",
    "本机资料读取失败 · 已暂停同步": "Cannot open local data · Sync paused",
    "原文件已保留。请从已核验的备份恢复。": "The original file is intact. Restore a verified backup.",
    "回执待确认": "Receipt pending",
    "服务回执未能写入本机，重试时沿用原操作编号。": "Could not save the server receipt. Retrying will use the same operation ID.",
    "本次修改未保存": "Changes not saved",
    "本次输入尚未同步。请检查可用空间后回到原输入重试。": "These changes have not synced. Check available storage and retry in the editor.",
    "同步有冲突": "Sync conflict",
    "未配对": "Not paired",
    "配对后可在另一台设备继续。": "Pair another device to continue there.",
    "请核对当前资料库和配对。": "Check the current library and pairing.",
    "连接恢复后可继续同步，也可立即重试。": "Sync resumes when the connection returns. You can also retry now.",
    "等待同步": "Sync pending",
    "正在等待服务确认。": "Waiting for the server to confirm.",
    "已同步": "Synced",
    "已连接": "Connected",
    "请使用 HTTPS 或附近连接": "Use HTTPS or a nearby connection",
    "请先保存本机资料。": "Save your work before pairing.",
    "无法保存连接，请检查钥匙串及本机资料后重试。": "Could not save this connection. Check Keychain and local storage, then try again.",
    "匹配码已过期，请在 Mac 上重新生成。": "Code expired. Create another one on your Mac.",
    "匹配失败次数过多，请在 Mac 上重新生成匹配码。": "Too many attempts. Create a new code on your Mac.",
    "连接凭据不可用，请解除连接后重新匹配。": "Connection key unavailable. Disconnect and pair again.",
    "连接已停用，钥匙串清理失败。": "Disconnected. The old key could not be removed from Keychain.",
    "无法创建连接。": "Could not create the connection.",
    "请在系统设置中允许时景访问本地网络，然后重试。": "Allow Local Network access in System Settings, then try again.",
    "服务已确认，本机没有待同步的更改。": "The server confirmed all changes.",
    "正在核对同步": "Checking sync",
    "正在核对当前资料库和已确认的记录。": "Checking the library against confirmed records.",
    "正在连接": "Connecting",
    "离线": "Offline",
    "暂未连通": "Server unavailable",
    "服务冷却中": "Retry delayed",
    "需处理冲突": "Resolve conflicts",
    "请配对正式资料库": "Pair a production library",
    "需要重新配对": "Pair again",
    "需要配对": "Pairing required",
    "资料库身份已变化": "Library identity changed",
    "资料库只读": "Read-only library",
    "服务缺少已确认历史": "Missing records on server",
    "设备钥匙串暂不可读": "Keychain unavailable",
    "设备已重启，等待时间校准。": "Device restarted. Waiting for clock calibration.",
    "设备已重启，已保留最后的计时基准，联网后校准。": "Device restarted. The saved time is safe. Reconnect to calibrate the clock.",
    "服务时间早于最后可靠锚点，已保留原计时下限。": "Server time is behind the last reliable reading. The timer kept that reading.",
    "设备时间发生变化，当前工时继续按运行基准计算。": "The device clock changed. Focus time still uses elapsed time.",
    "本机写入失败，请检查可用空间后重试。": "Could not save. Check available storage and retry.",
    "本机待传队列无法识别，已保留原件": "Cannot read the sync queue. The original file is intact.",
    "资料版本高于当前应用": "This library requires a newer app version.",
    "无法读取本机工作室，请检查存储空间与数据文件。": "Cannot open the local studio. Check storage and the data file.",
    "无法合并此场计时，可将它保留为独立历史。": "These timers cannot be merged. Keep a separate record instead.",
    "独立字段已合并": "Independent edits merged",
    "按用户选择提交新版本": "Submitted your chosen version",
    "原始输入已归档，不重复计入工时": "Original archived. Focus time was counted once.",
    "设置编辑期间两端修改了同一项": "Both devices changed the same setting.",
    "本机": "This device",
    "另一端": "Other device",
    "已被后续编辑替代": "Replaced by a later edit",
    "文件回执与本地内容不符": "File receipt does not match the local file.",
    "回执与发送版本不符": "Receipt does not match the submitted version.",
    "服务回执尚未存入本机，稍后会按原编号重试。": "Receipt not saved locally. The same operation ID will be retried.",
    "服务库少于本机已确认的历史。已暂停同步，请恢复服务备份或切换资料库。": "The server lacks confirmed records. Sync is paused. Restore a server backup or switch libraries.",
    "服务历史倒退": "Server history is out of date.",
    "资料库身份不符": "Library identity mismatch.",
    "请输入完整的服务地址。": "Enter the full server URL.",
    "远程服务需要 HTTPS；HTTP 仅用于本地开发。": "Use HTTPS for remote servers. HTTP is available only for local development.",
    "请先配对本设备": "Pair this device first.",
    "此设备授权已撤销，请重新配对。": "This device lost access. Pair it again.",
    "响应协议有误。": "Unexpected response protocol.",
    "先恢复本地损坏的数据文件。": "Restore the damaged local file first.",
    "无法保存目标工作区。": "Could not save the selected workspace.",
    "正式客户端只接入正式环境身份。": "This client requires a production library.",
    "正式资料库需要 HTTPS": "Production libraries require HTTPS.",
    "当前资料库已绑定。请单独打开目标工作区，或使用备份迁移。": "This library is already paired. Open the other workspace separately or migrate from a backup.",
    "连接目标已变化，请重新配对。": "The server changed. Pair again.",
    "服务身份校验失败，本地工作区仍保留。": "Server verification failed. Your local workspace is intact.",
    "目标缺少已确认的历史。请先迁移服务库，或取消接入本机资料，单独打开空库。": "The target is missing confirmed records. Migrate the server library or turn off local attachment to open an empty library separately.",
    "文件须在 16 MiB 以内且有内容。": "Choose a nonempty file up to 16 MiB.",
    "本机文件目录不可用。": "Local file storage is unavailable.",
    "文件编号有误。": "Invalid file ID.",
    "请配对后恢复此文件。": "Pair this device to restore the file.",
    "恢复文件来自更高版本。": "This backup requires a newer app version.",
    "恢复文件内的场次、操作或奖励关联有误。": "The backup contains invalid links between sessions, changes or rewards.",
    "此入口已失效或属于其他资料库，请重新打开对应的工作室。": "This link expired or belongs to another library. Open the corresponding studio.",
    "系统专注映射的项目已不可用，默认使用最近项目。": "The Focus project is unavailable. The most recent project is selected.",
    "系统专注映射保存失败，请检查存储空间后重试。": "Could not save the Focus mapping. Check available storage and retry.",
    "工作室资料已保存在本机。系统入口快照更新失败，请检查可用空间后重新打开工作室。": "Saved locally. The system preview could not refresh. Check available storage and reopen the studio.",
    "当前资料库没有找到这条记录，稍后可从工作室同步并重试。": "Record missing in this library. Sync in the studio and retry.",
    "无法读取这张图片，请选择可打开的成果截图。": "Cannot read this image. Choose a different screenshot.",
    "请选择 16 MiB 以内的图片。": "Choose an image up to 16 MiB.",
    "相框设置未保存，请重试。": "Could not update the frame. Retry.",
    "项目接续未保存，请重试。": "Could not save the resume point. Retry.",
    "正在读取截图…": "Reading screenshot…",
    "资料库已切换，原草稿仍保留。": "Library changed. Your original draft is safe.",
    "本机未能保存，输入仍在这里。请检查空间或复制后重试。": "Could not save. Your draft is here. Check storage or copy the text before retrying.",
    "请核对两端的值，逐项选择后保存。": "Compare the values, choose one for each setting and save.",
    "两端修改了同一项。请核对上方的值并逐项选择，草稿已保留。": "Both devices changed the same setting. Choose which version to keep. Your draft is safe.",
    "本机未能保存，预览和输入已保留，可重试。": "Save failed. The preview and draft are still available. Retry.",
    "已打开配对资料库": "Paired library opened",
    "已恢复，原文件已保留。": "Restored. The original file is intact."
]

func uiMessage(_ raw: String) -> String {
    guard uiEnglish, !raw.isEmpty else { return raw }
    if let known = messages[raw] { return known }
    for prefix in ["已存本机", "本机无记录"] where raw.hasPrefix(prefix + " · ") {
        return uiMessage(prefix) + " · " + uiMessage(String(raw.dropFirst(prefix.count + 3)))
    }
    let queue = "待同步的更改 "
    if raw.hasPrefix(queue), let end = raw.range(of: " 项。"),
       let count = Int(raw[..<end.lowerBound].dropFirst(queue.count)) {
        return uiQueue(count) + ". " + uiMessage(String(raw[end.upperBound...]))
    }
    let conflict = " 项需要核对，双方的进展都已保留。"
    if raw.hasPrefix("有 "), raw.hasSuffix(conflict), let count = Int(raw.dropFirst(2).dropLast(conflict.count)) {
        return (count == 1 ? "1 conflict" : "\(count) conflicts") + " to review. Both versions are safe."
    }
    for (prefix, label) in [
        ("设备钥匙串暂不可读", "Keychain unavailable"),
        ("设备凭据保存失败", "Could not save credentials"),
        ("设备钥匙串未能移除旧授权", "Could not remove the old Keychain credential"),
        ("服务身份握手失败", "Server identity check failed"),
        ("配对码无效、已使用或已过期", "Pairing code invalid, used or expired"),
        ("文件尚未取回或校验失败", "File download or verification failed"),
        ("本机输入已保留。请在同步设置查看冲突", "Your edits are safe. Review conflicts in Sync settings")
    ] where raw.hasPrefix(prefix + "（") {
        if let end = raw.lastIndex(of: "）") {
            return label + " (" + String(raw[..<end].dropFirst(prefix.count + 1)) + ")"
        }
    }
    let photo = "相片保存失败，可重试："
    if raw.hasPrefix(photo) { return "Could not save the photo. Retry. " + uiMessage(String(raw.dropFirst(photo.count))) }
    let revoked = "设备授权已撤销。旧授权未从钥匙串移除："
    if raw.hasPrefix(revoked) {
        let extra = raw.hasSuffix(" 本机撤销记录也未能保存。") ? " The local revocation record could not be saved." : ""
        return "Access revoked. " + uiMessage(String(raw.dropFirst(revoked.count))) + extra
    }
    let focus = "系统专注预选了「"
    let suffix = "」，当前场次照常进行。"
    if raw.hasPrefix(focus), raw.hasSuffix(suffix) {
        return "Focus selected “" + String(raw.dropFirst(focus.count).dropLast(suffix.count)) + "”. The current session continues."
    }
    let project = "系统专注默认项目 · "
    if raw.hasPrefix(project) { return "Focus project · " + String(raw.dropFirst(project.count)) }
    return raw
}

// Only parse the fixed field and choice vocabulary written by PreferenceDraft.
func uiDecision(_ raw: String) -> String {
    guard uiEnglish else { return raw }
    return raw.components(separatedBy: "；").map { part in
        let fields = part.components(separatedBy: " · ")
        guard fields.count == 2, let key = PreferenceField.allCases.first(where: { $0.title == fields[0] })
        else { return uiMessage(part) }
        return key.uiTitle + " · " + uiMessage(fields[1])
    }.joined(separator: " · ")
}
