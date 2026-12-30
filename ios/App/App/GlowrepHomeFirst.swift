import SwiftUI
import UserNotifications

// MARK: - Home vor dem ersten Training (Entwurf A, Jonas 2026-12-26)
// Groß das Training, darunter was celado noch fehlt. Schlaf, Erholung und Belastung erst, wenn es Werte gibt.
struct HomeFirstDays<Main: View, Scores: View>: View {
    let info: HomeTodayInfo
    @ObservedObject var train: HomeTraining
    let weg: NowWeg?                 // Gewicht und Ziel: schon vor dem ersten Training sichtbar (KI-Tester 2026-12-28)
    let goal: () -> Void
    let scored: Bool
    let open: () -> Void
    @ViewBuilder let main: () -> Main
    @ViewBuilder let scores: () -> Scores
    @AppStorage(GlowrepHealth.askedKey) private var asked = false
    @AppStorage(NowNotes.trainKey) private var remind = true
    @State private var allowed = false
    @Environment(\.scenePhase) private var phase

    var body: some View {
        VStack(alignment: .leading, spacing: HomeTile.gap) {
            Button(action: open) {
                PictureTile(title: title, sub: sub, height: 150) { HomeTray(picture: info.picture) }
            }
            .buttonStyle(TilePress())
            main()
            if let w = weg, w.weight {
                LineCard {
                    Button(action: goal) {
                        LineRow(title: "Gewicht", sub: w.sub, symbol: "scalemass", chevron: true) {
                            Text("\(ProfileEditor.fmt(w.value))\u{00A0}kg").foregroundStyle(.primary).monospacedDigit().fixedSize()
                        }
                    }
                    .buttonStyle(TilePress())
                    .accessibilityHint("Öffnet Ziel und Gewicht")
                }
            }
            HomeSectionTitle(text: "Damit celado dich kennt").padding(.top, 10)
            LineCard {
                link("Apple Health verbinden", asked ? "Verbunden, du kannst die Freigaben ändern" : "Schlaf, Puls und Sport kommen dann von selbst", "heart", asked) { HealthSetup() }
                RowLine()
                link("Erinnerung ans Training", allowed && remind ? "Bevor dein Training beginnt" : "Noch aus", "bell", allowed && remind) { ReminderSettings() }
                RowLine()
                link(train.sportLine.isEmpty ? "Anderer Sport" : "Anderer Sport eingetragen", train.sportLine.isEmpty ? "celado plant dein Training drumherum" : train.sportLine, "figure.run", !train.sportLine.isEmpty) { SportsPage() }
            }
            if scored { scores() } else { SmallPrint("Schlaf, Erholung und Belastung erscheinen hier, sobald Werte da sind.") }
        }
        .task(id: phase) {
            let s = await UNUserNotificationCenter.current().notificationSettings()
            allowed = s.authorizationStatus == .authorized || s.authorizationStatus == .provisional
        }
    }

    private var training: Bool { train.dayKey != nil }
    private var title: String { training ? "Dein erstes Training" : info.title }
    private var sub: String {
        guard training else { return info.info }
        let n: Int = train.exercises.count
        return n == 0 ? info.info : n == 1 ? "Eine Übung" : "\(n)\u{00A0}Übungen"
    }

    private func link<P: View>(_ title: String, _ sub: String, _ symbol: String, _ done: Bool, @ViewBuilder page: @escaping () -> P) -> some View {
        NavigationLink { page() } label: {
            LineRow(title: title, sub: sub, symbol: symbol) {
                if done {
                    Image(systemName: "checkmark.circle.fill").font(.title2).foregroundStyle(Glow.ink).accessibilityLabel("Erledigt")
                } else {
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary).accessibilityHidden(true)
                }
            }
        }
        .buttonStyle(TilePress())
    }
}
