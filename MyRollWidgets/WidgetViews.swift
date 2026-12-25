import SwiftUI
import WidgetKit

// Sizes and colors match Android `MyRollWidgetsUi.kt`.

struct MemoryWidgetView: View {
    let content: MemoryContent?

    var body: some View {
        if let content {
            PhotoFill(photo: content.photo)
                .overlay(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(content.label)
                            .scaledFont(11, weight: .bold)
                            .foregroundStyle(Palette.softWhite.opacity(0.8))
                        Text(content.title)
                            .scaledFont(17, weight: .bold)
                            .foregroundStyle(Palette.softWhite)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(EdgeInsets(top: 26, leading: 14, bottom: 12, trailing: 14))
                    .background { CaptionScrim() }
                }
                .accessibilityElement(children: .combine)
                .widgetURL(content.photo.link?.url)
        } else {
            StartTile()
        }
    }
}

struct TodayWidgetView: View {
    let content: TodayContent?
    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        if let content {
            // Tinted Home Screens draw everything in one color, which would hide dark text on the pill.
            let isTinted = renderingMode != .fullColor
            VStack(alignment: .leading, spacing: 0) {
                Text("TODAY").scaledFont(11, weight: .bold).foregroundStyle(Palette.muted)
                Text(content.count.formatted())
                    .scaledFont(36, weight: .bold)
                    .foregroundStyle(Palette.softWhite)
                    .minimumScaleFactor(0.5)
                Text(content.count == 1 ? "new photo" : "new photos").scaledFont(12).foregroundStyle(Palette.muted)
                Spacer(minLength: 0)
                Text(content.count > 0 ? "Sort them" : "Open MyRoll")
                    .scaledFont(13, weight: .bold)
                    .foregroundStyle(isTinted ? Palette.softWhite : Palette.onLime)
                    .frame(maxWidth: .infinity, minHeight: 36)
                    .background(Palette.lime.opacity(isTinted ? 0.25 : 1), in: Capsule())
            }
            .lineLimit(1)
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .accessibilityElement(children: .combine)
            .widgetURL(content.link?.url)
        } else {
            StartTile()
        }
    }
}

struct OnThisDayWidgetView: View {
    let content: OnThisDayContent?

    var body: some View {
        if let content, let first = content.photos.first {
            VStack(alignment: .leading, spacing: 8) {
                Text(content.title).scaledFont(11, weight: .bold).foregroundStyle(Palette.muted).lineLimit(1)
                // The first photo takes half the row, the others share the other half.
                HStack(spacing: 6) {
                    PhotoTile(photo: first)
                    if content.photos.count > 1 {
                        HStack(spacing: 6) {
                            PhotoTile(photo: content.photos[1])
                            if content.photos.count > 2 { PhotoTile(photo: content.photos[2]) }
                        }
                    }
                }
            }
            .padding(EdgeInsets(top: 12, leading: 14, bottom: 14, trailing: 14))
            .widgetURL(first.link?.url)
        } else {
            StartTile()
        }
    }
}

private struct PhotoTile: View {
    let photo: WidgetPhoto

    var body: some View {
        if let url = photo.link?.url {
            Link(destination: url) { tile }
        } else {
            tile
        }
    }

    private var tile: some View {
        PhotoFill(photo: photo)
            .overlay(alignment: .bottom) {
                Text(photo.tag)
                    .scaledFont(12, weight: .bold)
                    .foregroundStyle(Palette.softWhite)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(EdgeInsets(top: 12, leading: 8, bottom: 6, trailing: 6))
                    .background { CaptionScrim() }
            }
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Photo from \(photo.tag)")
    }
}

/// No photo access yet, or nothing to show: a calm tile that opens the app.
private struct StartTile: View {
    var body: some View {
        VStack(spacing: 4) {
            Text("Open MyRoll to start").scaledFont(14, weight: .bold).foregroundStyle(Palette.softWhite)
            Text("myroll").scaledFont(12).foregroundStyle(Palette.muted)
        }
        .multilineTextAlignment(.center)
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Parts

private struct PhotoFill: View {
    let photo: WidgetPhoto

    var body: some View {
        Color.clear
            .overlay {
                if let image = photo.image {
                    Image(uiImage: image).resizable().inFullColor().scaledToFill()
                } else {
                    StandInPhoto()
                }
            }
            .clipped()
            // Follows the iPhone's setting for hiding personal content while it is locked.
            .privacySensitive()
    }
}

/// Dark fade behind captions, so white text reads on any photo.
private struct CaptionScrim: View {
    var body: some View {
        LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .top, endPoint: .bottom)
    }
}

/// Drawn hills and a sun for the list of widgets. Same drawing as Android `widget_preview_photo.xml`.
private struct StandInPhoto: View {
    var body: some View {
        Canvas { context, size in
            let scale = max(size.width, size.height) / 160
            context.translateBy(x: (size.width - 160 * scale) / 2, y: (size.height - 160 * scale) / 2)
            context.scaleBy(x: scale, y: scale)
            context.fill(Path(CGRect(x: 0, y: 0, width: 160, height: 160)), with: .color(Color(hex: 0x2A2A2F)))
            var hills = Path()
            hills.addLines([
                CGPoint(x: 0, y: 120), CGPoint(x: 50, y: 70), CGPoint(x: 85, y: 104), CGPoint(x: 108, y: 82),
                CGPoint(x: 160, y: 128), CGPoint(x: 160, y: 160), CGPoint(x: 0, y: 160),
            ])
            hills.closeSubpath()
            context.fill(hills, with: .color(Color(hex: 0x3A3A41)))
            context.fill(Path(ellipseIn: CGRect(x: 104, y: 32, width: 28, height: 28)), with: .color(Color(hex: 0x4A4A52)))
        }
    }
}

private extension Image {
    /// Keeps a photo's own colors on a tinted Home Screen.
    @ViewBuilder
    func inFullColor() -> some View {
        if #available(iOS 18.0, *) {
            widgetAccentedRenderingMode(.fullColor)
        } else {
            self
        }
    }
}

extension View {
    /// The dark panel every widget sits on.
    func widgetPanel() -> some View {
        dynamicTypeSize(...DynamicTypeSize.xLarge)
            .containerBackground(Palette.panel, for: .widget)
    }
}

// MARK: - Samples for the list of widgets

private let lastYear = Calendar.current.component(.year, from: Date()) - 1

extension MemoryContent {
    static let sample = MemoryContent(
        photo: WidgetPhoto(image: nil, tag: "", link: nil), label: "A YEAR AGO TODAY", title: "Camera, \(lastYear)"
    )
}

extension TodayContent {
    static let sample = TodayContent(count: 24, link: nil)
}

extension OnThisDayContent {
    static let sample = OnThisDayContent(title: "ON THIS DAY", photos: [lastYear, lastYear - 2, lastYear - 4].map {
        WidgetPhoto(image: nil, tag: String($0), link: nil)
    })
}
