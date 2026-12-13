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

struct MediaPhoto: View {
    @EnvironmentObject private var studio: Studio
    @ObservedObject var language = AppLanguage.shared
    let hash: String
    var small = false
    var maxPixelSize = 960
    @State private var picture: CGImage?
    @State private var failure: String?
    @State private var attempt = 0
    var body: some View {
        Group {
            if let picture {
                Image(decorative: picture, scale: 1).resizable().interpolation(.none).scaledToFit()
                    .accessibilityLabel(tr("相片，可查看", "View photo"))
            } else if let failure {
                VStack(spacing: 5) {
                    Text(tr("相片需要恢复", "Photo unavailable")).font(.caption.weight(.semibold))
                    if !small { Text(uiMessage(failure)).font(.caption) }
                    Button(tr("重新读取", "Retry")) { attempt += 1 }.font(.caption)
                }.padding(8).frame(maxWidth: .infinity)
            } else {
                ProgressView(tr("读取相片", "Loading photo")).font(.caption).frame(maxWidth: .infinity).padding(8)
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
    var title: String { scene ? tr("场景相片", "Scene photo") : tr("成果截图", "Screenshot") }
}

struct RecordPhotoViewer: View {
    let photo: RecordPhoto
    let task: String
    let backTitle: String
    let back: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button(action: back) { Label(backTitle, systemImage: "chevron.backward") }
            Heading(title: photo.title)
            if !task.isEmpty { Text(task).font(.callout).foregroundStyle(Color.muted) }
            MediaPhoto(hash: photo.hash, maxPixelSize: 2400)
                .id(photo.hash)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(20).background(Color.paper).foregroundStyle(Color.ink)
        #if os(macOS)
        .frame(minWidth: 390, idealWidth: 560, minHeight: 420, idealHeight: 540)
        #endif
    }
}

struct AlbumView: View {
    @EnvironmentObject private var studio: Studio
    @ObservedObject var language = AppLanguage.shared
    let projectID: String
    @State private var detail: FocusSession?
    var body: some View {
        FormPanel(title: tr("项目相册", "Project album")) {
            if let project = studio.projects.first(where: { $0.id == projectID }) {
                let photos = studio.photos(for: project)
                if photos.isEmpty {
                    Text(tr("完成一场达到目标时长的专注，第一张相片就会留在这里。", "Finish a full focus session to save your first scene photo.")).foregroundStyle(Color.muted)
                }
                LazyVStack(alignment: .leading, spacing: 18) {
                    ForEach(photos) { session in
                        VStack(alignment: .leading, spacing: 7) {
                            if let hash = session.scenePhoto {
                                MediaPhoto(hash: hash).frame(maxHeight: 190).clipShape(RoundedRectangle(cornerRadius: 8))
                                    .onTapGesture { detail = session }
                            } else { Label(tr("历史记录未保存场景画面", "No scene saved for this session"), systemImage: "calendar").font(.caption) }
                            HStack {
                                Text(session.scene?.projectName ?? project.name).font(.headline)
                                Spacer()
                                Text(Date(timeIntervalSince1970: session.ended ?? session.started), format: .dateTime.month().day().hour().minute())
                                    .font(.caption)
                            }
                            Text(session.note.isEmpty ? (session.task.isEmpty ? tr("自由专注", "Free focus") : session.task) : session.note)
                                .font(.callout).lineLimit(3)
                            Button(tr("查看记录", "View record")) { detail = session }.buttonStyle(.bordered)
                            Separator()
                        }
                    }
                }
            }
        }.environment(\.locale, language.locale).sheet(item: $detail) { RecordForm(id: $0.id) }
    }
}
