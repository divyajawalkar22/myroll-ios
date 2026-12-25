import SwiftUI

/// Items the user wants to move into Locked.
struct LockRequest: Identifiable {
    let id = UUID()
    let items: [MediaItem]
}

extension View {
    /// Moves the requested items into Locked: explains it the first time, shows the progress, and reports the result.
    func locksItems(_ request: Binding<LockRequest?>, onDone: @escaping (LockResult) -> Void) -> some View {
        modifier(LockingFlow(request: request, onDone: onDone))
    }
}

private struct LockingFlow: ViewModifier {
    @Binding var request: LockRequest?
    let onDone: (LockResult) -> Void

    @Environment(LockedStore.self) private var store
    @Environment(PhotoLibrary.self) private var library
    @Environment(MetadataStore.self) private var metadata
    @AppStorage("lockedExplained") private var wasExplained = false
    @State private var asking: LockRequest?
    @State private var agreed: LockRequest?
    @State private var isRunning = false
    @State private var problem: String?

    func body(content: Content) -> some View {
        content
            .accessibilityHidden(isRunning)
            .overlay { if isRunning { LockedProgress(work: store.work) { store.cancelLocking() } } }
            .onChange(of: request?.id) {
                guard let next = request else { return }
                request = nil
                if !LockedAuth.isPossible {
                    problem = LockedAuth.noPasscode
                } else if wasExplained {
                    run(next)
                } else {
                    asking = next
                }
            }
            .sheet(item: $asking, onDismiss: {
                // iOS's own question can only show once this sheet is gone.
                guard let next = agreed else { return }
                agreed = nil
                run(next)
            }) { next in
                LockedExplanation(count: next.items.count) {
                    wasExplained = true
                    agreed = next
                    asking = nil
                } onCancel: {
                    asking = nil
                }
            }
            .alert("Locked", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(problem ?? "")
            }
    }

    private func run(_ request: LockRequest) {
        guard !isRunning, !store.isWorking else { return }
        withAnimation { isRunning = true }
        Task {
            let result = await store.lock(request.items, library: library, metadata: metadata)
            withAnimation { isRunning = false }
            guard let result else { return }
            if result.isProblem { problem = result.message }
            onDone(result)
        }
    }
}

/// Covers the screen while items are copied, so nothing changes underneath.
struct LockedProgress: View {
    let work: LockedStore.Work?
    var onCancel: (() -> Void)?

    private var text: String {
        switch work {
        case .copying(let number, let total): return total == 1 ? "Locking…" : "Locking \(number) of \(total)…"
        case .asking: return "Waiting for iOS…"
        case .returning(let number, let total): return total == 1 ? "Unlocking…" : "Unlocking \(number) of \(total)…"
        case .deleting: return "Deleting…"
        case nil: return " "
        }
    }

    private var canCancel: Bool {
        if case .copying = work { return onCancel != nil }
        return false
    }

    var body: some View {
        ZStack {
            Palette.ink.opacity(0.75).ignoresSafeArea()
            VStack(spacing: 14) {
                ProgressView().tint(Palette.lime)
                Text(text).scaledFont(15, weight: .semibold)
                Text("Keep MyRoll open.").scaledFont(12).foregroundStyle(Palette.muted)
                if canCancel, let onCancel {
                    Button("Cancel", action: onCancel)
                        .scaledFont(14, weight: .semibold)
                        .foregroundStyle(Palette.lime)
                        .frame(minHeight: 44)
                }
            }
            .padding(24)
            .background(Palette.panel, in: RoundedRectangle(cornerRadius: 22))
        }
        .foregroundStyle(Palette.softWhite)
        .contentShape(Rectangle())
        .transition(.opacity)
    }
}

/// Shown before the very first lock. The user has to know what could cost them these photos.
private struct LockedExplanation: View {
    let count: Int
    let onAgree: () -> Void
    let onCancel: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                LockCircle(size: 52)
                Text("Before you lock").scaledFont(22, weight: .semibold).accessibilityAddTraits(.isHeader)
                line("exclamationmark.triangle", "Deleting MyRoll deletes them",
                     "Locked photos live only inside MyRoll. Unlock them before you delete the app.")
                line("trash", "Photos keeps the original for a while",
                     "It leaves your library, and your other devices if you use iCloud Photos. It stays in Photos › Recently Deleted until you clear it there.")
                line("iphone.and.arrow.forward", "New iPhone",
                     "Unlock them before you change iPhones. Only an encrypted computer backup is sure to carry the key, so don’t count on iCloud Backup. Without the key, nobody can open them.")
                VStack(spacing: 6) {
                    Button(count == 1 ? "Lock it" : "Lock \(count) items", action: onAgree)
                        .buttonStyle(LimeButtonStyle())
                        .accessibilityIdentifier("locked-agree")
                    Button("Cancel", action: onCancel)
                        .scaledFont(15, weight: .semibold)
                        .foregroundStyle(Palette.muted)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
            }
            .padding(20)
            .padding(.top, 10)
        }
        .foregroundStyle(Palette.softWhite)
        .presentationDetents([.large])
        .presentationBackground(Palette.panel)
        .presentationDragIndicator(.visible)
    }

    private func line(_ icon: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon).scaledFont(17).foregroundStyle(Palette.lime).frame(width: 26)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).scaledFont(15, weight: .semibold)
                Text(detail).scaledFont(13).foregroundStyle(Palette.muted)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
