import Foundation

/// Diff between the children previously cached for a container and a fresh listing.
public enum FinderChanges {
    public static func diff(previous: [FinderItemRecord], fresh: [FinderItemRecord])
        -> (updated: [FinderItemRecord], deleted: [String]) {
        let previousById = Dictionary(previous.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
        let freshById = Dictionary(fresh.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
        let updated = fresh.filter { previousById[$0.id] != $0 }
        let deleted = previousById.keys.filter { freshById[$0] == nil }.sorted()
        return (updated, deleted)
    }
}
