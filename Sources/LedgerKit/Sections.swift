import Foundation

/// Puts reminders in Reminders sections. EventKit can't, so on macOS the app
/// implements it with Apple's private ReminderKit framework
/// (`ReminderKitBridge`); here it is a protocol, so the decisions around it
/// can be tested anywhere.
public protocol SectionStore {
    /// The name of the section the reminder is in, or "" when it is in none.
    func sectionName(ofReminder handle: String) throws -> String
    /// Puts the reminder in the section with this name in its list,
    /// creating the section if the list doesn't have it.
    func place(reminder handle: String, inSection name: String) throws
}

/// An open reminder of a waiting issue, which belongs in its repo's
/// section.
public struct SectionPlacement: Equatable {
    public var handle: String
    public var key: String
    public var section: String
    /// The title in the section: the issue's title without `<repo>: `.
    public var title: String
    /// Still titled `<repo>: …`, so not placed yet: it is retitled once it
    /// is in its section.
    public var needsTitle: Bool
    /// Made in this sync, so known to be in no section.
    public var isNew: Bool

    public init(handle: String, key: String, section: String, title: String, needsTitle: Bool, isNew: Bool) {
        self.handle = handle
        self.key = key
        self.section = section
        self.title = title
        self.needsTitle = needsTitle
        self.isNew = isNew
    }
}

/// Every open reminder of a waiting issue, with the section it belongs in.
/// Reminders mirror the issues, so each sync checks all of them: one not
/// placed yet (titled `<repo>: …`, made in this sync, before sections, or
/// while placing failed) is put in its section, and one moved out of it by
/// hand is moved back.
public func sectionPlacements(desired: [DesiredReminder], existing: [ExistingReminder], created: Set<String>) -> [SectionPlacement] {
    let wanted = Dictionary(desired.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
    var seen = Set<String>()
    return existing.compactMap { reminder in
        guard !reminder.isCompleted, let want = wanted[reminder.key], let section = want.section,
              seen.insert(reminder.handle).inserted else { return nil }
        let needsTitle = reminder.title.hasPrefix(section + ": ") && reminder.title != want.sectionTitle
        return SectionPlacement(handle: reminder.handle, key: reminder.key, section: section,
                                title: want.sectionTitle, needsTitle: needsTitle,
                                isNew: created.contains(reminder.key))
    }
}

/// What putting reminders in their sections did, or would do.
public struct SectionOutcome: Equatable {
    /// The new title of each reminder now in its section, by handle.
    public var retitled: [String: String] = [:]
    /// The reminders put in their section for the first time, by key.
    public var placed: [String] = []
    /// The reminders moved back to their section from another one, or from
    /// none, by key.
    public var movedBack: [String] = []
    /// The first failure, if any; the rest were skipped and are tried again
    /// at the next sync.
    public var failure: String?

    /// How many reminders were changed: each one placed is retitled too.
    public var changes: Int { retitled.count + movedBack.count }

    public init() {}
}

/// Puts each reminder in its section, if it isn't there, and returns the
/// titles to set. With `apply` false it only reads, and returns what it
/// would do.
///
/// - A reminder made in this sync is placed right away; any other is read
///   first, and moved only when it is in another section or none. One
///   already in its section is left alone, so a sync changes nothing there.
/// - A reminder not placed yet loses its `<repo>: ` prefix once it is in its
///   section.
/// - The first failure stops the rest: they stay as they are, a reminder not
///   placed yet keeps its prefix, and the next sync tries again.
public func placeInSections(_ placements: [SectionPlacement], store: SectionStore, apply: Bool = true) -> SectionOutcome {
    var outcome = SectionOutcome()
    for placement in placements {
        do {
            let inSection = try !placement.isNew && store.sectionName(ofReminder: placement.handle) == placement.section
            if !inSection {
                if apply { try store.place(reminder: placement.handle, inSection: placement.section) }
                if placement.needsTitle { outcome.placed.append(placement.key) } else { outcome.movedBack.append(placement.key) }
            }
            if placement.needsTitle { outcome.retitled[placement.handle] = placement.title }
        } catch {
            outcome.failure = "\(placement.key): \(error.localizedDescription)"
            break
        }
    }
    return outcome
}

/// A section of the list, as Reminders shows it.
public struct ListSection: Equatable {
    public var id: String
    public var name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

/// Orders the sections of a list. A separate protocol from `SectionStore`,
/// so a macOS that can't order sections still has them.
public protocol SectionOrderStore {
    /// The list's sections in the order Reminders shows them; none when the
    /// list doesn't exist.
    func sections(inList name: String) throws -> [ListSection]
    /// Saves the order of the list's sections, by their IDs.
    func orderSections(inList name: String, ids: [String]) throws
}

/// The sections sorted by name: A to Z, ignoring case, numbers by value
/// (as the Finder sorts). Sections with the same name keep their order.
public func sortedSections(_ sections: [ListSection]) -> [ListSection] {
    sections.enumerated().sorted { a, b in
        switch a.element.name.localizedStandardCompare(b.element.name) {
        case .orderedAscending: return true
        case .orderedDescending: return false
        case .orderedSame: return a.offset < b.offset
        }
    }.map(\.element)
}

/// What sorting the sections did, or would do: the new order, by name, or
/// nil when they were sorted already.
public struct SectionSort: Equatable {
    public var sorted: [String]?
    public var failure: String?

    public init(sorted: [String]? = nil, failure: String? = nil) {
        self.sorted = sorted
        self.failure = failure
    }
}

/// Puts the list's sections in alphabetical order, saving only when they
/// are out of it, so a sorted list is never touched. With `apply` false it
/// only reads, and returns what it would do. A failure leaves the order as
/// it is.
public func sortSections(inList name: String, store: SectionOrderStore, apply: Bool = true) -> SectionSort {
    do {
        let sections = try store.sections(inList: name)
        let sorted = sortedSections(sections)
        guard sorted != sections else { return SectionSort() }
        if apply { try store.orderSections(inList: name, ids: sorted.map(\.id)) }
        return SectionSort(sorted: sorted.map(\.name))
    } catch {
        return SectionSort(failure: error.localizedDescription)
    }
}
