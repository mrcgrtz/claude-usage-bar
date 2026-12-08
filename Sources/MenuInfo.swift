import AppKit

// MARK: - Menu info

/// Information in the menu shows as small text in a view of its own, so it doesn't look dimmed and doesn't highlight.
@MainActor
extension NSMenu {
    func addInfo(_ text: String) {
        addInfo(view: Self.infoLabel(text))
    }

    /// Rows of a name and a value, in two columns.
    func addInfo(rows: [(String, String)]) {
        let grid = NSGridView(views: rows.map { [Self.infoLabel($0.0), Self.infoLabel($0.1)] })
        grid.columnSpacing = 16
        grid.rowSpacing = 2
        addInfo(view: grid)
    }

    private func addInfo(view content: NSView) {
        content.translatesAutoresizingMaskIntoConstraints = false
        let view = NSView()
        view.addSubview(content)
        // The leading inset lines the text up with the titles of the other items.
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 14),
            content.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -14),
            content.topAnchor.constraint(equalTo: view.topAnchor, constant: 3),
            content.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -3)
        ])
        view.frame.size = view.fittingSize
        let entry = NSMenuItem()
        entry.view = view
        addItem(entry)
    }

    private static func infoLabel(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .menuFont(ofSize: NSFont.smallSystemFontSize)
        label.textColor = .labelColor
        return label
    }
}
