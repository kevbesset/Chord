import AppKit

/// Base row of the sidebar list: rounded background on hover, white card when active.
class SidebarRowCellView: NSTableCellView {
    var isActive = false { didSet { refreshState() } }
    /// The other panes of the split on screen: a light background, not the white card.
    var isSoftHighlighted = false { didSet { refreshState() } }
    private(set) var isHovered = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var wantsUpdateLayer: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    func refreshState() {
        needsDisplay = true
    }

    override func updateLayer() {
        guard let layer else { return }
        layer.cornerRadius = 8
        let dark = isDarkAppearance
        if isActive {
            layer.backgroundColor = (dark ? NSColor.white.withAlphaComponent(0.12) : NSColor.white).cgColor
            layer.shadowColor = NSColor.black.cgColor
            layer.shadowOpacity = dark ? 0 : 0.08
            layer.shadowRadius = 2
            layer.shadowOffset = CGSize(width: 0, height: -1)
        } else {
            let soft = isSoftHighlighted
                ? (dark ? NSColor.white.withAlphaComponent(0.08) : NSColor.white.withAlphaComponent(0.5))
                : NSColor.clear
            layer.backgroundColor = isHovered
                ? (dark ? NSColor.white.withAlphaComponent(0.06) : NSColor.black.withAlphaComponent(0.04)).cgColor
                : soft.cgColor
            layer.shadowOpacity = 0
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil))
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        refreshState()
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        refreshState()
    }
}

final class TabCellView: SidebarRowCellView, NSTextFieldDelegate {
    static let reuseID = NSUserInterfaceItemIdentifier("TabCell")

    /// The end of a rename: the name typed, or nil when Escape cancelled it, and whether
    /// a key ended it (Return or Escape) rather than a click elsewhere.
    struct RenameEnd {
        let name: String?
        let byKey: Bool
    }

    var onClose: (() -> Void)?
    var onToggleMute: (() -> Void)?
    var onStopSharing: (() -> Void)?
    var onRenameEnd: ((RenameEnd) -> Void)?
    /// The title is being edited in place, like Arc's.
    private(set) var isRenaming = false
    /// The title stops before the buttons; while renaming, the field takes the row.
    private var titleTrailing: NSLayoutConstraint!
    private var renameTrailing: NSLayoutConstraint!
    private let tile = FaviconTileView(size: 16)
    private let titleLabel = NSTextField(labelWithString: "")
    private let splitIcon = NSImageView(image: Theme.symbol("rectangle.split.2x1", size: 10) ?? NSImage())
    private lazy var closeButton = IconButton(symbol: "xmark", label: String(localized: "Close Tab (⌘W)", bundle: .chordUI), target: self, action: #selector(closeClicked), size: 20, pointSize: 9)
    /// Shown while the page plays sound or is muted, like Arc's: a click mutes it.
    private lazy var audioButton = IconButton(symbol: "speaker.wave.2.fill", label: String(localized: "Mute Tab", bundle: .chordUI), target: self, action: #selector(audioClicked), size: 20, pointSize: 10)
    /// Shown while the page shares a screen, a window or a tab (a click stops it), or
    /// while another page shares this tab.
    private lazy var sharingButton = IconButton(symbol: "rectangle.inset.filled.on.rectangle", label: String(localized: "Stop Sharing", bundle: .chordUI), target: self, action: #selector(sharingClicked), size: 20, pointSize: 10)

    init() {
        super.init(frame: .zero)
        identifier = Self.reuseID
        titleLabel.font = .systemFont(ofSize: 13)
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        splitIcon.contentTintColor = .tertiaryLabelColor
        splitIcon.toolTip = String(localized: "Split View", bundle: .chordUI)
        sharingButton.contentTintColor = .systemPurple
        for view in [tile, titleLabel, sharingButton, audioButton, splitIcon, closeButton] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            tile.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            tile.centerYAnchor.constraint(equalTo: centerYAnchor),
            titleLabel.leadingAnchor.constraint(equalTo: tile.trailingAnchor, constant: 10),
            titleLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            sharingButton.trailingAnchor.constraint(equalTo: audioButton.leadingAnchor, constant: -2),
            sharingButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            audioButton.trailingAnchor.constraint(equalTo: splitIcon.leadingAnchor, constant: -2),
            audioButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            splitIcon.trailingAnchor.constraint(equalTo: closeButton.leadingAnchor, constant: -2),
            splitIcon.centerYAnchor.constraint(equalTo: centerYAnchor),
            closeButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            closeButton.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        titleTrailing = titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: sharingButton.leadingAnchor, constant: -2)
        renameTrailing = titleLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8)
        titleTrailing.isActive = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func configure(tab: Tab, selected: Bool, inSplit: Bool) {
        // A recycled cell drops a rename in progress: the list starts it again.
        stopRenaming()
        tile.configure(url: tab.url, fallback: tab.displayTitle)
        titleLabel.stringValue = tab.displayTitle
        titleLabel.font = .systemFont(ofSize: 13, weight: selected ? .medium : .regular)
        titleLabel.textColor = selected ? .labelColor : .secondaryLabelColor
        toolTip = tab.url?.absoluteString
        setAccessibilityLabel(tab.displayTitle)
        splitIcon.isHidden = !inSplit
        // A pinned tab's × deletes it; ⌘W only unloads it.
        let closeLabel = tab.isPinned ? String(localized: "Delete Tab", bundle: .chordUI) : String(localized: "Close Tab (⌘W)", bundle: .chordUI)
        closeButton.toolTip = closeLabel
        closeButton.setAccessibilityLabel(closeLabel)
        let muted = tab.page?.isMuted == true
        audioButton.isHidden = !(muted || tab.page?.isAudible == true)
        audioButton.image = Theme.symbol(muted ? "speaker.slash.fill" : "speaker.wave.2.fill", size: 10)
        let audioLabel = muted ? String(localized: "Unmute Tab", bundle: .chordUI) : String(localized: "Mute Tab", bundle: .chordUI)
        audioButton.toolTip = audioLabel
        audioButton.setAccessibilityLabel(audioLabel)
        let sharing = tab.page?.isSharingScreen == true
        sharingButton.isHidden = !tab.isSharing
        sharingButton.isEnabled = sharing
        let sharingLabel = sharing ? String(localized: "Stop Sharing", bundle: .chordUI) : String(localized: "This tab is being shared", bundle: .chordUI)
        sharingButton.toolTip = sharingLabel
        sharingButton.setAccessibilityLabel(sharingLabel)
        isSoftHighlighted = inSplit && !selected
        isActive = selected
    }

    override func refreshState() {
        super.refreshState()
        closeButton.isHidden = isRenaming || !(isHovered || isActive)
    }

    // MARK: - Renaming

    /// Turns the title into a text field holding `text`, with `selection` selected (all
    /// of it by default).
    func beginRenaming(text: String, selection: NSRange? = nil) {
        guard let window else { return }
        isRenaming = true
        titleLabel.stringValue = text
        titleLabel.textColor = .labelColor
        titleLabel.isEditable = true
        titleLabel.isSelectable = true
        titleLabel.delegate = self
        titleLabel.lineBreakMode = .byClipping
        titleLabel.cell?.isScrollable = true
        titleTrailing.isActive = false
        renameTrailing.isActive = true
        // The buttons come back when the list shows the tab again (`configure`).
        for button in [audioButton, sharingButton] { button.isHidden = true }
        splitIcon.isHidden = true
        refreshState()
        layoutSubtreeIfNeeded()
        guard window.makeFirstResponder(titleLabel), let editor = titleLabel.currentEditor() else {
            stopRenaming()
            return
        }
        let length = (text as NSString).length
        if let selection, NSMaxRange(selection) <= length {
            editor.selectedRange = selection
        } else {
            editor.selectAll(nil)
        }
    }

    /// The text being typed and its selection, while renaming.
    var renameDraft: (text: String, selection: NSRange)? {
        guard isRenaming else { return nil }
        let editor = titleLabel.currentEditor()
        return (editor?.string ?? titleLabel.stringValue, editor?.selectedRange ?? NSRange(location: 0, length: 0))
    }

    /// Leaves the text field without saying anything (the cell is about to show another
    /// tab, or the list reloads). The caller shows the tab again (`configure`).
    func stopRenaming() {
        guard isRenaming else { return }
        isRenaming = false
        titleLabel.abortEditing()
        titleLabel.isEditable = false
        titleLabel.isSelectable = false
        titleLabel.delegate = nil
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.cell?.isScrollable = false
        renameTrailing.isActive = false
        titleTrailing.isActive = true
        refreshState()
    }

    private func finishRenaming(_ name: String?, byKey: Bool) {
        guard isRenaming else { return }
        let onRenameEnd = onRenameEnd
        stopRenaming()
        onRenameEnd?(RenameEnd(name: name, byKey: byKey))
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)):
            finishRenaming(textView.string, byKey: true)
        case #selector(NSResponder.cancelOperation(_:)):
            finishRenaming(nil, byKey: true)
        default:
            return false
        }
        return true
    }

    /// A click elsewhere keeps the name typed, like Finder.
    func controlTextDidEndEditing(_ notification: Notification) {
        finishRenaming(titleLabel.stringValue, byKey: false)
    }

    @objc private func closeClicked() { onClose?() }
    @objc private func audioClicked() { onToggleMute?() }
    @objc private func sharingClicked() { onStopSharing?() }
}

final class NewTabCellView: SidebarRowCellView {
    static let reuseID = NSUserInterfaceItemIdentifier("NewTabCell")

    init() {
        super.init(frame: .zero)
        identifier = Self.reuseID
        let icon = NSImageView(image: Theme.symbol("plus", size: 12, weight: .semibold) ?? NSImage())
        icon.contentTintColor = .secondaryLabelColor
        let label = NSTextField(labelWithString: String(localized: "New Tab", bundle: .chordUI))
        label.font = .systemFont(ofSize: 13)
        label.textColor = .secondaryLabelColor
        let shortcut = NSTextField(labelWithString: "⌘T")
        shortcut.font = .systemFont(ofSize: 11)
        shortcut.textColor = .tertiaryLabelColor
        for view in [icon, label, shortcut] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 16),
            label.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 10),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            shortcut.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            shortcut.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        setAccessibilityLabel(String(localized: "New Tab", bundle: .chordUI))
        setAccessibilityHelp("⌘T")
        setAccessibilityChildren([])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
}

final class HeaderCellView: NSTableCellView {
    static let reuseID = NSUserInterfaceItemIdentifier("HeaderCell")
    private let titleLabel = NSTextField(labelWithString: "")
    private let countLabel = NSTextField(labelWithString: "")

    init() {
        super.init(frame: .zero)
        identifier = Self.reuseID
        titleLabel.font = .systemFont(ofSize: 11, weight: .semibold)
        titleLabel.textColor = .secondaryLabelColor
        countLabel.font = .systemFont(ofSize: 11)
        countLabel.textColor = .tertiaryLabelColor
        for view in [titleLabel, countLabel] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            titleLabel.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -5),
            countLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            countLabel.firstBaselineAnchor.constraint(equalTo: titleLabel.firstBaselineAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func configure(title: String, count: Int) {
        titleLabel.stringValue = title.uppercased()
        countLabel.stringValue = count > 0 ? "\(count)" : ""
        // Read as one heading: "Today, 3 tabs".
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        setAccessibilityLabel(count > 0 ? String(localized: "\(title), tabs: \(count)", bundle: .chordUI) : title)
        setAccessibilityChildren([])
    }
}

final class SeparatorCellView: NSTableCellView {
    static let reuseID = NSUserInterfaceItemIdentifier("SeparatorCell")

    init() {
        super.init(frame: .zero)
        identifier = Self.reuseID
        let rule = makeRule()
        addSubview(rule)
        NSLayoutConstraint.activate([
            rule.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            rule.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            rule.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
}

/// A folder of pinned tabs: icon and name aligned with the tabs, and a chevron showing
/// whether it is open. A click opens or closes it.
final class FolderCellView: SidebarRowCellView {
    static let reuseID = NSUserInterfaceItemIdentifier("FolderCell")

    private let icon = NSImageView()
    private let nameLabel = NSTextField(labelWithString: "")
    private let chevron = NSImageView(image: Theme.symbol("chevron.right", size: 9, weight: .semibold) ?? NSImage())

    init() {
        super.init(frame: .zero)
        identifier = Self.reuseID
        icon.contentTintColor = .secondaryLabelColor
        nameLabel.font = .systemFont(ofSize: 13)
        nameLabel.textColor = .secondaryLabelColor
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        chevron.contentTintColor = .tertiaryLabelColor
        for view in [icon, nameLabel, chevron] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 16),
            nameLabel.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 10),
            nameLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            nameLabel.trailingAnchor.constraint(lessThanOrEqualTo: chevron.leadingAnchor, constant: -6),
            chevron.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            chevron.centerYAnchor.constraint(equalTo: centerYAnchor),
            chevron.widthAnchor.constraint(equalToConstant: 10),
            chevron.heightAnchor.constraint(equalToConstant: 10),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func configure(folder: Folder, expanded: Bool) {
        nameLabel.stringValue = folder.name
        toolTip = folder.name
        setAccessibilityLabel(String(localized: "Folder \(folder.name)", bundle: .chordUI))
        setExpanded(expanded)
    }

    func setExpanded(_ expanded: Bool) {
        icon.image = Theme.symbol(expanded ? "folder" : "folder.fill", size: 12)
        chevron.image = Theme.symbol(expanded ? "chevron.down" : "chevron.right", size: 9, weight: .semibold)
    }
}
