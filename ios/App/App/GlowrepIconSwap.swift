import SwiftUI

// Ein Symbol tauscht seinen Platz mit einem anderen (Abspielen und Pause, Kreis und Haken). iPhone und Uhr.
// Das alte wird weich, klein und blass, das neue kommt genauso herein. „Bewegung reduzieren“ blendet nur um.
// Über ForEach statt .id: So behält das gehende Symbol seinen alten Stand, solange es ausblendet.
struct IconSwap<Key: Hashable, Icon: View>: View {
    let key: Key
    @ViewBuilder let icon: (Key) -> Icon
    @Environment(\.accessibilityReduceMotion) private var calm

    init(_ key: Key, @ViewBuilder icon: @escaping (Key) -> Icon) {
        self.key = key
        self.icon = icon
    }

    var body: some View {
        ZStack {
            ForEach([key], id: \.self) { k in
                icon(k).transition(IconSwapMove(calm: calm))
            }
        }
        .animation(.easeOut(duration: 0.2), value: key)
    }
}

struct IconSwapMove: Transition {
    let calm: Bool
    func body(content: Content, phase: TransitionPhase) -> some View {
        let away: Bool = !phase.isIdentity
        content
            .blur(radius: away && !calm ? 4 : 0)
            .scaleEffect(away && !calm ? 0.8 : 1)
            .opacity(away ? 0 : 1)
    }
}
