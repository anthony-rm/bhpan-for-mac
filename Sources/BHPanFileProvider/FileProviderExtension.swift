import Foundation
import FileProvider
import UniformTypeIdentifiers
import BHPanCore

// Entry point in this target is `_NSExtensionMain` (see Package.swift linker settings);
// main.swift only exists because SwiftPM requires a source file at that path.

enum FPAction {
    static let download = "com.anthonyrm.bhpan.action.download"
    static let evict = "com.anthonyrm.bhpan.action.evict"
    static let pin = "com.anthonyrm.bhpan.action.pin"
    static let unpin = "com.anthonyrm.bhpan.action.unpin"
    static let favoriteAdd = "com.anthonyrm.bhpan.action.favoriteAdd"
    static let favoriteRemove = "com.anthonyrm.bhpan.action.favoriteRemove"
    static let openWeb = "com.anthonyrm.bhpan.action.openWeb"
    static let copyLink = "com.anthonyrm.bhpan.action.copyLink"
    static let refresh = "com.anthonyrm.bhpan.action.refresh"
    static let versions = "com.anthonyrm.bhpan.action.versions"
    static let share = "com.anthonyrm.bhpan.action.share"
}

func fpMapError(_ error: Error) -> Error {
    if let linkError = error as? ShareLinkError {
        switch linkError {
        case .notFound, .expired:
            return NSFileProviderError(.noSuchItem)
        case .notAuthorized:
            return NSFileProviderError(.notAuthenticated)
        default:
            return NSError(domain: NSCocoaErrorDomain, code: NSXPCConnectionReplyInvalid,
                           userInfo: [NSLocalizedDescriptionKey: linkError.localizedDescription, NSUnderlyingErrorKey: linkError])
        }
    }
    if let api = error as? APIError {
        if api.status == 401 { return NSFileProviderError(.notAuthenticated) }
        if api.code == 403002039 { return NSFileProviderError(.filenameCollision) }
        if let code = api.code, [404006, 403024, 404002006, 400002015].contains(code) {
            return NSFileProviderError(.noSuchItem)
        }
        if api.status == 0 || api.status >= 500 { return NSFileProviderError(.serverUnreachable) }
        let ns = NSError(domain: NSCocoaErrorDomain, code: NSXPCConnectionReplyInvalid, userInfo: [NSUnderlyingErrorKey: api])
        return ns
    }
    let ns = error as NSError
    if ns.domain == NSURLErrorDomain { return NSFileProviderError(.serverUnreachable) }
    if ns.domain == NSFileProviderErrorDomain { return ns }
    return error
}

// MARK: - Item

final class BHPanItem: NSObject, NSFileProviderItem {
    let record: FinderItemRecord
    let rootName: String?

    init(record: FinderItemRecord, rootName: String? = nil) {
        self.record = record
        self.rootName = rootName
        super.init()
    }

    static func root(named name: String) -> BHPanItem {
        let record = FinderItemRecord(id: FinderIdentifiers.root, parentId: FinderIdentifiers.root, name: name,
                                      isDir: true, size: -1, rev: "root", modified: 0, kind: .category)
        return BHPanItem(record: record, rootName: name)
    }

    var itemIdentifier: NSFileProviderItemIdentifier {
        record.id == FinderIdentifiers.root ? .rootContainer : NSFileProviderItemIdentifier(record.id)
    }

    var parentItemIdentifier: NSFileProviderItemIdentifier {
        if record.id == FinderIdentifiers.root { return .rootContainer }
        if record.parentId == FinderIdentifiers.root { return .rootContainer }
        return NSFileProviderItemIdentifier(record.parentId)
    }

    var filename: String {
        if let rootName { return rootName }
        return record.name
    }

    var contentType: UTType {
        if record.isDir { return .folder }
        let ext = (record.name as NSString).pathExtension
        if let type = UTType(filenameExtension: ext) { return type }
        return .data
    }

    var capabilities: NSFileProviderItemCapabilities {
        if record.readOnly {
            return record.isDir ? [.allowsReading, .allowsContentEnumerating] : [.allowsReading]
        }
        switch record.kind {
        case .category:
            return [.allowsReading, .allowsContentEnumerating]
        case .library:
            return [.allowsReading, .allowsContentEnumerating, .allowsAddingSubItems]
        case .folder:
            return [.allowsReading, .allowsContentEnumerating, .allowsAddingSubItems, .allowsDeleting, .allowsRenaming]
        case .file:
            return [.allowsReading, .allowsWriting, .allowsDeleting, .allowsRenaming]
        }
    }

    var documentSize: NSNumber? {
        record.isDir || record.size < 0 ? nil : NSNumber(value: record.size)
    }

    var creationDate: Date? {
        record.createdDate
    }

    var contentModificationDate: Date? {
        record.modified > 0 ? record.modifiedDate : nil
    }

    var itemVersion: NSFileProviderItemVersion {
        let content = Data((record.rev.isEmpty ? "0" : record.rev).utf8)
        let metadata = Data("\(record.rev)|\(record.name)|\(record.parentId)|\(record.isDir ? "d" : "f")|\(record.modified)|\(record.created)|\(record.offline ? "o" : "-")|\(record.pinned ? "p" : "-")".utf8)
        return NSFileProviderItemVersion(contentVersion: content, metadataVersion: metadata)
    }

    var contentPolicy: NSFileProviderContentPolicy {
        if record.offline && !record.readOnly {
            return .downloadEagerlyAndKeepDownloaded
        }
        return .downloadLazily
    }

    var userInfo: [AnyHashable: Any]? {
        let canVersions = !record.isDir && !record.readOnly && !record.docid.isEmpty
        if record.kind == .category {
            return ["canDownload": false, "canEvict": false, "canPin": false, "canUnpin": false, "canRefresh": true,
                    "canFavorite": false, "canOpenWeb": false, "canCopyLink": false, "canVersions": false, "canShare": false]
        }
        let isLink = FinderIdentifiers.linkID(fromSubscription: record.id) != nil
            || FinderIdentifiers.linkID(fromContent: record.id) != nil
        if isLink {
            return ["canDownload": true, "canEvict": true, "canPin": false, "canUnpin": false, "canRefresh": true,
                    "canFavorite": true, "canOpenWeb": true, "canCopyLink": true, "canVersions": false, "canShare": false]
        }
        let pinable = !record.readOnly && !record.docid.isEmpty
        return ["canDownload": true, "canEvict": !record.offline,
                "canPin": pinable && !record.offline, "canUnpin": record.pinned && pinable,
                "canRefresh": true, "canFavorite": true, "canOpenWeb": true, "canCopyLink": true,
                "canVersions": canVersions, "canShare": pinable]
    }
}

// MARK: - Backend

actor FileProviderBackend {
    let domain: NSFileProviderDomain
    let paths: BHPanPaths
    let store: SessionStore
    let configStore: ConfigStore
    let index: MetadataIndex
    let activity: ActivityStore
    let shareLinkStore: ShareLinkStore
    let shareLinkClient: ShareLinkClient
    static let linksFolderName = "共享链接"

    private var client: BHPanClient?
    private var clientAccountToken: String = ""
    private var libraryCache: [LibraryCategory: (loadedAt: Date, libraries: [Library])] = [:]
    private var pinsCache: (loadedAt: Date, pins: [PinRecord])?
    private static let libraryCacheTTL: TimeInterval = 30
    private static let pinsCacheTTL: TimeInterval = 2

    init(domain: NSFileProviderDomain) {
        self.domain = domain
        let paths = BHPanPaths.standard()
        self.paths = paths
        self.store = SessionStore(paths: paths)
        self.configStore = ConfigStore(paths: paths)
        self.index = MetadataIndex(fileURL: paths.metadataFile)
        self.activity = ActivityStore(paths: paths)
        self.shareLinkStore = ShareLinkStore(paths: paths)
        self.shareLinkClient = ShareLinkClient()
        L10n.apply(configStore.load().language)
    }

    static func debugLog(_ paths: BHPanPaths, _ message: String) {
        let url = paths.root.appendingPathComponent("fp-debug.log")
        let fm = FileManager.default
        let line = ISO8601DateFormatter().string(from: Date()) + " " + message + "\n"
        if let attrs = try? fm.attributesOfItem(atPath: url.path),
           let size = (attrs[.size] as? NSNumber)?.intValue, size > 500_000 {
            try? Data(line.utf8).write(to: url)
            return
        }
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile()
            handle.write(Data(line.utf8))
            try? handle.close()
        } else {
            try? fm.createDirectory(at: paths.root, withIntermediateDirectories: true)
            try? Data(line.utf8).write(to: url)
        }
    }

    nonisolated func log(_ message: String) {
        Self.debugLog(BHPanPaths.standard(), message)
    }

    private func currentClient() throws -> BHPanClient {
        guard let session = store.load(), !session.accessToken.isEmpty else {
            let exists = FileManager.default.fileExists(atPath: store.paths.sessionFile.path)
            Self.debugLog(store.paths, "no session path=\(store.paths.sessionFile.path) exists=\(exists)")
            throw NSFileProviderError(.notAuthenticated)
        }
        let token = session.clientId + "|" + session.accessToken
        if let client, clientAccountToken == token { return client }
        let made = BHPanClient(session: session, store: store)
        client = made
        clientAccountToken = token
        return made
    }

    // MARK: Read

    /// Records from the API reuse the identifier of an already-cached item with the same
    /// docid leaf (cache files written before stable identifiers used full docids).
    private func stabilized(_ record: FinderItemRecord) async -> FinderItemRecord {
        let leaf = FinderIdentifiers.docidLeaf(record.docid)
        guard let existing = await index.record(withDocidLeaf: leaf), existing.id != record.id else {
            return record
        }
        var updated = record
        updated.id = existing.id
        return updated
    }

    private func currentPins() -> [PinRecord] {
        if let cached = pinsCache, Date().timeIntervalSince(cached.loadedAt) < Self.pinsCacheTTL {
            return cached.pins
        }
        let pins = PinStore(paths: paths).load()
        pinsCache = (Date(), pins)
        return pins
    }

    private func invalidatePinsCache() {
        pinsCache = nil
    }

    func libraries(in category: LibraryCategory) async throws -> [Library] {
        if let cached = libraryCache[category], Date().timeIntervalSince(cached.loadedAt) < Self.libraryCacheTTL {
            return cached.libraries
        }
        let api = try currentClient()
        let libraries = try await api.libraries(category)
        if let cached = libraryCache[category], cached.libraries == libraries {
            libraryCache[category] = (cached.loadedAt, libraries)
        } else {
            libraryCache[category] = (Date(), libraries)
        }
        return libraries
    }

    func allLibraries() async throws -> [Library] {
        let api = try currentClient()
        return try await withThrowingTaskGroup(of: (LibraryCategory, [Library]).self) { group in
            for category in LibraryCategory.allCases {
                group.addTask { (category, try await api.libraries(category)) }
            }
            var byCategory: [LibraryCategory: [Library]] = [:]
            for try await (category, libraries) in group {
                byCategory[category] = libraries
                if let cached = libraryCache[category], cached.libraries == libraries {
                    libraryCache[category] = (cached.loadedAt, libraries)
                } else {
                    libraryCache[category] = (Date(), libraries)
                }
            }
            var result: [Library] = []
            for category in LibraryCategory.allCases { result += byCategory[category] ?? [] }
            return result
        }
    }

    private func linksRootRecord() -> FinderItemRecord {
        FinderItemRecord(id: FinderIdentifiers.links, parentId: FinderIdentifiers.root, docid: "", name: Self.linksFolderName,
                         isDir: true, size: -1, rev: "", modified: 0, kind: .category, readOnly: true)
    }

    private func subscriptionRecord(_ link: ShareLink) -> FinderItemRecord {
        FinderItemRecord(id: FinderIdentifiers.linkSubscription(link.id), parentId: FinderIdentifiers.links, docid: "",
                         name: link.title.isEmpty ? link.id : link.title, isDir: true, size: -1, rev: "",
                         modified: link.addedAt, kind: .folder, readOnly: true)
    }

    private func linkContentRecord(_ entry: DirEntry, link: ShareLink, parentId: String) -> FinderItemRecord {
        FinderItemRecord(id: FinderIdentifiers.linkContent(linkID: link.id, docid: entry.docid), parentId: parentId,
                         docid: entry.docid, name: entry.name, isDir: entry.isDir, size: entry.size, rev: entry.rev,
                         modified: entry.modified.timeIntervalSince1970,
                         created: entry.created.timeIntervalSince1970,
                         kind: entry.isDir ? .folder : .file, readOnly: true)
    }

    private func isLinkIdentifier(_ identifier: String) -> Bool {
        identifier == FinderIdentifiers.links
            || FinderIdentifiers.linkID(fromSubscription: identifier) != nil
            || FinderIdentifiers.linkID(fromContent: identifier) != nil
    }

    private func applyOfflineFlags(_ record: FinderItemRecord, pins: [PinRecord]) -> FinderItemRecord {
        if pins.isEmpty {
            var clean = record
            clean.pinned = false
            clean.offline = false
            return clean
        }
        var record = record
        let pinable = !record.readOnly && !record.docid.isEmpty && record.kind != .category
        record.pinned = pinable && OfflinePolicy.directPin(docid: record.docid, pins: pins)
        record.offline = pinable && OfflinePolicy.covers(docid: record.docid, pins: pins)
        return record
    }

    func offline(identifier: String) async -> Bool {
        guard let record = try? await record(for: identifier) else { return false }
        return record.offline
    }

    /// Refresh the cached children of a container (root, category, library or folder).
    func children(of container: String) async throws -> [FinderItemRecord] {
        let pins = currentPins()
        let records = try await rawChildren(of: container).map { applyOfflineFlags($0, pins: pins) }
        await index.set(records)
        return records
    }

    private func rawChildren(of container: String) async throws -> [FinderItemRecord] {
        if container == FinderIdentifiers.root {
            let links = shareLinkStore.load()
            var records = LibraryCategory.allCases.map(FinderItemRecord.categoryRecord)
            if !links.isEmpty {
                records.append(linksRootRecord())
            }
            await index.setChildren(of: FinderIdentifiers.root, records: records)
            await index.save()
            return records
        }
        if container == FinderIdentifiers.links {
            let links = shareLinkStore.load()
            let records = links.map(subscriptionRecord)
            let previous = await index.children(of: FinderIdentifiers.links)
            let currentIds = Set(records.map(\.id))
            for stale in previous where !currentIds.contains(stale.id) {
                await index.removeSubtree(stale.id)
            }
            await index.setChildren(of: FinderIdentifiers.links, records: records)
            await index.save()
            return records
        }
        if let linkID = FinderIdentifiers.linkID(fromSubscription: container) {
            guard let link = shareLinkStore.load().first(where: { $0.id == linkID }) else {
                throw NSFileProviderError(.noSuchItem)
            }
            let entries = try await shareLinkClient.entries(for: link)
            let records: [FinderItemRecord]
            if entries.count == 1, entries[0].isDir {
                let kids = try await shareLinkClient.listDir(link, docid: entries[0].docid)
                records = kids.map { linkContentRecord($0, link: link, parentId: container) }
            } else {
                records = entries.map { linkContentRecord($0, link: link, parentId: container) }
            }
            await index.setChildren(of: container, records: records)
            await index.save()
            return records
        }
        if let linkID = FinderIdentifiers.linkID(fromContent: container) {
            guard let link = shareLinkStore.load().first(where: { $0.id == linkID }) else {
                throw NSFileProviderError(.noSuchItem)
            }
            guard let parent = await index.record(container), parent.isDir else {
                throw NSFileProviderError(.noSuchItem)
            }
            let kids = try await shareLinkClient.listDir(link, docid: parent.docid)
            let records = kids.map { linkContentRecord($0, link: link, parentId: container) }
            await index.setChildren(of: container, records: records)
            await index.save()
            return records
        }
        if let category = FinderIdentifiers.asCategory(container) {
            let libs = try await libraries(in: category)
            var records: [FinderItemRecord] = []
            for lib in libs { records.append(await stabilized(FinderItemRecord.libraryRecord(lib))) }
            await index.setChildren(of: container, records: records)
            await index.save()
            return records
        }
        if container == FinderIdentifiers.workingSet {
            let libs = try await allLibraries()
            var records: [FinderItemRecord] = []
            for lib in libs { records.append(await stabilized(FinderItemRecord.libraryRecord(lib))) }
            if !shareLinkStore.load().isEmpty {
                records.append(linksRootRecord())
            }
            await index.setChildren(of: container, records: records)
            await index.save()
            return records
        }
        guard let parent = try await record(for: container), parent.isDir else {
            throw NSFileProviderError(.noSuchItem)
        }
        let api = try currentClient()
        let entries = try await api.listDir(docid: parent.docid)
        var records: [FinderItemRecord] = []
        for entry in entries {
            records.append(await stabilized(FinderItemRecord.entryRecord(entry, parentId: container)))
        }
        await index.setChildren(of: container, records: records)
        await index.save()
        return records
    }

    func record(for identifier: String) async throws -> FinderItemRecord? {
        guard let record = try await rawRecord(for: identifier) else { return nil }
        return applyOfflineFlags(record, pins: currentPins())
    }

    private func rawRecord(for identifier: String) async throws -> FinderItemRecord? {
        if identifier == FinderIdentifiers.root {
            return nil
        }
        if identifier == FinderIdentifiers.links {
            return shareLinkStore.load().isEmpty ? nil : linksRootRecord()
        }
        if let linkID = FinderIdentifiers.linkID(fromSubscription: identifier) {
            if let cached = await index.record(identifier) { return cached }
            guard let link = shareLinkStore.load().first(where: { $0.id == linkID }) else { return nil }
            return subscriptionRecord(link)
        }
        if let linkID = FinderIdentifiers.linkID(fromContent: identifier),
           !shareLinkStore.load().contains(where: { $0.id == linkID }) {
            return nil
        }
        if let category = FinderIdentifiers.asCategory(identifier) {
            return FinderItemRecord.categoryRecord(category)
        }
        if let cached = await index.record(identifier) { return cached }
        // A library id that was never enumerated in this cache: resolve through the library list.
        if FinderIdentifiers.isLibraryOrContent(identifier), let libs = try? await allLibraries(),
           let match = libs.first(where: { FinderIdentifiers.docidLeaf($0.id) == FinderIdentifiers.docidLeaf(identifier) }) {
            var record = FinderItemRecord.libraryRecord(match)
            record.id = identifier
            await index.set([record])
            await index.save()
            return record
        }
        return nil
    }

    private static func isCancellationError(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        if let urlError = error as? URLError, urlError.code == .cancelled { return true }
        return false
    }

    private func cancellationCheck(for transferID: String) -> @Sendable () async -> Bool {
        let store = CancelRequestStore(paths: paths)
        return { store.isRequested(transferID) }
    }

    private func finishCancelledTransfer(_ transfer: String, path: URL? = nil) -> Error {
        CancelRequestStore(paths: paths).clear(transfer)
        activity.end(transfer, ok: false, cancelled: true)
        if let path { try? FileManager.default.removeItem(at: path) }
        return NSError(domain: NSCocoaErrorDomain, code: NSUserCancelledError)
    }

    func fetch(identifier: String) async throws -> (URL, FinderItemRecord) {
        if FinderIdentifiers.linkID(fromContent: identifier) != nil {
            return try await fetchLinkContent(identifier: identifier)
        }
        let api = try currentClient()
        guard let record = try await record(for: identifier), record.kind == .file else {
            throw NSFileProviderError(.noSuchItem)
        }
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("bhpan-fetch-\(UUID().uuidString)-\(record.name)")
        let transfer = activity.begin(kind: .download, name: record.name, size: record.size, identifier: record.id)
        let progressStore = activity
        let progress: @Sendable (Int64, Int64) -> Void = { done, total in
            progressStore.progress(transfer, done: done, total: total)
        }
        do {
            _ = try await api.downloadCancellable(docid: record.docid, to: tmp, isCancelled: cancellationCheck(for: transfer),
                                                  progress: progress)
        } catch {
            if Self.isCancellationError(error) { throw finishCancelledTransfer(transfer, path: tmp) }
            CancelRequestStore(paths: paths).clear(transfer)
            activity.end(transfer, ok: false, error: (error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
            throw error
        }
        CancelRequestStore(paths: paths).clear(transfer)
        activity.end(transfer, ok: true, docid: record.docid)
        var fresh = record
        if let attrs = try? FileManager.default.attributesOfItem(atPath: tmp.path),
           let size = (attrs[.size] as? NSNumber)?.int64Value {
            fresh.size = size
        }
        fresh.modified = Date().timeIntervalSince1970
        await index.set([fresh])
        await index.save()
        return (tmp, fresh)
    }

    private func fetchLinkContent(identifier: String) async throws -> (URL, FinderItemRecord) {
        guard let linkID = FinderIdentifiers.linkID(fromContent: identifier),
              let link = shareLinkStore.load().first(where: { $0.id == linkID }),
              var record = await index.record(identifier), record.kind == .file else {
            throw NSFileProviderError(.noSuchItem)
        }
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("bhpan-fetch-\(UUID().uuidString)-\(record.name)")
        let transfer = activity.begin(kind: .download, name: record.name, size: record.size, identifier: record.id)
        do {
            _ = try await shareLinkClient.downloadCancellable(link, docid: record.docid, rev: record.rev, to: tmp,
                                                              isCancelled: cancellationCheck(for: transfer))
        } catch {
            if Self.isCancellationError(error) { throw finishCancelledTransfer(transfer, path: tmp) }
            CancelRequestStore(paths: paths).clear(transfer)
            activity.end(transfer, ok: false, error: (error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
            throw error
        }
        CancelRequestStore(paths: paths).clear(transfer)
        activity.end(transfer, ok: true)
        if let attrs = try? FileManager.default.attributesOfItem(atPath: tmp.path),
           let size = (attrs[.size] as? NSNumber)?.int64Value {
            record.size = size
        }
        record.modified = Date().timeIntervalSince1970
        await index.set([record])
        await index.save()
        return (tmp, record)
    }

    /// Returns (changedItems, deletedIds, nextAnchor) for change enumeration.
    func changes(of container: String) async throws -> (updated: [FinderItemRecord], deleted: [String], anchor: String) {
        let previous = await index.children(of: container)
        let hadLinksRecord = await index.record(FinderIdentifiers.links) != nil
        let fresh = try await children(of: container)
        let diff = FinderChanges.diff(previous: previous, fresh: fresh)
        let updated = diff.updated
        var deleted = diff.deleted
        // The working set holds records whose parent is the root, so removals there are
        // not visible through index.children(of: workingSet): detect the links folder
        // disappearing via its cached record instead.
        if container == FinderIdentifiers.workingSet, hadLinksRecord, shareLinkStore.load().isEmpty {
            deleted.append(FinderIdentifiers.links)
            await index.remove(FinderIdentifiers.links)
        }
        return (updated, deleted, BHPanEnumerator.anchorNow())
    }

    // MARK: Write

    func create(parentId: String, name: String, isDir: Bool, contentType: UTType, contentsURL: URL?,
                onProgress: (@Sendable (Int64) -> Void)? = nil) async throws -> FinderItemRecord {
        guard !isLinkIdentifier(parentId) else { throw NSFileProviderError(.cannotSynchronize) }
        guard parentId != FinderIdentifiers.root, FinderIdentifiers.asCategory(parentId) == nil else {
            // Creating directly under root/category is not allowed; Finder normally hides add there.
            throw NSFileProviderError(.cannotSynchronize)
        }
        guard let parent = try await record(for: parentId), parent.isDir else {
            throw NSFileProviderError(.noSuchItem)
        }
        if let existing = await index.children(of: parentId).first(where: { $0.name == name }) {
            return existing
        }
        let api = try currentClient()
        if isDir {
            let docid = try await api.createDir(parent: parent.docid, name: name)
            var record = FinderItemRecord(id: FinderIdentifiers.stableIdentifier(forDocid: docid), parentId: parentId,
                                          docid: docid, name: name, isDir: true, size: -1,
                                          rev: "", modified: Date().timeIntervalSince1970, kind: .folder)
            record = await stabilized(record)
            record = applyOfflineFlags(record, pins: PinStore(paths: paths).load())
            await index.set([record])
            await index.save()
            return record
        }
        guard let contentsURL else { throw NSFileProviderError(.cannotSynchronize) }
        let size = (try? FileManager.default.attributesOfItem(atPath: contentsURL.path)[.size] as? NSNumber)?.int64Value ?? 0
        let transfer = activity.begin(kind: .upload, name: name, size: size)
        let progressStore = activity
        let progress: @Sendable (Int64, Int64) -> Void = { done, total in
            progressStore.progress(transfer, done: done, total: total)
            onProgress?(done)
        }
        let uploaded: UploadedFile
        do {
            uploaded = try await api.uploadCancellable(parent: parent.docid, name: name, existingDocId: nil,
                                                       fileURL: contentsURL, length: size,
                                                       isCancelled: cancellationCheck(for: transfer),
                                                       progress: progress)
        } catch {
            if Self.isCancellationError(error) { throw finishCancelledTransfer(transfer) }
            CancelRequestStore(paths: paths).clear(transfer)
            activity.end(transfer, ok: false, error: (error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
            throw error
        }
        CancelRequestStore(paths: paths).clear(transfer)
        activity.end(transfer, ok: true, docid: uploaded.docid)
        var record = FinderItemRecord(id: FinderIdentifiers.stableIdentifier(forDocid: uploaded.docid), parentId: parentId,
                                      docid: uploaded.docid, name: name, isDir: false, size: uploaded.size,
                                      rev: uploaded.rev, modified: Date().timeIntervalSince1970, kind: .file)
        record = await stabilized(record)
        record = applyOfflineFlags(record, pins: PinStore(paths: paths).load())
        await index.set([record])
        await index.save()
        return record
    }

    private func outcomeDocid(_ outcome: ConflictUploadOutcome) -> String {
        switch outcome {
        case .overwritten(let uploaded): return uploaded.docid
        case .conflictCopy(let uploaded, _): return uploaded.docid
        }
    }

    func modify(identifier: String, name: String?, parentId: String?, contentsURL: URL?,
                onProgress: (@Sendable (Int64) -> Void)? = nil) async throws -> FinderItemRecord {
        guard !isLinkIdentifier(identifier) else { throw NSFileProviderError(.cannotSynchronize) }
        guard let existing = try await record(for: identifier) else { throw NSFileProviderError(.noSuchItem) }
        var record = existing
        guard record.kind == .file || record.kind == .folder else { throw NSFileProviderError(.cannotSynchronize) }
        let api = try currentClient()

        let targetName = name ?? record.name
        let targetParentId = parentId ?? record.parentId
        if targetParentId != record.parentId {
            guard let destination = try await self.record(for: targetParentId), destination.isDir else {
                throw NSFileProviderError(.noSuchItem)
            }
            let oldDocid = record.docid
            let newDocid = try await api.move(docid: oldDocid, destParentDocid: destination.docid, isDir: record.isDir)
            if record.isDir {
                let descendants = await index.descendants(of: identifier)
                if !descendants.isEmpty {
                    let updated = descendants.map { child -> FinderItemRecord in
                        var next = child
                        next.docid = FinderIdentifiers.docid(child.docid, replacingPrefix: oldDocid, with: newDocid)
                        return next
                    }
                    await index.set(updated)
                }
            }
            record.docid = newDocid
            record.parentId = targetParentId
        }
        if targetName != record.name {
            try await api.rename(docid: record.docid, name: targetName, isDir: record.isDir)
            record.name = targetName
        }
        if record.isDir {
            if contentsURL != nil { throw NSFileProviderError(.cannotSynchronize) }
        } else if let contentsURL {
            let size = (try? FileManager.default.attributesOfItem(atPath: contentsURL.path)[.size] as? NSNumber)?.int64Value ?? 0
            var remoteParentDocid: String?
            if let parent = try? await self.record(for: record.parentId), !parent.docid.isEmpty {
                remoteParentDocid = parent.docid
            }
            let transfer = activity.begin(kind: .upload, name: record.name, size: size, identifier: record.id)
            let progressStore = activity
            let progress: @Sendable (Int64, Int64) -> Void = { done, total in
                progressStore.progress(transfer, done: done, total: total)
                onProgress?(done)
            }
            let outcome: ConflictUploadOutcome
            do {
                outcome = try await api.uploadResolvingConflict(parentDocid: remoteParentDocid, name: record.name,
                                                                existingDocid: record.docid, cachedRev: record.rev,
                                                                fileURL: contentsURL, length: size,
                                                                isCancelled: cancellationCheck(for: transfer),
                                                                progress: progress)
            } catch {
                if Self.isCancellationError(error) { throw finishCancelledTransfer(transfer) }
                CancelRequestStore(paths: paths).clear(transfer)
                activity.end(transfer, ok: false, error: (error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
                throw error
            }
            CancelRequestStore(paths: paths).clear(transfer)
            activity.end(transfer, ok: true, docid: outcomeDocid(outcome))
            switch outcome {
            case .overwritten(let uploaded):
                record.rev = uploaded.rev
                record.size = uploaded.size
                record.modified = Date().timeIntervalSince1970
            case .conflictCopy(let uploaded, let copyName):
                var copy = FinderItemRecord(id: FinderIdentifiers.stableIdentifier(forDocid: uploaded.docid),
                                            parentId: record.parentId, docid: uploaded.docid, name: copyName,
                                            isDir: false, size: uploaded.size, rev: uploaded.rev,
                                            modified: Date().timeIntervalSince1970, kind: .file)
                copy = await stabilized(copy)
                await index.set([copy])
                await index.save()
                log("conflict on \(record.name): remote rev changed, uploaded \(copyName)")
                return existing
            }
        }
        await index.set([record])
        await index.save()
        return record
    }

    func delete(identifier: String) async throws {
        guard !isLinkIdentifier(identifier) else { throw NSFileProviderError(.cannotSynchronize) }
        guard let existing = try await self.record(for: identifier) else { throw NSFileProviderError(.noSuchItem) }
        let record = existing
        if record.kind == .library || record.kind == .category { throw NSFileProviderError(.cannotSynchronize) }
        let api = try currentClient()
        if record.isDir {
            try await api.deleteDir(docid: record.docid)
        } else {
            try await api.deleteFile(docid: record.docid)
        }
        await index.removeSubtree(identifier)
        await index.save()
    }

    // MARK: - Favourites, offline pins and web links

    private func serverBase() -> String {
        store.load()?.server ?? AuthFlow.defaultServer
    }

    func webURL(for identifier: String) async -> URL? {
        if let linkID = FinderIdentifiers.linkID(fromSubscription: identifier) {
            return WebURL.shareLink(id: linkID, server: serverBase())
        }
        if let linkID = FinderIdentifiers.linkID(fromContent: identifier) {
            return WebURL.shareLink(id: linkID, server: serverBase())
        }
        guard identifier != FinderIdentifiers.root, identifier != FinderIdentifiers.links,
              let record = try? await record(for: identifier), !record.docid.isEmpty else { return nil }
        return WebURL.item(docid: record.docid, isDir: record.isDir, server: serverBase())
    }

    func addFavorite(identifier: String) async throws -> FavoriteItem? {
        guard let record = try? await record(for: identifier), record.kind != .category else { return nil }
        let item = FavoriteItem(id: record.id, name: record.name, docid: record.docid.isEmpty ? nil : record.docid,
                                isDir: record.isDir)
        _ = try FavoriteStore(paths: paths).add(item)
        return item
    }

    func removeFavorite(identifier: String) {
        _ = try? FavoriteStore(paths: paths).remove(id: identifier)
    }

    func addPin(identifier: String) async throws -> PinRecord? {
        guard let record = try? await record(for: identifier), !record.docid.isEmpty, !record.readOnly else { return nil }
        let pin = PinRecord(id: record.id, name: record.name, docid: record.docid, isDir: record.isDir)
        _ = try PinStore(paths: paths).add(pin)
        invalidatePinsCache()
        return pin
    }

    func removePin(identifier: String) {
        _ = try? PinStore(paths: paths).remove(id: identifier)
        invalidatePinsCache()
    }

    /// Recursive search via the server index. Search records are cached in the index so
    /// `item(for:)` / `fetchContents` can resolve the returned identifiers.
    func searchRecords(for query: String, limit: Int, start: Int = 0) async throws -> [FinderItemRecord] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let api = try currentClient()
        let results = try await api.search(trimmed, rows: max(1, min(limit, 200)), start: max(0, start))
        var records: [FinderItemRecord] = []
        var seen = Set<String>()
        for result in results {
            var parentId = FinderIdentifiers.root
            if let idx = result.docid.lastIndex(of: "/") {
                let parentDocid = String(result.docid[..<idx])
                if !parentDocid.isEmpty, parentDocid != result.docid {
                    if let cached = await index.record(withDocidLeaf: FinderIdentifiers.docidLeaf(parentDocid)) {
                        parentId = cached.id
                    } else if parentDocid.contains("/") && parentDocid != "gns:" && parentDocid != "gns:/" {
                        parentId = FinderIdentifiers.stableIdentifier(forDocid: parentDocid)
                    }
                }
            }
            var record = FinderItemRecord(id: FinderIdentifiers.stableIdentifier(forDocid: result.docid),
                                          parentId: parentId, docid: result.docid,
                                          name: result.name.isEmpty ? FinderIdentifiers.docidLeaf(result.docid) : result.name,
                                          isDir: result.isDir, size: result.isDir ? -1 : result.size,
                                          rev: "", modified: result.modified.timeIntervalSince1970,
                                          kind: result.isDir ? .folder : .file)
            record = await stabilized(record)
            guard seen.insert(record.id).inserted else { continue }
            records.append(record)
        }
        if !records.isEmpty {
            await index.set(records)
            await index.save()
        }
        return records
    }

    /// Recursively collect every file id under `identifier`, filling the cache from the API
    /// for folders that were never enumerated. Used by the "download"/"evict" Finder actions.
    func fileIdentifiers(inSubtreeOf identifier: String) async throws -> [String] {
        guard let record = try await record(for: identifier) else { return [] }
        if !record.isDir { return [record.id] }
        var result: [String] = []
        var queue: [String] = [identifier]
        var seen = Set<String>()
        while let current = queue.popLast() {
            guard seen.insert(current).inserted else { continue }
            var kids = await index.children(of: current)
            if kids.isEmpty || current == identifier || true {
                kids = try await children(of: current)
            }
            for kid in kids {
                if kid.isDir { queue.append(kid.id) } else { result.append(kid.id) }
            }
        }
        return result
    }
}

// MARK: - Enumerator

final class BHPanEnumerator: NSObject, NSFileProviderEnumerator {
    let container: NSFileProviderItemIdentifier
    let backend: FileProviderBackend
    let rootName: String

    init(container: NSFileProviderItemIdentifier, backend: FileProviderBackend, rootName: String) {
        self.container = container
        self.backend = backend
        self.rootName = rootName
    }

    func invalidate() {}

    static func anchorNow() -> String {
        "1:\(Int(Date().timeIntervalSince1970))"
    }

    /// Must advance whenever content may have changed: the daemon compares this with the
    /// anchor it last persisted and only calls `enumerateChanges` when they differ.
    func currentSyncAnchor(completionHandler: @escaping (NSFileProviderSyncAnchor?) -> Void) {
        completionHandler(NSFileProviderSyncAnchor(Data(Self.anchorNow().utf8)))
    }

    var containerKey: String {
        container == .rootContainer ? FinderIdentifiers.root : container.rawValue
    }

    func item(for record: FinderItemRecord) -> BHPanItem {
        BHPanItem(record: record)
    }

    func enumerateItems(for observer: NSFileProviderEnumerationObserver, startingAt page: NSFileProviderPage) {
        let key = containerKey
        Task {
            do {
                let records = try await backend.children(of: key)
                let items = records.map { BHPanItem(record: $0) }
                observer.didEnumerate(items)
                observer.finishEnumerating(upTo: nil)
            } catch {
                backend.log("enumerateItems key=\(key) error=\(error)")
                observer.finishEnumeratingWithError(fpMapError(error))
            }
        }
    }

    func enumerateChanges(for observer: NSFileProviderChangeObserver, from anchor: NSFileProviderSyncAnchor) {
        let key = containerKey
        Task {
            do {
                let change = try await backend.changes(of: key)
                if !change.updated.isEmpty {
                    observer.didUpdate(change.updated.map { BHPanItem(record: $0) })
                }
                if !change.deleted.isEmpty {
                    observer.didDeleteItems(withIdentifiers: change.deleted.map { NSFileProviderItemIdentifier($0) })
                }
                observer.finishEnumeratingChanges(upTo: NSFileProviderSyncAnchor(Data(change.anchor.utf8)), moreComing: false)
            } catch {
                backend.log("enumerateChanges key=\(key) error=\(error)")
                observer.finishEnumeratingWithError(fpMapError(error))
            }
        }
    }
}

@available(macOS 26.0, *)
final class BHPanSearchResultItem: NSObject, NSFileProviderSearchResult {
    let record: FinderItemRecord

    init(record: FinderItemRecord) {
        self.record = record
        super.init()
    }

    var itemIdentifier: NSFileProviderItemIdentifier {
        NSFileProviderItemIdentifier(record.id)
    }

    var filename: String {
        record.name
    }

    var creationDate: Date? {
        record.createdDate
    }

    var contentModificationDate: Date? {
        record.modified > 0 ? record.modifiedDate : nil
    }

    var lastUsedDate: Date? {
        nil
    }

    var contentType: UTType {
        if record.isDir { return .folder }
        let ext = (record.name as NSString).pathExtension
        if !ext.isEmpty, let type = UTType(filenameExtension: ext) { return type }
        return .data
    }

    var documentSize: NSNumber? {
        record.isDir || record.size < 0 ? nil : NSNumber(value: record.size)
    }
}

@available(macOS 26.0, *)
final class BHPanSearchEnumerator: NSObject, NSFileProviderSearchEnumerator {
    private let backend: FileProviderBackend
    private let query: String
    private let desired: Int
    private var task: Task<Void, Never>?

    init(backend: FileProviderBackend, query: String, desired: Int) {
        self.backend = backend
        self.query = query
        self.desired = desired
        super.init()
    }

    func invalidate() {
        task?.cancel()
        task = nil
    }

    private static let pageTokenPrefix = "offset:"

    static func pageToken(_ offset: Int) -> NSFileProviderPage {
        NSFileProviderPage(Data((pageTokenPrefix + String(offset)).utf8))
    }

    static func pageOffset(_ page: NSFileProviderPage?) -> Int {
        guard let page, let text = String(data: page.rawValue, encoding: .utf8),
              text.hasPrefix(pageTokenPrefix), let value = Int(text.dropFirst(pageTokenPrefix.count)) else { return 0 }
        return max(0, value)
    }

    func enumerateSearchResults(for observer: NSFileProviderSearchEnumerationObserver,
                                startingAt page: NSFileProviderPage?) {
        task?.cancel()
        task = Task { [weak self] in
            guard let self else { return }
            do {
                let wanted = max(self.desired, 25)
                let start = Self.pageOffset(page)
                guard start < wanted else {
                    observer.finishEnumerating(upTo: nil)
                    return
                }
                let hint = observer.maximumNumberOfResultsPerPage
                let pageSize = hint > 0 ? hint : wanted
                let limit = min(pageSize, wanted - start)
                let records = try await self.backend.searchRecords(for: self.query, limit: limit, start: start)
                if Task.isCancelled { return }
                let items = records.map { BHPanSearchResultItem(record: $0) }
                if !items.isEmpty {
                    observer.didEnumerate(items)
                }
                if records.count == limit && start + limit < wanted {
                    observer.finishEnumerating(upTo: Self.pageToken(start + limit))
                } else {
                    observer.finishEnumerating(upTo: nil)
                }
            } catch {
                if Task.isCancelled { return }
                observer.finishEnumeratingWithError(fpMapError(error))
            }
        }
    }
}

// MARK: - Extension

@available(macOS 26.0, *)
extension FileProviderExtension: NSFileProviderSearching {
    func searchEnumerator(for request: NSFileProviderStringSearchRequest) -> any NSFileProviderSearchEnumerator {
        BHPanSearchEnumerator(backend: backend, query: request.query, desired: request.desiredNumberOfResults)
    }
}

@objc(FileProviderExtension)
final class FileProviderExtension: NSObject, NSFileProviderReplicatedExtension, NSFileProviderCustomAction {
    let domain: NSFileProviderDomain
    let backend: FileProviderBackend

    required init(domain: NSFileProviderDomain) {
        self.domain = domain
        self.backend = FileProviderBackend(domain: domain)
        super.init()
    }

    func invalidate() {}

    var rootName: String { domain.displayName }

    func item(for identifier: NSFileProviderItemIdentifier, request: NSFileProviderRequest,
              completionHandler: @escaping (NSFileProviderItem?, (any Error)?) -> Void) -> Progress {
        let progress = Progress(totalUnitCount: 1)
        if identifier == .rootContainer {
            completionHandler(BHPanItem.root(named: rootName), nil)
            progress.completedUnitCount = 1
            return progress
        }
        Task {
            do {
                guard let record = try await backend.record(for: identifier.rawValue) else {
                    throw NSFileProviderError(.noSuchItem)
                }
                progress.completedUnitCount = 1
                completionHandler(BHPanItem(record: record), nil)
            } catch {
                completionHandler(nil, fpMapError(error))
            }
        }
        return progress
    }

    func fetchContents(for itemIdentifier: NSFileProviderItemIdentifier, version requestedVersion: NSFileProviderItemVersion?,
                       request: NSFileProviderRequest,
                       completionHandler: @escaping (URL?, NSFileProviderItem?, (any Error)?) -> Void) -> Progress {
        let progress = Progress(totalUnitCount: 100)
        Task {
            do {
                let (url, record) = try await backend.fetch(identifier: itemIdentifier.rawValue)
                progress.completedUnitCount = 100
                completionHandler(url, BHPanItem(record: record), nil)
            } catch {
                completionHandler(nil, nil, fpMapError(error))
            }
        }
        return progress
    }

    func createItem(basedOn itemTemplate: NSFileProviderItem, fields: NSFileProviderItemFields, contents url: URL?,
                    options: NSFileProviderCreateItemOptions, request: NSFileProviderRequest,
                    completionHandler: @escaping (NSFileProviderItem?, NSFileProviderItemFields, Bool, (any Error)?) -> Void) -> Progress {
        let parentId = itemTemplate.parentItemIdentifier == .rootContainer ? FinderIdentifiers.root : itemTemplate.parentItemIdentifier.rawValue
        let name = itemTemplate.filename
        let isDir = itemTemplate.contentType == .folder
        let contents = url
        let total = max(Self.byteSize(of: url), 1)
        let progress = Progress(totalUnitCount: total)
        Task {
            do {
                let record = try await backend.create(parentId: parentId, name: name, isDir: isDir,
                                                      contentType: itemTemplate.contentType ?? .data, contentsURL: contents,
                                                      onProgress: { done in
                                                          progress.completedUnitCount = min(max(done, 0), total)
                                                      })
                progress.completedUnitCount = total
                completionHandler(BHPanItem(record: record), [], false, nil)
            } catch {
                completionHandler(nil, [], false, fpMapError(error))
            }
        }
        return progress
    }

    func modifyItem(_ item: NSFileProviderItem, baseVersion version: NSFileProviderItemVersion, changedFields: NSFileProviderItemFields,
                    contents newContents: URL?, options: NSFileProviderModifyItemOptions, request: NSFileProviderRequest,
                    completionHandler: @escaping (NSFileProviderItem?, NSFileProviderItemFields, Bool, (any Error)?) -> Void) -> Progress {
        let identifier = item.itemIdentifier == .rootContainer ? FinderIdentifiers.root : item.itemIdentifier.rawValue
        let parentId = item.parentItemIdentifier == .rootContainer ? FinderIdentifiers.root : item.parentItemIdentifier.rawValue
        let name = item.filename
        let total = max(Self.byteSize(of: newContents), 1)
        let progress = Progress(totalUnitCount: total)
        Task {
            do {
                let record = try await backend.modify(identifier: identifier, name: name, parentId: parentId,
                                                      contentsURL: newContents, onProgress: { done in
                                                          progress.completedUnitCount = min(max(done, 0), total)
                                                      })
                progress.completedUnitCount = total
                completionHandler(BHPanItem(record: record), [], false, nil)
            } catch {
                completionHandler(nil, changedFields, false, fpMapError(error))
            }
        }
        return progress
    }

    private static func byteSize(of url: URL?) -> Int64 {
        guard let url else { return 1 }
        return (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value ?? 1
    }

    func deleteItem(identifier: NSFileProviderItemIdentifier, baseVersion version: NSFileProviderItemVersion,
                    options: NSFileProviderDeleteItemOptions, request: NSFileProviderRequest,
                    completionHandler: @escaping ((any Error)?) -> Void) -> Progress {
        let progress = Progress(totalUnitCount: 1)
        Task {
            do {
                try await backend.delete(identifier: identifier.rawValue)
                progress.completedUnitCount = 1
                completionHandler(nil)
            } catch {
                completionHandler(fpMapError(error))
            }
        }
        return progress
    }

    func enumerator(for containerItemIdentifier: NSFileProviderItemIdentifier, request: NSFileProviderRequest) throws -> any NSFileProviderEnumerator {
        if containerItemIdentifier == .workingSet {
            return BHPanEnumerator(container: .workingSet, backend: backend, rootName: rootName)
        }
        return BHPanEnumerator(container: containerItemIdentifier, backend: backend, rootName: rootName)
    }

    // MARK: Custom Finder actions

    func performAction(identifier actionIdentifier: NSFileProviderExtensionActionIdentifier,
                       onItemsWithIdentifiers itemIdentifiers: [NSFileProviderItemIdentifier],
                       completionHandler: @escaping ((any Error)?) -> Void) -> Progress {
        let progress = Progress(totalUnitCount: Int64(max(itemIdentifiers.count, 1)))
        guard let manager = NSFileProviderManager(for: domain) else {
            completionHandler(NSFileProviderError(.providerNotFound))
            return progress
        }
        Task {
            do {
                let action = actionIdentifier.rawValue
                for identifier in itemIdentifiers {
                    let key = identifier == .rootContainer ? FinderIdentifiers.root : identifier.rawValue
                    switch action {
                    case FPAction.openWeb:
                        if let url = await backend.webURL(for: key) {
                            ActionQueueStore(paths: backend.paths).enqueue(ActionRequest(kind: .open, payload: url.absoluteString))
                        }
                    case FPAction.copyLink:
                        if let url = await backend.webURL(for: key) {
                            ActionQueueStore(paths: backend.paths).enqueue(ActionRequest(kind: .copy, payload: url.absoluteString))
                        }
                    case FPAction.refresh:
                        var containers: Set<NSFileProviderItemIdentifier> = [.workingSet]
                        if let record = try? await backend.record(for: key) {
                            if record.isDir {
                                containers.insert(NSFileProviderItemIdentifier(record.id))
                            }
                            let parent = record.parentId.isEmpty ? FinderIdentifiers.root : record.parentId
                            containers.insert(parent == FinderIdentifiers.root ? .rootContainer : NSFileProviderItemIdentifier(parent))
                        } else if key == FinderIdentifiers.root {
                            containers.insert(.rootContainer)
                        } else {
                            containers.insert(NSFileProviderItemIdentifier(key))
                        }
                        for container in containers {
                            await signal(manager: manager, container)
                        }
                    case FPAction.versions:
                        if let record = try? await backend.record(for: key), !record.isDir, !record.readOnly, !record.docid.isEmpty {
                            ActionQueueStore(paths: backend.paths).enqueue(ActionRequest(kind: .versions, payload: key))
                        }
                    case FPAction.share:
                        if let record = try? await backend.record(for: key),
                           !record.isDir || record.kind == .library || record.kind == .folder,
                           !record.readOnly, !record.docid.isEmpty, record.kind != .category {
                            ActionQueueStore(paths: backend.paths).enqueue(ActionRequest(kind: .share, payload: key))
                        }
                    case FPAction.favoriteAdd:
                        _ = try await backend.addFavorite(identifier: key)
                    case FPAction.favoriteRemove:
                        await backend.removeFavorite(identifier: key)
                    case FPAction.pin:
                        _ = try await backend.addPin(identifier: key)
                        await signalOfflineChange(manager: manager, key: key)
                        let files = try await backend.fileIdentifiers(inSubtreeOf: key)
                        for fileId in files {
                            try? await requestDownload(manager: manager, identifier: fileId)
                        }
                    case FPAction.unpin:
                        await backend.removePin(identifier: key)
                        await signalOfflineChange(manager: manager, key: key)
                    case FPAction.download:
                        let files = try await backend.fileIdentifiers(inSubtreeOf: key)
                        for fileId in files {
                            try await requestDownload(manager: manager, identifier: fileId)
                        }
                    case FPAction.evict:
                        if await backend.offline(identifier: key) { break }
                        let files = try await backend.fileIdentifiers(inSubtreeOf: key)
                        for fileId in files {
                            if await backend.offline(identifier: fileId) { continue }
                            try await evict(manager: manager, identifier: fileId)
                        }
                    default:
                        break
                    }
                    progress.completedUnitCount += 1
                }
                completionHandler(nil)
            } catch {
                completionHandler(fpMapError(error))
            }
        }
        return progress
    }

    private func signalOfflineChange(manager: NSFileProviderManager, key: String) async {
        await self.signal(manager: manager, .workingSet)
        guard let record = try? await backend.record(for: key) else {
            await self.signal(manager: manager, NSFileProviderItemIdentifier(key))
            return
        }
        if record.isDir {
            await self.signal(manager: manager, NSFileProviderItemIdentifier(record.id))
        }
        let parent = record.parentId.isEmpty ? FinderIdentifiers.root : record.parentId
        await self.signal(manager: manager, parent == FinderIdentifiers.root ? .rootContainer : NSFileProviderItemIdentifier(parent))
    }

    private func signal(manager: NSFileProviderManager, _ container: NSFileProviderItemIdentifier) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            manager.signalEnumerator(for: container) { _ in
                continuation.resume()
            }
        }
    }

    private func requestDownload(manager: NSFileProviderManager, identifier: String) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            manager.requestDownloadForItem(withIdentifier: NSFileProviderItemIdentifier(identifier), requestedRange: nil) { error in
                if let error {
                    // Already downloaded / not dataless is not an error for us.
                    let ns = error as NSError
                    if ns.domain == NSFileProviderErrorDomain && (ns.code == -1005 || ns.code == -2005) { return }
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
        }
    }

    private func evict(manager: NSFileProviderManager, identifier: String) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            manager.evictItem(identifier: NSFileProviderItemIdentifier(identifier)) { error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
        }
    }
}
