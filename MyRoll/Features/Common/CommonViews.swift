import SwiftUI
import UIKit

/// What the full-screen viewer should show.
struct ViewerRequest: Identifiable {
    let id = UUID()
    let items: [MediaItem]
    let startID: String?
    /// The album the items came from. Moving an item removes it from this album (if editable).
    var sourceAlbum: MediaAlbum? = nil
    /// Sort tab remembers the last item for "Continue sorting".
    var rememberPosition = false
}

extension View {
    /// Presents `MediaViewer` full screen and passes the shared environment along.
    func mediaViewer(_ request: Binding<ViewerRequest?>) -> some View {
        modifier(MediaViewerPresenter(request: request))
    }
}

private struct MediaViewerPresenter: ViewModifier {
    @Binding var request: ViewerRequest?
    @Environment(PhotoLibrary.self) private var library
    @Environment(AppRouter.self) private var router

    func body(content: Content) -> some View {
        content.fullScreenCover(item: $request) { request in
            MediaViewer(request: request)
                .environment(library)
                .environment(router)
                .preferredColorScheme(.dark)
                .tint(Palette.lime)
        }
    }
}

/// Square-cell grid of media. Android equivalent: `MediaGrid`.
struct MediaGrid: View {
    let items: [MediaItem]
    var columns = 3
    var selected: Set<String> = []
    let onOpen: (MediaItem) -> Void

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: columns), spacing: 2) {
            ForEach(items) { item in
                MediaThumbnail(item: item, isSelected: selected.contains(item.id))
                    .onTapGesture { onOpen(item) }
            }
        }
    }
}

/// A pushed screen showing a grid of media that opens the viewer.
struct MediaGridScreen: View {
    let title: String
    var subtitle: String? = nil
    let items: [MediaItem]
    var sourceAlbum: MediaAlbum? = nil

    @State private var viewer: ViewerRequest?

    var body: some View {
        ScrollView {
            if let subtitle {
                Text(subtitle)
                    .font(.footnote)
                    .foregroundStyle(Palette.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
            }
            if items.isEmpty {
                EmptyState(icon: "photo", title: "Nothing here yet", message: "Photos and videos you add will show up here.")
                    .padding(.top, 80)
            } else {
                MediaGrid(items: items) { item in
                    viewer = ViewerRequest(items: items, startID: item.id, sourceAlbum: sourceAlbum)
                }
            }
        }
        .background(Palette.ink)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .mediaViewer($viewer)
    }
}

struct EmptyState: View {
    let icon: String
    let title: String
    let message: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 28))
                .foregroundStyle(Palette.lime)
                .frame(width: 66, height: 66)
                .background(Palette.panelRaised, in: Circle())
            Text(title).font(.system(size: 20, weight: .semibold))
            Text(message)
                .font(.system(size: 13))
                .foregroundStyle(Palette.muted)
                .multilineTextAlignment(.center)
            if let actionTitle, let action {
                Button(actionTitle, action: action).foregroundStyle(Palette.lime)
            }
        }
        .padding(.horizontal, 30)
        .frame(maxWidth: .infinity)
    }
}

struct ShareItem: Identifiable {
    let id = UUID()
    let url: URL
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

/// Short message at the bottom of the screen, optionally with Undo.
struct Toast: Identifiable {
    let id = UUID()
    let message: String
    var undo: (() -> Void)? = nil
}

struct ToastView: View {
    let toast: Toast
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            Text(toast.message).font(.system(size: 14, weight: .medium)).lineLimit(2)
            Spacer(minLength: 0)
            if let undo = toast.undo {
                Button("Undo") {
                    undo()
                    onDismiss()
                }
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Palette.lime)
            }
        }
        .foregroundStyle(Palette.softWhite)
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .background(Palette.panelRaised, in: RoundedRectangle(cornerRadius: 16))
        .padding(.horizontal, 16)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

/// Alert for naming a new album. Shared by the album picker and the Albums tab.
struct CreateAlbumAlert: ViewModifier {
    @Binding var isPresented: Bool
    let onCreated: (MediaAlbum) -> Void

    @Environment(PhotoLibrary.self) private var library
    @State private var name = ""
    @State private var errorMessage: String?

    func body(content: Content) -> some View {
        content
            .alert("Create album", isPresented: $isPresented) {
                TextField("Album name", text: $name)
                Button("Cancel", role: .cancel) { name = "" }
                Button("Create") { create() }
            } message: {
                Text("The album is added to your iPhone's Photos app.")
            }
            .alert(
                "Couldn't create album",
                isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
    }

    private func create() {
        let newName = name
        name = ""
        Task {
            do {
                if let album = try await library.createAlbum(named: newName) { onCreated(album) }
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

extension View {
    func createAlbumAlert(isPresented: Binding<Bool>, onCreated: @escaping (MediaAlbum) -> Void) -> some View {
        modifier(CreateAlbumAlert(isPresented: isPresented, onCreated: onCreated))
    }

    func errorAlert(_ message: Binding<String?>) -> some View {
        alert(
            "Something went wrong",
            isPresented: Binding(get: { message.wrappedValue != nil }, set: { if !$0 { message.wrappedValue = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(message.wrappedValue ?? "")
        }
    }
}

/// Album chooser for Move. Android equivalent: `AlbumPickerSheet`.
struct AlbumPickerSheet: View {
    var excluding: MediaAlbum? = nil
    let onPick: (MediaAlbum) -> Void

    @Environment(PhotoLibrary.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var showCreate = false

    private var albums: [MediaAlbum] { library.userAlbums.filter { $0.id != excluding?.id } }
    private var recent: [MediaAlbum] { library.recentAlbums.filter { $0.id != excluding?.id } }

    var body: some View {
        NavigationStack {
            List {
                if albums.isEmpty {
                    Section {
                        EmptyState(
                            icon: "rectangle.stack.badge.plus",
                            title: "No albums yet",
                            message: "Create one to start organizing.",
                            actionTitle: "Create an album"
                        ) { showCreate = true }
                        .padding(.vertical, 20)
                    }
                    .listRowBackground(Palette.panel)
                } else {
                    Section {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 12) {
                                ForEach(recent) { album in
                                    Button { pick(album) } label: {
                                        VStack(alignment: .leading, spacing: 6) {
                                            AlbumCover(album: album).frame(width: 84)
                                            Text(album.title).font(.system(size: 12, weight: .medium)).lineLimit(1)
                                        }
                                        .frame(width: 84)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    } header: {
                        SectionLabel(text: "Recent albums")
                    }
                    .listRowBackground(Palette.panel)

                    Section {
                        ForEach(albums) { album in
                            Button { pick(album) } label: {
                                HStack(spacing: 12) {
                                    AlbumCover(album: album).frame(width: 48)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(album.title).foregroundStyle(Palette.softWhite)
                                        Text("\(album.count) items").font(.caption).foregroundStyle(Palette.muted)
                                    }
                                }
                            }
                        }
                    } header: {
                        SectionLabel(text: "All albums · \(albums.count)")
                    }
                    .listRowBackground(Palette.panel)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Palette.ink)
            .navigationTitle("Move to album")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.foregroundStyle(Palette.muted)
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("New") { showCreate = true }
                }
            }
            .createAlbumAlert(isPresented: $showCreate) { album in pick(album) }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(Palette.ink)
    }

    private func pick(_ album: MediaAlbum) {
        onPick(album)
        dismiss()
    }
}
