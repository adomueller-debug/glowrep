import SwiftUI

// „Gut zu wissen“ (Jonas 2026-12-24, Entwurf celado/fakten): eine ruhige Zeile auf Home, passende Fakten auf den
// Detailseiten und ein Satz in der langen Satzpause. Sammlung und Auswahlregeln: GlowrepFactData.swift.
// Alles bleibt auf dem Gerät (UserDefaults): welche Fakten schon dran waren und welche Themen nicht interessieren.

@MainActor
final class FactStore: ObservableObject {
    static let shared = FactStore()

    @Published private(set) var today: Fact?
    @Published private(set) var read: [String: Int]         // im Blatt geöffnet: Tagesnummer
    private(set) var context = FactContext()
    private var seen: [String: Int]
    private var hidden: Set<String>
    private var less: [String: Int]
    private var pauseDone: Set<String> = []
    private let d = UserDefaults.standard

    private init() {
        read = d.dictionary(forKey: "celado.fact.read") as? [String: Int] ?? [:]
        seen = d.dictionary(forKey: "celado.fact.seen") as? [String: Int] ?? [:]
        hidden = Set(d.stringArray(forKey: "celado.fact.hidden") ?? [])
        less = d.dictionary(forKey: "celado.fact.less") as? [String: Int] ?? [:]
    }

    // Fortlaufende Tagesnummer im Kalender des Geräts (Sommerzeit zählt nicht als eigener Tag)
    static var day: Int {
        let cal = Calendar.current
        let start = cal.date(from: DateComponents(year: 2026, month: 1, day: 1)) ?? .distantPast
        return cal.dateComponents([.day], from: start, to: cal.startOfDay(for: Date())).day ?? 0
    }

    // Home ruft das mit dem Stand des Tages auf. Der Fakt bleibt den ganzen Tag derselbe.
    func refresh(_ c: FactContext) {
        if c != context { context = c }
        let day = Self.day
        if d.integer(forKey: "celado.fact.day") == day, let id = d.string(forKey: "celado.fact.today"),
           let f = Fact.all.first(where: { $0.id == id }), !hidden.contains(id) {
            if today != f { today = f }
            return
        }
        choose(day)
    }

    private func choose(_ day: Int) {
        guard let f = FactRules.pick(Fact.home, context, day: day, seen: seen, hidden: hidden, less: less) else { today = nil; return }
        d.set(day, forKey: "celado.fact.day")
        d.set(f.id, forKey: "celado.fact.today")
        mark(f.id, day)
        today = f
    }

    private func mark(_ key: String, _ day: Int) {
        seen[key] = day
        d.set(seen, forKey: "celado.fact.seen")
    }

    func opened(_ f: Fact) {
        read[f.id] = Self.day
        d.set(read, forKey: "celado.fact.read")
    }

    // Diesen Fakt nie wieder, sein Thema seltener
    func dislike(_ f: Fact) {
        hidden.insert(f.id)
        less[f.topic.rawValue, default: 0] += 1
        d.set(Array(hidden), forKey: "celado.fact.hidden")
        d.set(less, forKey: "celado.fact.less")
        if today == f { choose(Self.day) } else { objectWillChange.send() }
    }

    // Detailseite: ein neuer Fakt zum Thema (nicht der von Home) und der zuletzt gelesene
    func page(_ topics: [FactTopic]) -> [Fact] {
        let pool = Fact.all.filter { topics.contains($0.topic) && !hidden.contains($0.id) }
        let day = Self.day
        let new = FactRules.pick(pool.filter { read[$0.id] == nil && $0 != today }, context, day: day / 3, seen: [:], hidden: hidden, less: [:])
        let old = pool.filter { read[$0.id] != nil && $0 != new }.max { (read[$0.id] ?? 0, $0.id) < (read[$1.id] ?? 0, $1.id) }
        return [new, old].compactMap { $0 }
    }

    // Höchstens ein Satz je Übung und Tag, auch wenn der Trainings-Dialog zwischendurch zu war
    func pause(_ ex: String, name: String) -> Fact? {
        let day = Self.day
        guard pauseDone.insert("\(day)|\(ex)").inserted, let f = FactRules.pause(name, day: day, seen: seen, hidden: hidden) else { return nil }
        mark("p|" + f.id, day)
        return f
    }
}

// MARK: - Zeile

struct FactLine: View {
    let label: String
    let title: String

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "lightbulb")
                .font(.system(size: 18, weight: .regular))
                .foregroundStyle(.secondary)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(label).font(.subheadline).foregroundStyle(.secondary)
                Text(FactRules.glue(title)).font(.body.weight(.medium)).foregroundStyle(.primary)
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .frame(minHeight: 60)
        .background(HomeTile.card, in: RoundedRectangle(cornerRadius: HomeTile.radius, style: .continuous))
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label): \(title)")
        .accessibilityAddTraits(.isButton)
    }
}

// Eine Zeile am Tag, unter den Kacheln
struct HomeFactRow: View {
    let context: FactContext
    @ObservedObject private var store = FactStore.shared
    @State private var open: Fact?

    var body: some View {
        VStack(spacing: 0) {
            if let f = store.today {
                Button { open = f } label: { FactLine(label: "Gut zu wissen", title: f.title) }
                    .buttonStyle(.plain)
            }
        }
        .onAppear { store.refresh(context) }
        .onChange(of: context) { _, c in store.refresh(c) }
        .modifier(FactSheetHost(open: $open))
    }
}

// Detailseiten Schlaf, Erholung, Belastung, Training und Zielgewicht
struct FactRows: View {
    let topics: [FactTopic]
    @ObservedObject private var store = FactStore.shared
    @State private var open: Fact?

    var body: some View {
        let list = store.page(topics)
        VStack(spacing: 10) {
            ForEach(list) { f in
                Button { open = f } label: {
                    FactLine(label: store.read[f.id] == nil ? "Gut zu wissen" : "Schon gelesen", title: f.title)
                }
                .buttonStyle(.plain)
            }
        }
        .modifier(FactSheetHost(open: $open))
    }
}

struct FactSheetHost: ViewModifier {
    @Binding var open: Fact?
    func body(content: Content) -> some View {
        // „Gelesen“ erst beim Schließen merken: sonst tauscht die Seite dahinter die Zeile unter dem offenen Blatt
        content.sheet(item: $open) { f in
            FactSheet(fact: f)
                .onDisappear { FactStore.shared.opened(f) }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
    }
}

// MARK: - Blatt

struct FactSheet: View {
    let fact: Fact
    @Environment(\.dismiss) private var dismiss
    @State private var smooth: String?     // „Für dich heute“, von Apple KI natürlicher formuliert (gleiche Zahlen)

    private var mine: String? {
        FactRules.personal(fact, FactStore.shared.context) { CoachMath.clock($0) }
    }

    var body: some View {
        let own = mine
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(FactRules.glue(fact.title)).font(.title2.weight(.bold))
                            .accessibilityAddTraits(.isHeader)
                        Text(FactRules.glue(fact.text)).font(.body).foregroundStyle(.secondary)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    card {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(own == nil ? "So nutzt du das" : "Für dich heute").font(.headline)
                            Text(FactRules.glue(smooth ?? own ?? fact.tip)).font(.body)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if let url = URL(string: fact.url) {
                        Link(destination: url) {
                            card {
                                HStack(spacing: 12) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Quelle").font(.subheadline).foregroundStyle(.secondary)
                                        Text(FactRules.glue(fact.source)).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                                    }
                                    .multilineTextAlignment(.leading)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    Image(systemName: "arrow.up.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                                        .accessibilityHidden(true)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Öffnet die Studie im Browser")
                    }
                    VStack(spacing: 4) {
                        if CeladoAI.available {
                            Button("Frag celado dazu") { ask() }.buttonStyle(NowPrimaryStyle())
                        }
                        Button { FactStore.shared.dislike(fact); dismiss() } label: {
                            Text("Interessiert mich nicht").font(.subheadline.weight(.semibold)).foregroundStyle(Glow.ink)
                                .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Zeigt diesen Fakt nicht mehr und das Thema seltener")
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
            .background(Glow.bg.ignoresSafeArea())
            .navigationTitle("Gut zu wissen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } } }
        }
        .task {
            guard let own, let t = await CeladoAI.rephrase(own) else { return }
            smooth = t
        }
    }

    private func card<V: View>(@ViewBuilder _ content: () -> V) -> some View {
        content()
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .background(HomeTile.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    // Der geprüfte Text geht mit in die Frage: die KI erklärt ihn, statt selbst Studien zu nennen
    private func ask() {
        let q = "Was heißt das für mich? \(fact.title). \(fact.text)"
        dismiss()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(650))   // erst wenn dieses Blatt zu ist, geht das nächste auf
            CeladoRoute.shared.go(.ask(q))
        }
    }
}

// MARK: - Satzpause

// Ein Satz über der Restzeit, in derselben Leiste
struct RestFact: View {
    let text: String
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: "lightbulb").font(.subheadline).foregroundStyle(.secondary).accessibilityHidden(true)
            Text(FactRules.glue(text)).font(.subheadline).foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Gut zu wissen: \(text)")
    }
}
