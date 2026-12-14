import AppKit

// MARK: - Menu info

/// Information in the menu shows as small text in a view of its own, so it doesn't look dimmed and doesn't highlight.
@MainActor
extension NSMenu {
    func addInfo(_ text: String) {
        addInfo(view: Self.infoLabel(text), text: text)
    }

    /// Rows of a name and a value, in two columns. Each row is an item of its own,
    /// so that VoiceOver reads the rows one by one, but the columns line up across the items.
    func addInfo(rows: [(String, String)]) {
        let labels = rows.map { (Self.infoLabel($0.0), Self.infoLabel($0.1)) }
        let nameWidth = labels.map(\.0.fittingSize.width).max() ?? 0
        for (index, ((name, value), row)) in zip(labels, rows).enumerated() {
            let stack = NSStackView(views: [name, value])
            stack.spacing = 16
            name.widthAnchor.constraint(equalToConstant: ceil(nameWidth)).isActive = true
            // 2 points between the rows, as in a grid, and 3 points above and below all rows.
            addInfo(
                view: stack, text: "\(row.0): \(row.1)",
                top: index == 0 ? 3 : 1, bottom: index == rows.count - 1 ? 3 : 1
            )
        }
    }

    /// The title is not visible, because the item has a view, but VoiceOver reads it.
    private func addInfo(view content: NSView, text: String, top: CGFloat = 3, bottom: CGFloat = 3) {
        content.translatesAutoresizingMaskIntoConstraints = false
        let view = NSView()
        view.addSubview(content)
        // The leading inset lines the text up with the titles of the other items.
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 14),
            content.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -14),
            content.topAnchor.constraint(equalTo: view.topAnchor, constant: top),
            content.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -bottom)
        ])
        view.frame.size = view.fittingSize
        view.setAccessibilityElement(true)
        view.setAccessibilityRole(.staticText)
        view.setAccessibilityLabel(text)
        let entry = NSMenuItem(title: text, action: nil, keyEquivalent: "")
        entry.view = view
        addItem(entry)
    }

    private static func infoLabel(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .menuFont(ofSize: NSFont.smallSystemFontSize)
        label.textColor = .labelColor
        // The item reads the whole row, so the labels themselves stay hidden from VoiceOver.
        label.setAccessibilityElement(false)
        return label
    }
}
