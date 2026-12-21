import UIKit

// Native Buttons unten in der Übungs-Ansicht ("Nächste Übung", "Fertig", "Zurück" …).
// Die Web-App meldet, welche Buttons gerade da sind; iOS zeichnet sie hier nativ
// (ab iOS 26 im Liquid-Glass-Stil). Ein Tipp löst den passenden Button in der Web-App aus.

struct WebButton: Equatable {
    let label: String
    let icon: String
    let kind: String   // pri, sec, danger, icon
    let disabled: Bool

    init?(_ any: Any) {
        guard let d = any as? [String: Any] else { return nil }
        label = d["label"] as? String ?? ""
        icon = d["icon"] as? String ?? ""
        kind = d["kind"] as? String ?? "sec"
        disabled = d["disabled"] as? Bool ?? false
    }
}

final class GlassButtonBar: UIView {
    var onTap: ((Int) -> Void)?
    private(set) var items: [WebButton] = []
    private var buttons: [UIButton] = []
    private let haptics = UIImpactFeedbackGenerator(style: .light)

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        alpha = 0
        isHidden = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    private var hiding = false

    func update(_ newItems: [WebButton]) {
        if newItems.isEmpty {
            guard !isHidden, !hiding else { return }
            hiding = true
            UIView.animate(withDuration: 0.25, delay: 0, options: [.beginFromCurrentState]) {
                self.alpha = 0
                self.transform = CGAffineTransform(translationX: 0, y: 24)
            } completion: { _ in
                guard self.hiding else { return }
                self.hiding = false
                self.isHidden = true
                self.items = []
                self.rebuild()
            }
            return
        }
        hiding = false
        if newItems != items { items = newItems; rebuild() }
        if isHidden { isHidden = false; alpha = 0; transform = CGAffineTransform(translationX: 0, y: 24) }
        if alpha < 1 || transform != .identity {
            UIView.animate(withDuration: 0.45, delay: 0, usingSpringWithDamping: 0.85, initialSpringVelocity: 0,
                           options: [.beginFromCurrentState, .allowUserInteraction]) {
                self.alpha = 1
                self.transform = .identity
            }
        }
    }

    private func rebuild() {
        buttons.forEach { $0.removeFromSuperview() }
        buttons = items.enumerated().map { index, item in
            let button = UIButton(configuration: Self.configuration(for: item))
            button.isEnabled = !item.disabled
            button.accessibilityLabel = item.label.isEmpty ? "Zurück" : item.label
            if item.kind == "pri" { button.tintColor = .systemBlue }
            button.addAction(UIAction { [weak self] _ in
                self?.haptics.impactOccurred()
                self?.onTap?(index)
            }, for: .touchUpInside)
            addSubview(button)
            return button
        }
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // Wie in der Web-App: runde Icon-Buttons 52 pt breit, Text-Buttons teilen sich den Rest, 10 pt Abstand
        let gap: CGFloat = 10, iconWidth: CGFloat = 52
        let icons = items.filter { $0.kind == "icon" }.count
        let texts = max(1, items.count - icons)
        let textWidth = (bounds.width - CGFloat(icons) * iconWidth - CGFloat(max(0, items.count - 1)) * gap) / CGFloat(texts)
        var x: CGFloat = 0
        for (button, item) in zip(buttons, items) {
            let w = item.kind == "icon" ? iconWidth : textWidth
            button.frame = CGRect(x: x, y: 0, width: w, height: bounds.height)
            x += w + gap
        }
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        buttons.contains { !$0.isHidden && $0.frame.contains(point) }
    }

    private static func configuration(for item: WebButton) -> UIButton.Configuration {
        var config: UIButton.Configuration
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            config = item.kind == "pri" ? .prominentGlass() : .glass()
        } else {
            config = legacy(item)
        }
        #else
        config = legacy(item)
        #endif
        config.cornerStyle = .capsule
        if item.kind == "danger" { config.baseForegroundColor = .systemRed }
        if item.kind == "icon" || !item.icon.isEmpty {
            config.image = UIImage(systemName: item.icon.isEmpty ? "chevron.left" : item.icon,
                                   withConfiguration: UIImage.SymbolConfiguration(textStyle: .body).applying(UIImage.SymbolConfiguration(weight: .semibold)))
        }
        if !item.label.isEmpty {
            var title = AttributedString(item.label)
            // Dynamic Type: wächst mit der eingestellten Schriftgröße (Basis 17 pt)
            title.font = UIFontMetrics(forTextStyle: .body).scaledFont(for: .systemFont(ofSize: 17, weight: .semibold), maximumPointSize: 28)
            config.attributedTitle = title
        }
        return config
    }

    // Vor iOS 26 (oder älterem Xcode): normale iOS-Buttons
    private static func legacy(_ item: WebButton) -> UIButton.Configuration {
        switch item.kind {
        case "pri": return .filled()
        case "danger": return .tinted()
        default: return .gray()
        }
    }
}
