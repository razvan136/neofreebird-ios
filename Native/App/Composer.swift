import PhotosUI
import SwiftUI

struct Composer: View {
    @State var draft: Draft
    @Environment(Store.self) private var store
    @Environment(Preferences.self) private var prefs
    @Environment(\.dismiss) private var dismiss
    @State private var selection: [PhotosPickerItem] = []
    @State private var confirm = false
    @State private var discard = false
    @State private var importing = false
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Avatar(person: store.library.me, size: 40)
                        VStack(alignment: .leading) {
                            Byline(person: store.library.me)
                            Text(store.sample ? "Only on this device" : store.library.me.handle)
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    if let id = draft.reply, let original = store.library.posts[id] {
                        Text("Replying to \(original.author.handle)").foregroundStyle(.tint)
                    }
                    TextField(
                        draft.reply == nil ? "What’s happening?" : "Write a reply", text: $draft.text,
                        axis: .vertical
                    )
                    .font(.title3).lineLimit(4...).focused($focused)
                    if let id = draft.quote, let original = store.library.posts[id] { Quote(post: original) }
                    HStack {
                        ForEach(draft.photos.indices, id: \.self) { i in
                            if let image = UIImage(data: draft.photos[i]) {
                                Image(uiImage: image).resizable().scaledToFill().frame(width: 72, height: 82)
                                    .clipped()
                                    .clipShape(.rect(cornerRadius: 12))
                                    .overlay(alignment: .topTrailing) {
                                        Button("Remove Photo", systemImage: "xmark.circle.fill") {
                                            draft.photos.remove(at: i)
                                        }
                                        .labelStyle(.iconOnly).foregroundStyle(.white, .black.opacity(0.6))
                                        .padding(5)
                                    }
                            }
                        }
                    }
                }.padding()
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(draft.reply == nil ? prefs.term("New Post") : "Reply")
            .navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled(draft.canSend || !draft.text.isEmpty || importing)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") {
                        if draft.text.isEmpty && draft.photos.isEmpty { dismiss() } else { discard = true }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(draft.reply == nil ? prefs.term("Post") : "Reply") {
                        if prefs.enabled("tweet_confirm") { confirm = true } else { store.enqueue(draft) }
                    }.buttonStyle(.glassProminent).disabled(!draft.canSend || importing)
                }
            }
            .safeAreaInset(edge: .bottom) {
                HStack {
                    PhotosPicker(
                        selection: $selection, maxSelectionCount: max(1, 4 - draft.photos.count), matching: .images
                    ) {
                        Label("Add Photos", systemImage: "photo.on.rectangle")
                    }
                    .labelStyle(.iconOnly).buttonStyle(.glass).controlSize(.large)
                    .disabled(importing || draft.photos.count >= 4)
                    Spacer()
                    if importing {
                        ProgressView()
                    } else {
                        Text("\(280 - draft.text.count)").monospacedDigit()
                            .foregroundStyle(draft.text.count > 280 ? Color.red : .secondary)
                            .accessibilityLabel("\(280 - draft.text.count) characters left")
                    }
                }.padding(.horizontal).padding(.vertical, 6)
            }
            .confirmationDialog(prefs.term("Send this post?"), isPresented: $confirm, titleVisibility: .visible) {
                Button("Send") { store.enqueue(draft) }
            }
            .confirmationDialog("Discard draft?", isPresented: $discard, titleVisibility: .visible) {
                Button("Discard", role: .destructive) { dismiss() }
            }
            .task { focused = true }
            .onChange(of: selection) { _, items in
                guard !items.isEmpty else { return }
                importing = true
                Task {
                    defer {
                        importing = false
                        selection = []
                    }
                    for item in items.prefix(4 - draft.photos.count) {
                        do {
                            guard let data = try await item.loadTransferable(type: Data.self),
                                let jpeg = await Self.thumbnail(data), jpeg.count <= 5_000_000
                            else {
                                throw ClientError("Choose a smaller photo.")
                            }
                            draft.photos.append(jpeg)
                        } catch { store.report(error) }
                    }
                }
            }
        }
    }

    @concurrent private static func thumbnail(_ data: Data) async -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
            let image = CGImageSourceCreateThumbnailAtIndex(
                source, 0,
                [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 2048,
                ] as CFDictionary)
        else { return nil }
        return UIImage(cgImage: image).jpegData(compressionQuality: 0.88)
    }
}
