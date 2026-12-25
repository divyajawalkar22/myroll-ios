import SwiftUI

// The two cards that slide up over the camera. Android equivalent: `CameraSheets.kt`.

/// A card at the bottom. A tap beside it closes it. The picture stays bright, so changes can be seen.
struct CameraSheet<Content: View>: View {
    let onClose: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture(perform: onClose)
                .accessibilityElement()
                .accessibilityLabel("Close")
                .accessibilityAddTraits(.isButton)
            ViewThatFits(in: .vertical) {
                content()
                ScrollView { content() }.scrollIndicators(.hidden)
            }
            .frame(maxHeight: 600)
            .background(Palette.panel, in: RoundedRectangle(cornerRadius: 26))
            .clipShape(RoundedRectangle(cornerRadius: 26))
            .shadow(color: .black.opacity(0.4), radius: 18, y: 4)
            .padding(10)
        }
    }
}

/// Aspect, timer, grid, level, date, and what this iPhone allows by hand.
struct CameraSettingsSheet: View {
    @Bindable var model: CameraModel
    @Environment(ProStore.self) private var pro

    var body: some View {
        let active = model.active
        VStack(alignment: .leading, spacing: 0) {
            label("Aspect")
            ChoiceRow(CameraAspect.allCases.map(\.label), selected: CameraAspect.allCases.firstIndex(of: active.aspect) ?? 0,
                      isEnabled: !model.isBusy, name: "Aspect") { model.settings.aspect = CameraAspect.allCases[$0] }
            label("Timer")
            ChoiceRow(CameraTimer.allCases.map(\.label), selected: CameraTimer.allCases.firstIndex(of: active.timer) ?? 0, name: "Timer") {
                model.settings.timer = CameraTimer.allCases[$0]
            }
            HStack(spacing: 8) {
                TogglePill(name: "Grid", icon: "grid", isOn: active.grid) { model.settings.grid.toggle() }
                TogglePill(name: "Level", icon: "ruler", isOn: active.level) { model.settings.level.toggle() }
                TogglePill(name: "Date", icon: "calendar", isOn: active.dateStamp) { pro.use(.stamp) { model.settings.dateStamp.toggle() } }
                    .disabled(model.isBusy)
                    .opacity(model.isBusy ? 0.4 : 1)
                if model.status?.canBeSilent == true {
                    TogglePill(name: "Sound", icon: "speaker.wave.2.fill", isOn: active.shutterSound) { model.settings.shutterSound.toggle() }
                }
            }
            .padding(.top, 14)
            manualControls(active)
            if model.status?.canRecord60 == true {
                label("Video fps")
                ChoiceRow(["30", "60"], selected: active.fps60 ? 1 : 0, isEnabled: !model.isBusy, name: "Video frames per second") {
                    model.settings.fps60 = $0 == 1
                }
            }
            Button(action: model.resetAll) {
                Label("Reset all", systemImage: "arrow.counterclockwise")
                    .scaledFont(16, weight: .heavy)
                    .foregroundStyle(Palette.ink)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(Palette.softWhite, in: Capsule())
            }
            .buttonStyle(.plain)
            .disabled(model.isBusy)
            .opacity(model.isBusy ? 0.4 : 1)
            .padding(.top, 18)
        }
        .padding(18)
    }

    @ViewBuilder
    private func manualControls(_ active: CameraSettings) -> some View {
        let shutters = model.status?.limits?.shutters ?? [], isos = model.status?.limits?.isos ?? []
        if shutters.count > 1 {
            label("Shutter")
            ValueRuler(
                values: shutters.map(ManualSteps.shutterLabel), selected: shutters.firstIndex(of: active.shutter) ?? 0,
                isEnabled: model.canSetExposure, label: "Shutter speed"
            ) { index in pro.use(.manual) { model.settings.shutter = shutters[index] } }
        }
        if isos.count > 1 {
            label("ISO")
            ChoiceRow(isos.map(ManualSteps.isoLabel), selected: isos.firstIndex(of: active.iso) ?? 0, isEnabled: model.canSetExposure, name: "ISO") { index in
                pro.use(.manual) { model.settings.iso = isos[index] }
            }
        }
    }

    private func label(_ text: String) -> some View {
        Text(text.uppercased())
            .scaledFont(12, weight: .heavy)
            .kerning(0.8)
            .foregroundStyle(Palette.muted)
            .padding(.leading, 4)
            .padding(.top, 14)
            .padding(.bottom, 6)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Choices side by side. The chosen one is lime.
private struct ChoiceRow: View {
    let values: [String]
    let selected: Int
    let isEnabled: Bool
    let name: String
    let onSelect: (Int) -> Void

    init(_ values: [String], selected: Int, isEnabled: Bool = true, name: String, onSelect: @escaping (Int) -> Void) {
        self.values = values
        self.selected = selected
        self.isEnabled = isEnabled
        self.name = name
        self.onSelect = onSelect
    }

    var body: some View {
        HStack(spacing: 2) {
            ForEach(values.indices, id: \.self) { index in
                Button { if index != selected { onSelect(index) } } label: {
                    Text(values[index])
                        .scaledFont(values[index].count > 4 ? 11 : 13, weight: .heavy)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .foregroundStyle(index == selected ? Palette.lime : Palette.softWhite)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background(index == selected ? Palette.panel : .clear, in: RoundedRectangle(cornerRadius: 13))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(name) \(values[index])")
                .accessibilityAddTraits(index == selected ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Palette.panelRaised, in: RoundedRectangle(cornerRadius: 16))
        .opacity(isEnabled ? 1 : 0.4)
        .disabled(!isEnabled)
    }
}

private struct TogglePill: View {
    let name: String
    let icon: String
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 15, weight: .medium))
                Text(name).scaledFont(13, weight: .heavy).lineLimit(1).minimumScaleFactor(0.7)
            }
            .foregroundStyle(isOn ? Palette.lime : Palette.softWhite)
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(Palette.panelRaised, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityValue(isOn ? "On" : "Off")
        .accessibilityAddTraits(.isToggle)
    }
}

/// Temperature, tone and exposure. Changes show at once.
struct CameraToneSheet: View {
    @Bindable var model: CameraModel
    /// What Undo goes back to.
    let before: CameraLook
    @Environment(ProStore.self) private var pro

    var body: some View {
        let active = model.active, most = model.status?.maximumBias ?? 0
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Text("Temp").foregroundStyle(Palette.muted)
                Text(verbatim: "\(CameraLook.kelvin(active.temperature))K").fontWeight(.bold)
                Text("Tone").foregroundStyle(Palette.muted).padding(.leading, 8)
                Text(verbatim: active.tint > 0 ? "+\(active.tint)" : "\(active.tint)").fontWeight(.bold)
            }
            .scaledFont(13)
            HStack(spacing: 14) {
                TonePad(temperature: active.temperature, tint: active.tint, onChange: setTone).frame(height: 120)
                VStack(spacing: 10) {
                    Button { setTone(0, 0) } label: {
                        Text("A")
                            .font(.system(size: 16, weight: .black))
                            .frame(width: 44, height: 44)
                            .overlay(Circle().strokeBorder(Palette.softWhite, lineWidth: 2))
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Auto white balance")
                    SmallReset(label: "Undo temperature and tone changes") { setTone(before.temperature, before.tint) }
                }
            }
            .padding(.top, 10)
            if most > 0 {
                HStack(spacing: 6) {
                    Text("Exposure").foregroundStyle(Palette.muted)
                    Text(verbatim: String(format: "%+.1f", model.bias)).fontWeight(.bold)
                }
                .scaledFont(13)
                .padding(.top, 18)
                HStack(spacing: 14) {
                    Slider(value: Binding(get: { model.bias }, set: { model.setBias($0) }), in: -most...most, step: 0.1)
                        .tint(Palette.panelRaised)
                        .accessibilityLabel("Exposure")
                        .accessibilityValue(String(format: "%+.1f", model.bias))
                    SmallReset(label: "Reset exposure") { model.setBias(0) }
                }
                // The camera's own brightness is off when both are set by hand.
                .disabled(active.isManual)
                .opacity(active.isManual ? 0.4 : 1)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 22)
    }

    private func setTone(_ temperature: Int, _ tint: Int) {
        pro.use(.look) {
            var next = model.settings
            next.temperature = min(max(temperature, -100), 100)
            next.tint = min(max(tint, -50), 50)
            model.settings = next
        }
    }
}

private struct SmallReset: View {
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "arrow.counterclockwise")
                .font(.system(size: 17, weight: .medium))
                .frame(width: 44, height: 44)
                .background(Palette.panelRaised, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// Left is cool and right is warm. Up is magenta and down is green.
private struct TonePad: View {
    let temperature: Int
    let tint: Int
    let onChange: (Int, Int) -> Void

    var body: some View {
        GeometryReader { geo in
            let width = max(geo.size.width, 1), height = max(geo.size.height, 1)
            ZStack {
                LinearGradient(colors: [Color(hex: 0xD04BC0), Color(hex: 0x2A2A2F), Color(hex: 0x3FBF6A)], startPoint: .top, endPoint: .bottom)
                LinearGradient(
                    colors: [Color(hex: 0x5A8CFF, opacity: 0.95), Color(hex: 0xF5F5F2, opacity: 0.15), Color(hex: 0xFF9628, opacity: 0.95)],
                    startPoint: .leading, endPoint: .trailing
                )
                .blendMode(.overlay)
                Rectangle().fill(Palette.softWhite.opacity(0.6)).frame(width: 1)
                Rectangle().fill(Palette.softWhite.opacity(0.6)).frame(height: 1)
            }
            .compositingGroup()
            .overlay {
                Circle()
                    .fill(Palette.softWhite)
                    .frame(width: 30, height: 30)
                    .position(x: CGFloat(temperature + 100) / 200 * width, y: (1 - CGFloat(tint + 50) / 100) * height)
            }
            .clipShape(RoundedRectangle(cornerRadius: 20))
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                let x = min(max(value.location.x / width, 0), 1), y = min(max(value.location.y / height, 0), 1)
                onChange(Int(((x * 2 - 1) * 100).rounded()), Int(((1 - y * 2) * 50).rounded()))
            })
        }
        .accessibilityElement()
        .accessibilityLabel("Temperature")
        .accessibilityValue("\(CameraLook.kelvin(temperature)) Kelvin")
        .accessibilityAdjustableAction { direction in
            onChange(temperature + (direction == .increment ? 10 : -10), tint)
        }
        .accessibilityAction(named: "More magenta") { onChange(temperature, tint + 5) }
        .accessibilityAction(named: "More green") { onChange(temperature, tint - 5) }
    }
}
