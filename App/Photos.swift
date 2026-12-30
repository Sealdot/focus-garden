import SwiftUI
import ImageIO
import UniformTypeIdentifiers

enum ImageFileError: LocalizedError {
    case invalid, tooLarge
    var errorDescription: String? {
        switch self {
        case .invalid: return "无法读取这张图片，请选择可打开的成果截图。"
        case .tooLarge: return "请选择 16 MiB 以内的图片。"
        }
    }
}

enum PhotoFile {
    static func thumbnail(_ source: CGImageSource, size: Int) -> CGImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: size,
            kCGImageSourceCreateThumbnailWithTransform: true
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
    static func readOriginal(_ url: URL) throws -> Data {
        let scope = url.startAccessingSecurityScopedResource()
        defer { if scope { url.stopAccessingSecurityScopedResource() } }
        let limit = 16 * 1024 * 1024
        if let bytes = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, bytes > limit { throw ImageFileError.tooLarge }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        guard let data = try file.read(upToCount: limit + 1), data.count <= limit else { throw ImageFileError.tooLarge }
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              thumbnail(src, size: 64) != nil else { throw ImageFileError.invalid }
        return data
    }
}

#if os(iOS)
/// Browsing records should never request remote files or put a retry button inside a row button.
/// Opening the full photo still offers download and retry through MediaPhoto.
struct PhoneSceneThumbnail: View {
    @EnvironmentObject private var studio: Studio
    let hash: String
    @State private var picture: CGImage?

    nonisolated private static func read(_ url: URL, hash: String) async -> CGImage? {
        guard !Task.isCancelled, let bytes = try? Data(contentsOf: url), digest(bytes) == hash,
              let source = CGImageSourceCreateWithData(bytes as CFData, nil) else { return nil }
        return PhotoFile.thumbnail(source, size: 240)
    }

    var body: some View {
        let url = studio.fileURL(for: hash)
        Group {
            if let picture {
                Image(decorative: picture, scale: 1).resizable().interpolation(.none).scaledToFit()
            } else {
                Image(systemName: "photo").foregroundStyle(Color.moss)
                    .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.gardenSoft)
            }
        }.task(id: url) {
            picture = nil
            guard let url else { return }
            let thumbnail = await Self.read(url, hash: hash)
            if !Task.isCancelled { picture = thumbnail }
        }
    }
}
#endif

struct MediaPhoto: View {
    @EnvironmentObject private var studio: Studio
    @ObservedObject var language = AppLanguage.shared
    let hash: String
    var small = false
    var maxPixelSize = 960
    var openPhoto: (() -> Void)?
    @State private var picture: CGImage?
    @State private var failure: String?
    @State private var attempt = 0
    var body: some View {
        Group {
            if let picture {
                let image = Image(decorative: picture, scale: 1).resizable().interpolation(.none).scaledToFit()
                if let openPhoto {
                    Button(action: openPhoto) { image }
                        .buttonStyle(.plain).accessibilityLabel("查看房间相片")
                        .accessibilityIdentifier("album.photo")
                } else {
                    image.accessibilityLabel(tr("相片，可查看", "View photo"))
                }
            } else if let failure {
                VStack(spacing: GardenSpace.label) {
                    Text(tr("相片需要恢复", "Photo unavailable")).font(.gardenMeta.weight(.semibold))
                    if !small { Text(uiMessage(failure)).font(.gardenMeta) }
                    Button(tr("重新读取", "Retry")) { attempt += 1 }.font(.gardenMeta)
                }.padding(GardenSpace.related).frame(maxWidth: .infinity)
            } else {
                ProgressView(tr("读取相片", "Loading photo")).font(.gardenMeta).frame(maxWidth: .infinity).padding(GardenSpace.related)
            }
        }
        .environment(\.locale, language.locale)
        .task(id: "\(studio.systemLibraryID)/\(hash)/\(attempt)") {
            picture = nil
            failure = nil
            do {
                let url = try await studio.fetchFile(hash)
                try Task.checkCancellation()
                guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
                      let image = PhotoFile.thumbnail(src, size: small ? 240 : maxPixelSize) else { throw ImageFileError.invalid }
                picture = image
            } catch {
                if !Task.isCancelled { failure = error.localizedDescription }
            }
        }
    }
}

struct RecordPhoto {
    let scene: Bool
    let hash: String
    var title: String {
        #if os(iOS)
        return scene ? "房间相片" : "成果截图"
        #else
        return scene ? tr("场景相片", "Scene photo") : tr("成果截图", "Screenshot")
        #endif
    }
}

struct RecordPhotoViewer: View {
    let photo: RecordPhoto
    let task: String
    let backTitle: String
    var session: FocusSession? = nil
    let back: () -> Void
    @EnvironmentObject private var studio: Studio

    var body: some View {
        #if os(iOS)
        if photo.scene, let session {
            FormPanel(title: photo.title, onClose: back) {
                let date = Date(timeIntervalSince1970: session.ended ?? session.started)
                let timestamp = date.formatted(.dateTime.month().day().hour().minute().locale(AppLanguage.shared.locale))
                let project = session.scene?.projectName ?? studio.projects.first { $0.id == session.projectID }?.name
                let details = [timestamp, project, uiDuration(session.invested)].compactMap { $0 }.joined(separator: " · ")
                VStack(alignment: .leading, spacing: GardenSpace.group) {
                    MediaPhoto(hash: photo.hash, maxPixelSize: 2400)
                        .id(photo.hash).frame(maxWidth: .infinity, minHeight: 84)
                        .clipShape(RoundedRectangle(cornerRadius: GardenRadius.control))
                    Text(details).font(.gardenDetail.weight(.medium)).foregroundStyle(Color.muted)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("photo.details")
                    if !task.isEmpty { Text(task).font(.gardenSection) }
                }
                .padding(GardenSpace.group)
                .background(Color.gardenCard, in: RoundedRectangle(cornerRadius: GardenRadius.card))
                .overlay(RoundedRectangle(cornerRadius: GardenRadius.card).stroke(Color.rule))
            }
        } else {
            originalViewer
        }
        #else
        originalViewer
        #endif
    }

    private var originalViewer: some View {
        VStack(alignment: .leading, spacing: GardenSpace.group) {
            Button(action: back) { Label(backTitle, systemImage: "chevron.backward") }
            Heading(title: photo.title)
            if !task.isEmpty { Text(task).font(.gardenDetail).foregroundStyle(Color.muted) }
            MediaPhoto(hash: photo.hash, maxPixelSize: 2400)
                .id(photo.hash)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(GardenSpace.page).background(Color.paper).foregroundStyle(Color.ink)
        #if os(macOS)
        .frame(minWidth: 390, idealWidth: 560, minHeight: 420, idealHeight: 540)
        #endif
    }
}

struct AlbumView: View {
    @EnvironmentObject private var studio: Studio
    @ObservedObject var language = AppLanguage.shared
    let projectID: String
    var focus: (() -> Void)? = nil
    @State private var detail: FocusSession?
    #if os(iOS)
    @State private var openedPhoto: FocusSession?
    #endif
    var body: some View {
        FormPanel(title: tr("项目相册", "Project album")) {
            if let project = studio.projects.first(where: { $0.id == projectID }) {
                let photos = studio.photos(for: project)
                if photos.isEmpty {
                    Text(tr("完成一场达到目标时长的专注，第一张相片就会留在这里。", "Finish a full focus session to save your first scene photo.")).foregroundStyle(Color.muted)
                    if let focus {
                        Button(tr("回到专注", "Back to focus"), action: focus)
                            .buttonStyle(ActionStyle()).accessibilityIdentifier("album.focus")
                    }
                }
                LazyVStack(alignment: .leading, spacing: GardenSpace.section) {
                    ForEach(photos) { session in
                        VStack(alignment: .leading, spacing: GardenSpace.related) {
                            if let hash = session.scenePhoto {
                                #if os(iOS)
                                MediaPhoto(hash: hash, openPhoto: { openedPhoto = session })
                                    .frame(maxHeight: 190).clipShape(RoundedRectangle(cornerRadius: GardenRadius.small))
                                #else
                                MediaPhoto(hash: hash).frame(maxHeight: 190).clipShape(RoundedRectangle(cornerRadius: GardenRadius.small))
                                    .onTapGesture { detail = session }
                                #endif
                            } else { Label(tr("历史记录未保存场景画面", "No scene saved for this session"), systemImage: "calendar").font(.gardenMeta) }
                            HStack {
                                Text(session.scene?.projectName ?? project.name).font(.gardenSection)
                                Spacer()
                                Text(Date(timeIntervalSince1970: session.ended ?? session.started), format: .dateTime.month().day().hour().minute())
                                    .font(.gardenMeta)
                            }
                            Text(session.note.isEmpty ? (session.task.isEmpty ? tr("自由专注", "Free focus") : session.task) : session.note)
                                .font(.gardenDetail).lineLimit(3)
                            Button(tr("查看记录", "View record")) { detail = session }.buttonStyle(ActionStyle(secondary: true, compact: true))
                            Separator()
                        }
                    }
                }
            }
        }.environment(\.locale, language.locale).sheet(item: $detail) { RecordForm(id: $0.id) }
        #if os(iOS)
        .sheet(item: $openedPhoto) { session in
            if let hash = session.scenePhoto {
                RecordPhotoViewer(photo: RecordPhoto(scene: true, hash: hash), task: session.task,
                                  backTitle: "返回项目相册", session: session) { openedPhoto = nil }
            }
        }
        #endif
    }
}
