import SwiftUI
#if os(iOS)
import UIKit
#endif

struct NearbyPanel: View {
    @EnvironmentObject private var studio: Studio
    @Environment(\.scenePhase) private var scenePhase
    @State private var digits = ""
    @State private var editing = false
    @State private var confirmRemoval = false
    @State private var approvedSpace: String?
    @State private var originalCount: Int?
    @Environment(\.openURL) private var openURL
    @FocusState private var entering: Bool

    let connected: Bool
    let live: Bool
    private var device: String { studio.nearby.host ? "iPhone" : "Mac" }

    var body: some View {
        VStack(alignment: .leading, spacing: GardenSpace.group) {
            if connected {
                connection
            } else {
                invitation
            }
            if case .failed(let reason) = studio.nearbyPhase {
                if !connected {
                    Label(uiMessage(reason), systemImage: "exclamationmark.circle")
                        .font(.gardenDetail).foregroundStyle(Color.terra).fixedSize(horizontal: false, vertical: true)
                }
                #if os(iOS)
                if reason.contains("本地网络") { openSettings }
                #endif
            }
        }
        .padding(GardenSpace.section)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.75), in: RoundedRectangle(cornerRadius: GardenRadius.card))
        .overlay(RoundedRectangle(cornerRadius: GardenRadius.card).stroke(Color.rule))
        .onDisappear { studio.nearby.cancelInvitation() }
        .task(id: studio.data.nearby?.id) {
            guard connected, !studio.nearby.host else { originalCount = nil; return }
            originalCount = studio.originalPhoneLibrary()?.snapshot.sessions.filter { !$0.active }.count
        }
        .onChange(of: connected) { _, value in
            digits = ""
            approvedSpace = nil
            editing = false
            entering = false
        }
        .onChange(of: scenePhase) { _, value in
            if value == .background { digits = "" }
        }
        .confirmationDialog(tr("解除与这台设备的连接？", "Disconnect this device?"),
                            isPresented: $confirmRemoval, titleVisibility: .visible) {
            Button(tr("解除连接", "Disconnect"), role: .destructive) { studio.nearby.forget() }
            Button(tr("取消", "Cancel"), role: .cancel) {}
        } message: {
            Text(tr("停止自动重连，两端已保存的记录会保留。再次连接时需重新输入匹配码。", "Saved records stay on both devices. Pair again on both devices to reconnect."))
        }
    }

    @ViewBuilder private var connection: some View {
        Label(live ? tr("已连接 ", "Connected to ") + device : tr("等待连接 ", "Paired · Waiting for ") + device,
              systemImage: live ? "checkmark.circle.fill" : "wifi")
            .font(.gardenSection).foregroundStyle(Color.moss)
        Text(live ? tr("项目、专注记录、手记和附件通过本地网络同步。", "Projects, sessions, notes and attachments sync on your local network.")
                  : tr("先存在本机。两端连到同一网络并打开时景后会自动重连。", "Changes stay on this device. Open both apps on the same network to reconnect."))
            .font(.gardenDetail).fixedSize(horizontal: false, vertical: true)
        if let originalCount {
            Label("手机资料库 · \(originalCount) 场专注", systemImage: "archivebox")
                .font(.gardenDetail.weight(.semibold))
            Text("原有记录单独保留。要查看它们，请先解除连接，再在本页选择「切回 本机资料」。")
                .font(.gardenDetail).fixedSize(horizontal: false, vertical: true)
        }
        if !live {
            Button { studio.nearby.stop(); studio.nearby.resume() } label: {
                Text(tr("重新连接", "Reconnect")).frame(minHeight: 44)
            }
        }
        Button(role: .destructive) { confirmRemoval = true } label: {
            Text(tr("解除连接", "Disconnect")).frame(minHeight: 44)
        }.accessibilityIdentifier("nearby.forget")
    }

    @ViewBuilder private var invitation: some View {
        Label(studio.nearby.host ? tr("连接 iPhone", "Connect iPhone") : tr("连接 Mac", "Connect Mac"),
              systemImage: studio.nearby.host ? "iphone" : "laptopcomputer")
            .font(.gardenSection).foregroundStyle(Color.moss)
        if studio.nearby.host {
            if case .inviting(let code) = studio.nearbyPhase {
                Text(tr("在同一 Wi-Fi 下，打开 iPhone 上的时景，点「连接 Mac」并输入下面的数字。", "On the same Wi-Fi, open Focus Garden on your iPhone, tap Connect Mac and enter this code."))
                    .fixedSize(horizontal: false, vertical: true)
                Text(verbatim: String(code.prefix(3)) + " " + String(code.suffix(3)))
                    .font(.gardenCodeDisplay).monospacedDigit()
                    .tracking(3).foregroundStyle(Color.moss).privacySensitive()
                    .frame(maxWidth: .infinity).accessibilityIdentifier("nearby.code")
                Text(tr("2 分钟内有效。仅告诉你信任的人，匹配后可读写这台 Mac 的时景资料。", "Valid for 2 minutes. Only share with a trusted device. Pairing grants read and write access to this library."))
                    .font(.gardenMeta).foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button(tr("自定义匹配码", "Choose a code")) {
                        studio.nearby.cancelInvitation()
                        digits = ""; editing = true; entering = true
                    }
                    Spacer()
                    Button(tr("取消", "Cancel")) { studio.nearby.cancelInvitation() }
                }
            } else if editing {
                Text(tr("自定义六位数字，只用一次。请勿使用锁屏密码。", "Choose six digits for this pairing only. Don’t use your device passcode."))
                    .font(.gardenDetail)
                codeField
                Button(tr("改用随机码", "Use a random code")) { editing = false; randomCode() }
            } else {
                Button(tr("生成匹配码", "Create pairing code")) { randomCode() }
                    .buttonStyle(ActionStyle()).accessibilityIdentifier("nearby.invite")
            }
        } else {
            Text(tr("两台设备连上同一 Wi-Fi。在 Mac 菜单栏点爪印 → 更多 → 连接 iPhone。若未显示 6 位匹配码，点「生成匹配码」。",
                    "Connect both devices to the same Wi-Fi. In the Mac menu bar, choose Paw → More → Connect iPhone. If no six-digit code appears, click Create pairing code."))
                .font(.gardenDetail).fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("nearby.instructions")
            if studio.active != nil && studio.data.nearbyLibrary == nil {
                Text("请先结束手机上的专注，再连接 Mac。")
            } else if studio.hasLocalWork && approvedSpace != studio.systemLibraryID {
                Text("当前资料库有 \(studio.records.count) 场专注。连接后会打开 Mac 资料库。手机上的记录单独保留，不会自动合并。")
                    .font(.gardenDetail).fixedSize(horizontal: false, vertical: true)
                Text("解除连接后，可从本页切回手机资料库。")
                    .font(.gardenMeta).foregroundStyle(Color.muted)
                Button("了解并输入匹配码") {
                    approvedSpace = studio.systemLibraryID
                    entering = true
                }.buttonStyle(ActionStyle()).accessibilityIdentifier("nearby.continue")
            } else if [.searching, .searchHelp, .connecting].contains(studio.nearbyPhase) {
                HStack {
                    ProgressView().controlSize(.small)
                    Text(studio.nearbyPhase == .connecting ? "正在连接…" : "正在查找同一网络的 Mac…")
                    Spacer()
                    Button("取消") { studio.nearby.cancelInvitation(); digits = "" }
                        .frame(minHeight: 44)
                }
                if studio.nearbyPhase == .searchHelp {
                    Text("还没找到 Mac，请检查以下三处。").font(.gardenSection)
                    Text("1. Mac 是否仍在显示匹配码？\n2. 两端是否连上同一 Wi-Fi，并且没有使用访客网络？\n3. 两端是否已允许时景访问本地网络？")
                        .font(.gardenDetail).fixedSize(horizontal: false, vertical: true)
                    #if os(iOS)
                    openSettings
                    #endif
                } else {
                    Text("请保持 Mac 的匹配码页面打开，并允许两端访问本地网络。").font(.gardenMeta)
                }
            } else {
                Text("连接后将同步 Mac 的项目、专注记录、手记和相片。")
                    .font(.gardenMeta).foregroundStyle(Color.muted)
                codeField
            }
        }
    }

    #if os(iOS)
    private var openSettings: some View {
        Button {
            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
        } label: {
            Label("打开系统设置", systemImage: "gear").frame(minHeight: 44)
        }
    }
    #endif

    private var codeField: some View {
        GardenTextField(tr("六位匹配码", "Six-digit code"), text: $digits)
            .focused($entering)
            #if os(iOS)
            .keyboardType(.numberPad)
            #endif
            .font(.gardenCode)
            .gardenField().privacySensitive()
            .accessibilityIdentifier("nearby.entry")
            .onChange(of: digits) { _, text in
                let clean = String(text.filter { $0.isASCII && $0.isNumber }.prefix(6))
                if text != clean { digits = clean; return }
                if NearbySecurity.isCode(clean) {
                    digits = ""; editing = false; entering = false
                    studio.nearby.begin(clean)
                }
            }
    }

    private func randomCode() {
        studio.nearby.begin(String(format: "%06d", Int.random(in: 0...999999)))
    }
}
