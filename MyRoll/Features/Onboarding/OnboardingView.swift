import SwiftUI

/// Shown before photo access is granted. Android equivalent: `PermissionLanding`.
struct PermissionLandingView: View {
    @Environment(PhotoLibrary.self) private var library

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer()
            Image(systemName: "photo")
                .font(.system(size: 26))
                .foregroundStyle(Palette.lime)
                .frame(width: 56, height: 56)
                .background(Palette.panelRaised, in: Circle())
            Text("Sort your gallery, simply.")
                .font(.system(size: 25, weight: .semibold))
                .padding(.top, 20)
            Text(library.access == .denied
                 ? "MyRoll needs photo access to organize your gallery. Turn it on in Settings › MyRoll › Photos. Your media stays on this iPhone."
                 : "Allow photo and video access to browse and organize your gallery. Your media stays on this iPhone.")
                .font(.system(size: 14))
                .foregroundStyle(Palette.muted)
                .padding(.top, 8)
            Button(library.access == .denied ? "Open Settings" : "Allow photo access") {
                if library.access == .denied {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                } else {
                    Task { await library.requestAccess() }
                }
            }
            .buttonStyle(LimeButtonStyle())
            .padding(.top, 20)
            Text("Choosing \"Limit Access\" works too, but MyRoll can only organize the photos you select.")
                .font(.system(size: 12))
                .foregroundStyle(Palette.muted)
                .padding(.top, 12)
            Spacer()
        }
        .padding(.horizontal, 28)
    }
}

/// "How Sort works" walkthrough. Android equivalent: `SortOnboarding`.
struct OnboardingView: View {
    let onFinished: () -> Void
    @State private var page = 0

    private struct Page {
        let title: String
        let body: String
        let icon: String
    }

    private let pages = [
        Page(title: "Browse grid, sort full-screen",
             body: "View all your photos and videos together. Tap any moment to inspect and sort it full screen.",
             icon: "square.grid.3x3.fill"),
        Page(title: "Swipe up and down to browse",
             body: "Swipe up for the next photo, down for the previous one. Just like scrolling your favourite feed.",
             icon: "arrow.up.arrow.down"),
        Page(title: "Swipe left to Trash",
             body: "Flick left to send unwanted media to MyRoll Trash. Restore it anytime from You › MyRoll Trash.",
             icon: "trash"),
        Page(title: "Heart & Move",
             body: "Tap heart to favorite, or hold Move to quickly drop items into a recent album.",
             icon: "heart.fill"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("How Sort works").font(.system(size: 15, weight: .semibold))
                Spacer()
                Button("Skip", action: onFinished).foregroundStyle(Palette.muted)
            }
            .padding(.top, 12)

            TabView(selection: $page) {
                ForEach(pages.indices, id: \.self) { index in
                    preview(icon: pages[index].icon).tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))

            Text(pages[page].title)
                .font(.system(size: 26, weight: .semibold))
                .fixedSize(horizontal: false, vertical: true)
            Text(pages[page].body)
                .font(.system(size: 15))
                .foregroundStyle(Palette.muted)
                .padding(.top, 10)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 7) {
                ForEach(pages.indices, id: \.self) { index in
                    Capsule()
                        .fill(index == page ? Palette.lime : Palette.panelRaised)
                        .frame(width: index == page ? 18 : 8, height: 8)
                }
                Spacer()
                Button(page < pages.count - 1 ? "Next" : "Start sorting") {
                    if page < pages.count - 1 {
                        withAnimation { page += 1 }
                    } else {
                        onFinished()
                    }
                }
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Palette.limeDeep)
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .background(Palette.lime, in: RoundedRectangle(cornerRadius: 16))
            }
            .padding(.top, 22)
            .padding(.bottom, 8)
        }
        .padding(.horizontal, 22)
    }

    private func preview(icon: String) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 28)
                .fill(Palette.panel)
                .frame(width: 210, height: 360)
            RoundedRectangle(cornerRadius: 20)
                .fill(Palette.panelRaised)
                .frame(width: 180, height: 250)
                .offset(y: -30)
            Image(systemName: icon)
                .font(.system(size: 54, weight: .semibold))
                .foregroundStyle(Palette.lime)
                .offset(y: -30)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
