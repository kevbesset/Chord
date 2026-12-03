import Foundation

struct TabSnapshot: Codable {
    var id: UUID
    var url: URL?
    var title: String
    /// For pinned tabs and favorites: the page they were pinned on. Missing in older
    /// sessions, where it is the tab's own URL.
    var pinnedURL: URL?
    var pinnedTitle: String?
    /// When the tab was last shown, for the archive. Missing in older sessions.
    var lastActive: Date?
    /// The name the user gave the tab. Missing when it shows the page's title.
    var customTitle: String?
}

/// A tab of the archive: closed with ⌘W, or left unused (see `ChordSettings.archiveAfter`).
struct ArchivedTabSnapshot: Codable {
    var tab: TabSnapshot
    var spaceID: UUID
    var date: Date
}

struct FolderSnapshot: Codable {
    var id: UUID
    var name: String
    var isExpanded: Bool
    var items: [PinnedSnapshot]
}

enum PinnedSnapshot: Codable {
    case tab(TabSnapshot)
    case folder(FolderSnapshot)
}

struct SpaceSnapshot: Codable {
    var id: UUID
    var name: String
    var colorHex: String
    /// Every pinned tab, flattened. Read only when `pinnedTree` is missing (version 1 and 2).
    var pinned: [TabSnapshot]
    var today: [TabSnapshot]
    var selectedTabID: UUID?
    /// Added in version 2.
    var split: [UUID]?
    /// Added in version 3: pinned tabs with their folders.
    var pinnedTree: [PinnedSnapshot]?
    /// Added in version 3.
    var profileID: String?
    /// Added in version 4: the Space's emoji.
    var icon: String?
}

struct SessionSnapshot: Codable {
    /// 4: each profile is a session of its own (cookies, storage), not only favorites.
    static let currentVersion = 4
    var version: Int = SessionSnapshot.currentVersion
    var spaces: [SpaceSnapshot]
    var activeSpaceID: UUID
    /// Version 2: favorites shared by every Space. Read as the default profile's.
    var favorites: [TabSnapshot]?
    /// Added in version 3: favorites by profile.
    var profileFavorites: [String: [TabSnapshot]]?
    /// Added in version 4: where each profile's address bar sits, when it chose.
    var profileAddressBarOnTop: [String: Bool]?
    /// Added in version 4: the archived tabs, newest first.
    var archive: [ArchivedTabSnapshot]?
}

/// Saves and restores Spaces and tabs as a small JSON file.
public final class SessionStore {
    let fileURL: URL

    public init(directory: URL) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        fileURL = directory.appendingPathComponent("session.json")
    }

    func load() -> SessionSnapshot? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        return try? JSONDecoder().decode(SessionSnapshot.self, from: data)
    }

    func save(_ snapshot: SessionSnapshot) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(snapshot) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}

extension Tab {
    /// A tab of an older session, which did not keep when tabs were last shown, counts as
    /// shown now: the archive starts counting from this launch.
    convenience init(snapshot: TabSnapshot, section: TabSection) {
        self.init(id: snapshot.id, url: snapshot.url, title: snapshot.title, section: section,
                  lastSelected: snapshot.lastActive ?? Date(),
                  pinnedURL: snapshot.pinnedURL, pinnedTitle: snapshot.pinnedTitle,
                  customTitle: snapshot.customTitle.flatMap { $0.isEmpty ? nil : $0 })
    }

    var snapshot: TabSnapshot {
        TabSnapshot(id: id, url: url, title: title, pinnedURL: pinnedURL, pinnedTitle: pinnedTitle,
                    lastActive: lastSelected == .distantPast ? nil : lastSelected, customTitle: customTitle)
    }
}

extension PinnedItem {
    init(snapshot: PinnedSnapshot) {
        switch snapshot {
        case .tab(let tab):
            self = .tab(Tab(snapshot: tab, section: .pinned))
        case .folder(let folder):
            self = .folder(Folder(id: folder.id, name: folder.name, isExpanded: folder.isExpanded,
                                  items: folder.items.map(PinnedItem.init(snapshot:))))
        }
    }

    var snapshot: PinnedSnapshot {
        switch self {
        case .tab(let tab):
            return .tab(tab.snapshot)
        case .folder(let folder):
            return .folder(FolderSnapshot(id: folder.id, name: folder.name, isExpanded: folder.isExpanded,
                                          items: folder.items.map(\.snapshot)))
        }
    }
}

extension Space {
    convenience init(snapshot: SpaceSnapshot) {
        let pinned = snapshot.pinnedTree?.map(PinnedItem.init(snapshot:))
            ?? snapshot.pinned.map { .tab(Tab(snapshot: $0, section: .pinned)) }
        self.init(
            id: snapshot.id,
            name: snapshot.name,
            colorHex: snapshot.colorHex,
            icon: snapshot.icon,
            profileID: snapshot.profileID ?? Space.defaultProfile,
            pinnedItems: pinned,
            today: snapshot.today.map { Tab(snapshot: $0, section: .today) },
            selectedTabID: snapshot.selectedTabID,
            split: snapshot.split ?? []
        )
    }

    var snapshot: SpaceSnapshot {
        SpaceSnapshot(
            id: id,
            name: name,
            colorHex: colorHex,
            pinned: pinned.map(\.snapshot),
            today: today.map(\.snapshot),
            selectedTabID: selectedTabID,
            split: split.isEmpty ? nil : split,
            pinnedTree: pinnedItems.map(\.snapshot),
            profileID: profileID,
            icon: icon
        )
    }
}
