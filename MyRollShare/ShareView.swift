import Photos
import SwiftUI

/// "Add to an album" for photos and videos shared from another app. Android equivalent: `SharedImportSheet`.
struct ShareView: View {
    let model: ShareModel
    let onCancel: () -> Void
    let onDone: () -> Void

    @State private var isNamingAlbum = false
    @State private var newName = ""
    @State private var nameProblem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            switch model.phase {
            case .loading: progress("Loading…")
            case .noAccess:
                header("Photo access is off")
                Text("Open MyRoll and turn on photo access, then share again. Your items are still in the app you shared them from.")
                    .scaledFont(14)
                    .foregroundStyle(Palette.muted)
                    .padding(.top, 6)
                Spacer()
            case .albums(let albums): albumList(albums)
            case .saveOnly:
                header("Save to Photos")
                intro(toAlbum: false)
                Spacer()
                Button("Save") { Task { await model.save(to: nil) } }.buttonStyle(LimeButtonStyle())
            case .saving(let toAlbum):
                // A large video may first have to come from iCloud, so there is always a way out.
                header(toAlbum ? "Adding shared media" : "Save to Photos")
                progress(toAlbum ? "Copying to the selected album…" : "Saving to Photos…")
            case .done(let message, let hasProblem): done(message, hasProblem: hasProblem)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Palette.panel.ignoresSafeArea())
        .foregroundStyle(Palette.softWhite)
        .tint(Palette.lime)
        .preferredColorScheme(.dark)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .task { await model.start() }
    }

    // MARK: Parts

    private func header(_ title: String) -> some View {
        HStack(alignment: .top) {
            Text(title).scaledFont(22, weight: .semibold).accessibilityAddTraits(.isHeader)
            Spacer()
            Button("Cancel", action: onCancel).scaledFont(14, weight: .semibold).frame(minHeight: 32)
        }
    }

    private func intro(toAlbum: Bool) -> some View {
        Text(SharedMedia.intro(count: model.count, toAlbum: toAlbum))
            .scaledFont(13)
            .foregroundStyle(Palette.muted)
            .padding(.top, 5)
    }

    private func progress(_ text: String) -> some View {
        VStack(spacing: 14) {
            ProgressView().tint(Palette.lime)
            Text(text).scaledFont(14).foregroundStyle(Palette.muted)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func done(_ message: String, hasProblem: Bool) -> some View {
        VStack(spacing: 16) {
            Image(systemName: hasProblem ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .scaledFont(40)
                .foregroundStyle(hasProblem ? Palette.error : Palette.lime)
            Text(message).scaledFont(16, weight: .semibold).multilineTextAlignment(.center)
            Button("Done", action: onDone).buttonStyle(LimeButtonStyle()).padding(.top, 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func albumList(_ albums: [ShareAlbum]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            header("Add to an album")
            intro(toAlbum: true)
            Button { isNamingAlbum = true } label: {
                Label("New album", systemImage: "plus").scaledFont(14, weight: .semibold)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .trailing)
            .padding(.vertical, 4)
            if albums.isEmpty {
                Text("No albums yet. Create one to start organizing.").scaledFont(13).foregroundStyle(Palette.muted)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(albums) { album in
                            Button { Task { await model.save(to: album) } } label: { ShareAlbumRow(album: album) }
                                .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .alert("Create album", isPresented: $isNamingAlbum) {
            TextField("Album name", text: $newName)
            Button("Cancel", role: .cancel) { newName = "" }
            Button("Create") { create(existing: albums.map(\.title)) }
        } message: {
            Text("The shared items are added to it.")
        }
        .alert("Couldn't create album", isPresented: Binding(get: { nameProblem != nil }, set: { if !$0 { nameProblem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(nameProblem ?? "")
        }
    }

    private func create(existing: [String]) {
        let text = newName
        newName = ""
        switch AlbumName.check(text, existing: existing) {
        case .success(let name): Task { await model.save(toNewAlbum: name) }
        case .failure(let problem): nameProblem = problem.errorDescription
        }
    }
}

private struct ShareAlbumRow: View {
    let album: ShareAlbum
    @State private var cover: UIImage?

    var body: some View {
        HStack(spacing: 12) {
            Palette.panelRaised
                .overlay { if let cover { Image(uiImage: cover).resizable().scaledToFill() } }
                .frame(width: 50, height: 50)
                .clipShape(RoundedRectangle(cornerRadius: 14))
            VStack(alignment: .leading, spacing: 2) {
                Text(album.title).scaledFont(15, weight: .medium).lineLimit(1)
                Text(album.count == 1 ? "1 item" : "\(album.count.formatted()) items").scaledFont(11).foregroundStyle(Palette.muted)
            }
            Spacer(minLength: 0)
            Text("Add").scaledFont(13, weight: .semibold).foregroundStyle(Palette.lime)
        }
        .padding(8)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .task(id: album.id) {
            if let asset = album.cover { cover = await SmallPhoto.load(asset, size: CGSize(width: 150, height: 150)) }
        }
    }
}
