import SwiftUI

/// One switch. On means a notification a day, made on this iPhone. Turning it off first offers fewer,
/// since many people only want fewer, not none. Android equivalent: `NotificationSetting`.
struct NotificationSetting: View {
    @Environment(DailyNotifications.self) private var notifications
    @Environment(PhotoLibrary.self) private var library
    @Environment(ProStore.self) private var pro
    @State private var asksToTurnOff = false
    @State private var testMessage: String?

    private var subtitle: String {
        guard notifications.isOn else { return "Off" }
        switch notifications.mode {
        case .fewDays: return "Every few days"
        case .memoriesOnly: return "Memories only"
        case .daily, .off: return pro.isPro ? "Memories and cleanup, once a day" : "Cleanup reminders, once a day"
        }
    }

    private var isOn: Binding<Bool> {
        Binding(get: { notifications.isOn }, set: { turnOn in
            Haptics.tick()
            if turnOn {
                Task { await notifications.turnOn() }
            } else {
                asksToTurnOff = true
            }
        })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Toggle(isOn: isOn) {
                HStack(spacing: 12) {
                    Image(systemName: "bell.fill").scaledFont(15).foregroundStyle(Palette.lime).frame(width: 24)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Notifications").scaledFont(14, weight: .semibold)
                        Text(subtitle).scaledFont(11).foregroundStyle(Palette.muted)
                    }
                }
            }
            .tint(Palette.lime)
            .accessibilityIdentifier("notifications")
            .padding(16)
            .background(Palette.panel, in: RoundedRectangle(cornerRadius: 17))

            if ProStore.hasTestSwitch && notifications.isOn {
                Button(testMessage ?? "Test: send today’s notification in 10 seconds") {
                    Task {
                        let sent = await notifications.sendTest(library, isPro: pro.isPro)
                        testMessage = sent ? "Lock the iPhone now." : "Nothing to send today (no memory or old screenshots)."
                        try? await Task.sleep(nanoseconds: 12_000_000_000)
                        testMessage = nil
                    }
                }
                .disabled(testMessage != nil)
                .scaledFont(12)
                .foregroundStyle(Palette.muted)
                .frame(minHeight: 44)
                .padding(.horizontal, 16)
            }
        }
        .sheet(isPresented: $asksToTurnOff) { fewerSheet }
    }

    private var fewerSheet: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text("Too many?").scaledFont(22, weight: .black)
                Text("Get fewer instead.").scaledFont(13).foregroundStyle(Palette.muted)
                choice("Every few days", .fewDays)
                // Without Pro there are no memories to send.
                if pro.isPro { choice("Only memories", .memoriesOnly) }
                choice("Turn off", .off)
            }
            .padding(EdgeInsets(top: 28, leading: 20, bottom: 16, trailing: 20))
        }
        .scrollBounceBehavior(.basedOnSize)
        .foregroundStyle(Palette.softWhite)
        .presentationDetents([.medium])
        .presentationBackground(Palette.panel)
        .presentationDragIndicator(.visible)
    }

    private func choice(_ title: String, _ mode: NotificationMode) -> some View {
        Button {
            notifications.choose(mode)
            asksToTurnOff = false
        } label: {
            Text(title)
                .scaledFont(14, weight: .semibold)
                .foregroundStyle(mode == .off ? Palette.muted : Palette.softWhite)
                .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                .padding(.horizontal, 16)
                .background(mode == .off ? Palette.panel : Palette.panelRaised, in: RoundedRectangle(cornerRadius: 14))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
