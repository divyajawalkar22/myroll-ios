import SwiftUI

/// The open Locked album: three columns and a full-screen viewer. Hold an item to select several.
/// Android equivalent: `LockedAlbumScreen`.
struct LockedAlbumView: View {
    @Environment(LockedStore.self) private var store
    @Environment(MetadataStore.self) private var metadata
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("lockedNoteSeen") private var noteSeen = false
    @State private var selection: Set<String> = []
    @State private var viewerID: String?
    @State private var doomed: [LockedItem] = []
    @State private var confirmsDelete = false
    @State private var confirmsUnlockAll = false
    @State private var toast: Toast?
    /// MyRoll is leaving the screen.
    @State private var isLeaving = false

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 3)
    private var chosen: [LockedItem] { store.items.filter { selection.contains($0.id) } }

    var body: some View {
        ZStack {
            Palette.ink.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 0) {
                header
                ScrollView {
                    if !noteSeen { note }
                    problems
                    if store.items.isEmpty { empty } else { grid }
                }
                .scrollIndicators(.hidden)
            }
            .accessibilityHidden(viewerID != nil)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if !selection.isEmpty { selectionBar }
            }

            if let viewerID {
                LockedViewer(startID: viewerID, onClose: { self.viewerID = nil }, onUnlock: { unlock([$0]) }, onDelete: { askToDelete([$0]) })
            }
            if store.isWorking { LockedProgress(work: store.work) }
            if let toast {
                ToastView(toast: toast) { withAnimation { self.toast = nil } }
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, selection.isEmpty ? 12 : 88)
            }
            // On top of everything, before iOS takes its picture for the app switcher.
            if isLeaving || scenePhase != .active { cover }
        }
        .foregroundStyle(Palette.softWhite)
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in isLeaving = true }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in isLeaving = false }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in close() }
        .onChange(of: store.items) {
            let ids = Set(store.items.map(\.id))
            selection.formIntersection(ids)
        }
        .onDisappear { store.forgetPictures() }
        .task { await store.reload() }
        .task(id: toast?.id) {
            guard toast != nil else { return }
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            if !Task.isCancelled { withAnimation { toast = nil } }
        }
        .alert("Delete permanently?", isPresented: $confirmsDelete) {
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) { delete(doomed) }
        } message: {
            Text(doomed.count == 1 ? "This can’t be restored." : "These \(doomed.count) items can’t be restored.")
        }
        .alert("Unlock all?", isPresented: $confirmsUnlockAll) {
            Button("Cancel", role: .cancel) {}
            Button("Unlock all") { unlock(store.items) }
        } message: {
            Text("Everything in Locked goes back to your Photos library, where other apps can see it.")
        }
    }

    /// Closes without animation, so nothing private is on screen for a moment longer.
    private func close() {
        confirmsDelete = false
        confirmsUnlockAll = false
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { dismiss() }
    }

    private var cover: some View {
        ZStack {
            Palette.ink.ignoresSafeArea()
            LockCircle(size: 64)
        }
        .transition(.identity)
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Button { dismiss() } label: {
                    Image(systemName: "chevron.left").scaledFont(18, weight: .semibold).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("Back to albums")
                Image(systemName: "lock.fill").scaledFont(18).accessibilityHidden(true)
                Text("Locked")
                    .scaledFont(26, weight: .black)
                    .kerning(-0.8)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if !store.items.isEmpty {
                    Menu {
                        Button("Unlock all", systemImage: "lock.open") { confirmsUnlockAll = true }
                    } label: {
                        Image(systemName: "ellipsis").scaledFont(16, weight: .semibold).frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .accessibilityLabel("More Locked options")
                }
            }
            .padding(.leading, 8)
            .padding(.trailing, 10)
            .padding(.top, 6)
            Text("Hidden from Home, Search, Sort and other apps")
                .scaledFont(12)
                .foregroundStyle(Palette.muted)
                .lineLimit(1)
                .padding(.horizontal, 20)
                .padding(.bottom, 10)
        }
    }

    private var note: some View {
        HStack(alignment: .top, spacing: 4) {
            Text("Locked photos are kept only inside MyRoll. Unlock them before you delete MyRoll or change iPhones. Clear the originals from Recently Deleted in Photos too.")
                .scaledFont(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 12)
            Button { withAnimation { noteSeen = true } } label: {
                Image(systemName: "xmark").scaledFont(13, weight: .semibold).foregroundStyle(Palette.muted).frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("Dismiss note")
        }
        .padding(.leading, 14)
        .background(Palette.panel, in: RoundedRectangle(cornerRadius: 15))
        .padding(.horizontal, 16)
        .padding(.bottom, 10)
    }

    /// Items that are still there but can't be shown. MyRoll never deletes them.
    @ViewBuilder
    private var problems: some View {
        if store.hasFailed || store.contents.keyUnavailable {
            problem("MyRoll can’t reach your locked photos right now. Nothing was deleted. Close MyRoll, unlock your iPhone and try again.")
        }
        if store.contents.withoutKey > 0 {
            problem("\(LockedStore.count(store.contents.withoutKey)) can’t be opened, because the key isn’t on this iPhone. This happens after restoring from a backup without the key. The files are kept. If you still have your old iPhone, unlock them there.")
        }
        if store.contents.damaged > 0 {
            problem("\(LockedStore.count(store.contents.damaged)) can’t be read, because the files are damaged. They are kept, not deleted.")
        }
    }

    private func problem(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Palette.danger)
            Text(text).frame(maxWidth: .infinity, alignment: .leading)
        }
        .scaledFont(13)
        .padding(14)
        .background(Palette.panel, in: RoundedRectangle(cornerRadius: 15))
        .padding(.horizontal, 16)
        .padding(.bottom, 10)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var empty: some View {
        if !store.hasContents {
            VStack(spacing: 4) {
                Image(systemName: "lock.fill").scaledFont(28).foregroundStyle(Palette.muted).padding(.bottom, 6)
                Text("Nothing locked yet").scaledFont(17, weight: .medium)
                Text("In Sort, tap Move and pick Locked.").scaledFont(13).foregroundStyle(Palette.muted)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 32)
            .padding(.top, 160)
        }
    }

    // MARK: Grid

    private var grid: some View {
        LazyVGrid(columns: columns, spacing: 2) {
            ForEach(store.items) { item in cell(item) }
        }
        .padding(.horizontal, 2)
        .padding(.bottom, 24)
    }

    private func cell(_ item: LockedItem) -> some View {
        let isSelected = selection.contains(item.id)
        return Color(hex: 0x0E0E10)
            .aspectRatio(1, contentMode: .fit)
            .overlay { LockedPicture(item: item, side: 400).scaleEffect(isSelected ? 0.88 : 1) }
            .clipped()
            .overlay(alignment: .bottomTrailing) {
                if item.isVideo {
                    Image(systemName: "play.fill")
                        .font(.system(size: 8))
                        .frame(width: 18, height: 18)
                        .background(Color.black.opacity(0.4), in: Circle())
                        .padding(4)
                }
            }
            .overlay(alignment: .topTrailing) {
                if !selection.isEmpty {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 20))
                        .foregroundStyle(isSelected ? Palette.lime : Palette.softWhite)
                        .padding(6)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { if selection.isEmpty { viewerID = item.id } else { toggle(item.id) } }
            .onLongPressGesture(minimumDuration: 0.35) {
                Haptics.press()
                toggle(item.id)
            }
            .accessibilityElement()
            .accessibilityLabel(item.isVideo ? "Locked video" : "Locked photo")
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction(named: "Select") { toggle(item.id) }
    }

    private func toggle(_ id: String) {
        withAnimation(.easeOut(duration: 0.15)) {
            if selection.contains(id) { selection.remove(id) } else { selection.insert(id) }
        }
    }

    private var selectionBar: some View {
        HStack(spacing: 4) {
            Button { selection = [] } label: { Image(systemName: "xmark").scaledFont(15, weight: .semibold).frame(width: 44, height: 44).contentShape(Rectangle()) }
                .accessibilityLabel("Clear selection")
            Text("\(selection.count) selected").scaledFont(14, weight: .bold)
            Spacer()
            Button { askToDelete(chosen) } label: {
                Image(systemName: "trash").scaledFont(17).foregroundStyle(Palette.danger).frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("Delete permanently")
            UnlockPill { unlock(chosen) }
        }
        .padding(6)
        .background(Palette.panel, in: Capsule())
        .padding(12)
    }

    // MARK: Actions

    private func askToDelete(_ items: [LockedItem]) {
        guard !items.isEmpty else { return }
        doomed = items
        confirmsDelete = true
    }

    private func delete(_ items: [LockedItem]) {
        Task { show(await store.deletePermanently(items)) }
    }

    private func unlock(_ items: [LockedItem]) {
        Task { show(await store.unlock(items, metadata: metadata)) }
    }

    private func show(_ message: String?) {
        guard let message else { return }
        selection = []
        withAnimation { toast = Toast(message: message) }
    }
}

struct UnlockPill: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label("Unlock", systemImage: "lock.open.fill")
                .scaledFont(13, weight: .bold)
                .foregroundStyle(Palette.onLime)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Palette.lime, in: Capsule())
                .contentShape(Capsule().inset(by: -4))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("locked-unlock")
    }
}
