import SwiftUI

// MARK: - Zahlen zu dir (Jonas 2026-12-25, Entwurf G3)
// Alter und Größe bleiben auf dem iPhone (UserDefaults). Das Gewicht geht wie bisher über das Feld #gaIn in die Einrichtung.

enum BodyFacts {
    static let birthKey = "glowrep.birthYear", heightKey = "glowrep.height"
    private static var year: Int { Calendar.current.component(.year, from: Date()) }
    // Selbst eingetragen, gilt nur, wenn Apple Health kein Geburtsdatum hat
    static var age: Int? {
        let b: Int = UserDefaults.standard.integer(forKey: birthKey)
        return b > 1900 && year - b >= 10 ? year - b : nil
    }
    static func setAge(_ a: Int) { UserDefaults.standard.set(year - a, forKey: birthKey) }
    static var height: Double? {
        let h: Double = UserDefaults.standard.double(forKey: heightKey)
        return h >= 100 && h <= 230 ? h : nil
    }
    static func setHeight(_ h: Double) { UserDefaults.standard.set(h, forKey: heightKey) }
    static func bmi(_ kg: Double) -> Double? { height.map { kg / ($0 / 100 * $0 / 100) } }
}

struct BodyIntro: View {
    let kg: Double
    @EnvironmentObject var engine: GlowrepEngine
    @ObservedObject private var coach = GlowrepCoach.shared
    @AppStorage(MuscleFigure.key) private var figure = "auto"
    @State private var age: Int?
    @State private var height: Double?
    @State private var weight: Double?
    @State private var typing: Field?
    @State private var text = ""
    @State private var busy = false
    @State private var note = ""

    private enum Field: String { case age, height, weight }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: HomeTile.gap) {
                PageSay(fact: "Ein paar Zahlen zu dir.", meaning: "Damit schätzt celado deine ersten Gewichte.")
                StepTile(value: age.map(String.init) ?? "", unit: "Jahre", step: { n in setAge((age ?? 30) + (age == nil ? 0 : n)) }, hint: "Öffnet die Eingabe", edit: { open(.age) })
                StepTile(value: height.map(ProfileEditor.fmt) ?? "", unit: "cm groß", step: { n in setHeight((height ?? 175) + (height == nil ? 0 : Double(n))) }, hint: "Öffnet die Eingabe", edit: { open(.height) })
                StepTile(value: weight.map(ProfileEditor.fmt) ?? "", unit: "kg", step: { n in setWeight((weight ?? 75) + (weight == nil ? 0 : Double(n) * 0.5)) }, hint: "Öffnet die Eingabe", edit: { open(.weight) })
                Picker("Figur in der App", selection: $figure) {
                    Text("Mann").tag("m")
                    Text("Frau").tag("w")
                    Text("Neutral").tag("auto")
                }
                .modifier(SegmentStyle())
                Button(busy ? "Einen Moment" : "Aus Apple Health übernehmen") { Task { await fromHealth() } }
                    .buttonStyle(PlainLinkStyle()).disabled(busy)
                if !note.isEmpty { SmallPrint(note) }
                SmallPrint("Alter und Größe bleiben auf diesem iPhone. Nur das Gewicht braucht celado zum Weitermachen.")
            }
            .padding(.horizontal, 16).padding(.bottom, 24)
            .readableWidth()
        }
        .background(Glow.bg.ignoresSafeArea())
        .onAppear {
            guard weight == nil else { return }
            age = coach.age()
            height = BodyFacts.height
            weight = kg >= 30 ? kg : nil
        }
        .alert(typing == .age ? "Wie alt bist du?" : typing == .height ? "Wie groß bist du in cm?" : "Wie viel wiegst du in kg?",
               isPresented: Binding(get: { typing != nil }, set: { if !$0 { typing = nil } })) {
            TextField(typing == .age ? "30" : typing == .height ? "175" : "75", text: $text).keyboardType(.decimalPad)
            Button("Abbrechen", role: .cancel) {}
            Button("Übernehmen", action: take)
        }
    }

    private func open(_ f: Field) {
        text = f == .age ? age.map(String.init) ?? "" : (f == .height ? height : weight).map(ProfileEditor.fmt) ?? ""
        typing = f
    }

    private func take() {
        guard let v = ProfileEditor.num(text), let f = typing else { return }
        switch f {
        case .age: if v >= 10, v <= 100 { setAge(Int(v)) } else { note = "Bitte ein Alter zwischen 10 und 100 eingeben." }
        case .height: if v >= 100, v <= 230 { setHeight(v) } else { note = "Bitte eine Größe zwischen 100 und 230\u{00A0}cm eingeben." }
        case .weight: if v >= 30, v <= 250 { setWeight(v) } else { note = "Bitte ein Gewicht zwischen 30 und 250\u{00A0}kg eingeben." }
        }
    }

    private func setAge(_ a: Int) { age = min(100, max(10, a)); BodyFacts.setAge(age ?? a); note = "" }
    private func setHeight(_ h: Double) { height = min(230, max(100, h)); BodyFacts.setHeight(height ?? h); note = "" }
    private func setWeight(_ w: Double) {
        let v: Double = min(250, max(30, (w * 10).rounded() / 10))
        weight = v
        note = ""
        engine.js("(function(){var e=document.getElementById('gaIn');if(e)e.value='\(v)';})()")
    }

    private func fromHealth() async {
        busy = true
        defer { busy = false }
        await coach.askAgain()
        let w = await coach.bodyMass()
        if let a = coach.healthAge() { age = a }
        if let w, w.1 >= 30, w.1 <= 250 { setWeight(w.1) }
        if w == nil { note = "In Apple Health habe ich kein Gewicht gefunden. Trag es bitte selbst ein." }
    }
}
