import SwiftUI

/// Full-screen viewer opened from Home, Search, Albums or You.
/// Back: the chevron, or swipe right from the left edge (the iOS back gesture).
struct ViewerScreen: View {
    let request: ViewerRequest

    @Environment(PhotoLibrary.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var currentID: String?
    @State private var removedIDs: Set<String> = []
    @State private var immersive = false
    @State private var session = SortSession()
    @State private var edgeOffset: CGFloat = 0

    init(request: ViewerRequest) {
        self.request = request
        _currentID = State(initialValue: request.startID ?? request.items.first?.id)
    }

    private var items: [MediaItem] {
        request.items.filter { !library.isTrashed($0.id) && !removedIDs.contains($0.id) }
    }

    var body: some View {
        let list = items
        MediaStage(
            items: list,
            currentID: $currentID,
            sourceAlbum: request.sourceAlbum,
            onItemRemoved: { removedIDs.insert($0.id) },
            onItemLocked: { removedIDs.insert($0) },
            onItemReturned: {
                removedIDs.remove($0.id)
                currentID = $0.id
            },
            session: session,
            isImmersive: $immersive
        ) {
            header(list)
        }
        .offset(x: edgeOffset)
        .overlay(alignment: .leading) {
            // Left-edge strip for the standard iOS "swipe right to go back" gesture.
            Color.clear
                .frame(width: 22)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 10)
                        .onChanged { edgeOffset = max(0, $0.translation.width) }
                        .onEnded { value in
                            if value.translation.width > 90 || value.predictedEndTranslation.width > 220 {
                                dismiss()
                            } else {
                                withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) { edgeOffset = 0 }
                            }
                        }
                )
        }
        .onChange(of: list.isEmpty) {
            // Stays open when the last item can still be brought back.
            if list.isEmpty && !session.canUndo { dismiss() }
        }
    }

    private func header(_ list: [MediaItem]) -> some View {
        HStack(spacing: 10) {
            Button { dismiss() } label: {
                Image(systemName: "chevron.left")
                    .scaledFont(17, weight: .semibold)
                    .frame(width: 40, height: 40)
                    .background(Color.black.opacity(0.4), in: Circle())
            }
            .accessibilityLabel("Back")
            VStack(alignment: .leading, spacing: 1) {
                if let title = request.title {
                    Text(title).scaledFont(14, weight: .semibold).lineLimit(1)
                }
                if let index = list.firstIndex(where: { $0.id == currentID }) {
                    Text("\(index + 1) of \(list.count)").scaledFont(11).foregroundStyle(Palette.muted)
                }
            }
            Spacer()
            Button { withAnimation { immersive = true } } label: {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .scaledFont(16, weight: .semibold)
                    .frame(width: 36, height: 36).contentShape(Rectangle())
            }
            .accessibilityLabel("Full screen")
        }
        .padding(.horizontal, 12)
        .padding(.top, 4)
    }
}
