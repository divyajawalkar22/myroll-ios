import SwiftUI

/// "Nice session": shown once when the user leaves Sort after a real session.
struct SessionRecapSheet: View {
    let recap: SessionRecap
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Nice session")
                .scaledFont(20, weight: .heavy)
                .accessibilityAddTraits(.isHeader)
            HStack(alignment: .top) {
                number(recap.seen.formatted(), "seen")
                number(recap.trashed.formatted(), "to Trash")
                number(recap.moved.formatted(), "moved")
                if recap.trashedBytes > 0 { number(Formatting.storageSize(recap.trashedBytes), "in Trash") }
            }
            if recap.trashed > 0 {
                Text("Trash frees up space once you empty it.")
                    .scaledFont(12)
                    .foregroundStyle(Palette.muted)
            }
            Button("Done") { dismiss() }
                .buttonStyle(LimeButtonStyle(cornerRadius: 26))
        }
        .padding(20)
        .foregroundStyle(Palette.softWhite)
        .frame(maxHeight: .infinity, alignment: .top)
        .padding(.top, 10)
        .presentationDetents([.height(280), .medium])
        .presentationBackground(Palette.panel)
        .presentationDragIndicator(.visible)
    }

    private func number(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value).scaledFont(22, weight: .black).lineLimit(1).minimumScaleFactor(0.6)
            Text(label).scaledFont(12).foregroundStyle(Palette.muted)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}
