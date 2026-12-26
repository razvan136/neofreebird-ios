import AVKit
import Photos
import SwiftUI

struct Activity: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

struct ImageExport: Identifiable {
    let id = UUID()
    let image: UIImage
}

struct MediaStrip: View {
    let items: [Attachment]
    let like: () -> Void
    @State private var selection: Attachment?
    @Environment(Preferences.self) private var prefs

    var body: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: items.count > 1 ? 2 : 1)
        LazyVGrid(columns: columns, spacing: 2) {
            ForEach(items) { item in
                Color.clear.aspectRatio(
                    items.count > 1 || prefs.enabled("force_tweet_full_frame") ? 1 : 1.62, contentMode: .fit
                )
                .overlay { MediaImage(item: item, fit: false) }
                .clipped()
                .overlay {
                    if item.movie != nil {
                        Image(systemName: "play.fill").foregroundStyle(.white).padding().background(
                            .black.opacity(0.5), in: .circle)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture(count: 2) {
                    if prefs.enabled("disable_double_tap_like") { selection = item } else { like() }
                }
                .onTapGesture { selection = item }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(item.alt ?? (item.movie == nil ? "View Photo" : "Play Video"))
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { selection = item }
            }
        }
        .clipShape(.rect(cornerRadius: 21))
        .overlay { RoundedRectangle(cornerRadius: 21).strokeBorder(.primary.opacity(0.09), lineWidth: 0.7) }
        .fullScreenCover(item: $selection) { item in Viewer(items: items, item: item) }
    }
}

private struct MediaImage: View {
    let item: Attachment
    let fit: Bool
    var body: some View {
        if let image = item.localImage {
            imageView(Image(uiImage: image))
        } else {
            AsyncImage(url: item.image) { phase in
                switch phase {
                case .success(let image): imageView(image)
                case .failure: Image(systemName: "photo.badge.exclamationmark").foregroundStyle(.secondary)
                default: Color.secondary.opacity(0.12).overlay { ProgressView() }
                }
            }
        }
    }
    func imageView(_ image: Image) -> some View {
        image.resizable().aspectRatio(contentMode: fit ? .fit : .fill)
    }
}

extension Attachment {
    fileprivate var localImage: UIImage? {
        if let bundled { return UIImage(named: bundled) }
        if let jpeg { return UIImage(data: jpeg) }
        return nil
    }
}

private struct Player: View {
    @State private var player: AVPlayer
    init(url: URL) { _player = State(initialValue: AVPlayer(url: url)) }
    var body: some View {
        VideoPlayer(player: player).onAppear { player.play() }.onDisappear { player.pause() }
    }
}

private struct Viewer: View {
    let items: [Attachment]
    @State var item: Attachment
    @State private var scale: CGFloat = 1
    @GestureState private var pinch: CGFloat = 1
    @Environment(\.dismiss) private var dismiss
    @Environment(Preferences.self) private var prefs
    @State private var busy = false
    @State private var notice: String?
    @State private var file: ExportFile?

    struct ExportFile: Identifiable {
        let url: URL
        var id: URL { url }
    }

    var body: some View {
        NavigationStack {
            TabView(selection: $item) {
                ForEach(items) { current in
                    Group {
                        if let url = current.movie, current == item {
                            Player(url: url)
                        } else {
                            MediaImage(item: current, fit: true)
                                .scaleEffect(scale * pinch)
                                .gesture(
                                    MagnifyGesture()
                                        .updating($pinch) { value, state, _ in state = value.magnification }
                                        .onEnded { scale = min(max(scale * $0.magnification, 1), 4) }
                                )
                                .onTapGesture(count: 2) { scale = scale > 1 ? 1 : 2 }
                        }
                    }.tag(current)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: items.count > 1 ? .always : .never))
            .background(Color.black.ignoresSafeArea())
            .onChange(of: item) { scale = 1 }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                }
                if prefs.enabled("download_videos") {
                    ToolbarItem(placement: .primaryAction) {
                        if busy {
                            ProgressView()
                        } else {
                            Button(
                                prefs.enabled("direct_save") ? "Save to Photos" : "Share Media",
                                systemImage: prefs.enabled("direct_save")
                                    ? "square.and.arrow.down" : "square.and.arrow.up"
                            ) {
                                Task { await export(item) }
                            }
                        }
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
        .alert(notice ?? "", isPresented: .init(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
            Button("OK", role: .cancel) { notice = nil }
        }
        .sheet(item: $file) { value in
            Activity(items: [value.url]).onDisappear { try? FileManager.default.removeItem(at: value.url) }
        }
    }

    private func export(_ item: Attachment) async {
        busy = true
        defer { busy = false }
        let video = item.movie != nil
        let url = URL.temporaryDirectory.appending(component: UUID().uuidString).appendingPathExtension(
            video ? "mp4" : "jpg")
        defer { if file?.url != url { try? FileManager.default.removeItem(at: url) } }
        do {
            if let remote = item.movie ?? item.image {
                let (temp, response) = try await URLSession.shared.download(from: remote)
                guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                    throw ClientError("Media unavailable.")
                }
                try FileManager.default.moveItem(at: temp, to: url)
            } else if let data = item.jpeg ?? item.localImage?.jpegData(compressionQuality: 1) {
                try data.write(to: url)
            } else {
                throw ClientError("Media unavailable.")
            }
            guard prefs.enabled("direct_save") else {
                file = ExportFile(url: url)
                return
            }
            guard await PHPhotoLibrary.requestAuthorization(for: .addOnly) == .authorized else {
                throw ClientError("Allow NeoFreeBird to add to Photos in Settings.")
            }
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetCreationRequest.forAsset().addResource(
                    with: video ? .video : .photo, fileURL: url, options: nil)
            }
            notice = "Saved to Photos"
        } catch { notice = error.localizedDescription }
    }
}
