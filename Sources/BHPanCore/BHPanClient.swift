import Foundation

public protocol RemoteAPI: Sendable {
    func listDir(docid: String) async throws -> [DirEntry]
    func createDir(parent: String, name: String) async throws -> String
    func deleteFile(docid: String) async throws
    func deleteDir(docid: String) async throws
    func upload(parent: String, name: String, existingDocId: String?, fileURL: URL, length: Int64) async throws -> UploadedFile
    func download(docid: String, to: URL) async throws -> Int64
    func rename(docid: String, name: String, isDir: Bool) async throws
    func move(docid: String, destParentDocid: String, isDir: Bool) async throws -> String
}

public struct APIError: Error, LocalizedError, Equatable, Sendable {
    public var status: Int
    public var code: Int?
    public var message: String

    public init(status: Int, code: Int? = nil, message: String) {
        self.status = status
        self.code = code
        self.message = message
    }

    public var localizedDescription: String { message }
    public var errorDescription: String? { message }
}

/// efast API client (the API behind bhpan.buaa.edu.cn).
public actor BHPanClient: RemoteAPI {
    public private(set) var session: UserSession
    private let oauth: OAuthClient
    private let store: SessionStore?
    private let http: URLSession
    private let base: String

    public init(session: UserSession, store: SessionStore? = nil, http: URLSession? = nil) {
        self.session = session
        self.store = store
        self.oauth = OAuthClient(server: session.server, session: http)
        if let http {
            self.http = http
        } else {
            let config = URLSessionConfiguration.default
            config.timeoutIntervalForRequest = 30
            config.timeoutIntervalForResource = 600
            self.http = URLSession(configuration: config)
        }
        self.base = session.server + "/api/efast/v1"
    }

    // MARK: - Libraries

    public func libraries(_ category: LibraryCategory) async throws -> [Library] {
        let path = "/entry-doc-lib?type=\(category.rawValue)&sort=doc_lib_name&direction=asc"
        let data = try await send("GET", path)
        struct Raw: Decodable {
            let name: String
            let id: String
            let rev: String?
            let created_at: String?
            let modified_at: String?
        }
        let raw = try JSONDecoder().decode([Raw].self, from: data)
        return raw.map { Library(id: $0.id, name: $0.name, category: category, rev: $0.rev,
                                 created: .bhDate(iso: $0.created_at), modified: .bhDate(iso: $0.modified_at)) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    public func allLibraries() async throws -> [Library] {
        _ = try await validToken()
        let api = self
        return try await withThrowingTaskGroup(of: [Library].self) { group in
            for category in LibraryCategory.allCases {
                group.addTask { try await api.libraries(category) }
            }
            var result: [Library] = []
            for try await libraries in group { result += libraries }
            return result
        }
    }

    public func quota() async throws -> QuotaInfo {
        let data = try await send("GET", "/quota/user")
        struct Raw: Decodable {
            let allocated: Int64
            let used: Int64
        }
        let raw = try JSONDecoder().decode(Raw.self, from: data)
        return QuotaInfo(allocated: raw.allocated, used: raw.used)
    }

    // MARK: - Directory operations

    public func listDir(docid: String) async throws -> [DirEntry] {
        let data = try await send("POST", "/dir/list", body: ["docid": docid, "attr": false])
        struct Raw: Decodable {
            let docid: String
            let name: String
            let size: Int64?
            let rev: String?
            let modified: Int64?
            let create_time: Int64?
        }
        struct Response: Decodable {
            let dirs: [Raw]?
            let files: [Raw]?
        }
        let response = try JSONDecoder().decode(Response.self, from: data)
        let dirs = (response.dirs ?? []).map {
            DirEntry(docid: $0.docid, name: $0.name, isDir: true, size: -1, rev: $0.rev ?? "",
                     modified: .bhDate(micros: $0.modified), created: .bhDate(micros: $0.create_time))
        }
        let files = (response.files ?? []).map {
            DirEntry(docid: $0.docid, name: $0.name, isDir: false, size: $0.size ?? 0, rev: $0.rev ?? "",
                     modified: .bhDate(micros: $0.modified), created: .bhDate(micros: $0.create_time))
        }
        return dirs + files
    }

    public func createDir(parent: String, name: String) async throws -> String {
        let data = try await send("POST", "/dir/create", body: ["docid": parent, "name": name])
        struct Response: Decodable { let docid: String }
        return try JSONDecoder().decode(Response.self, from: data).docid
    }

    public func deleteFile(docid: String) async throws {
        _ = try await send("POST", "/file/delete", body: ["docid": docid])
    }

    public func deleteDir(docid: String) async throws {
        _ = try await send("POST", "/dir/delete", body: ["docid": docid])
    }

    /// Renames a file or folder (`ondup: 1` refuses a name collision with 403002039).
    public func rename(docid: String, name: String, isDir: Bool) async throws {
        _ = try await send("POST", "/file/rename", body: ["docid": docid, "name": name, "ondup": 1])
    }

    /// Moves a file or folder under `destParentDocid`. Returns the new docid: efast
    /// docids are path-based, so the prefix changes while the trailing object id stays.
    public func move(docid: String, destParentDocid: String, isDir: Bool) async throws -> String {
        let data = try await send("POST", isDir ? "/dir/move" : "/file/move",
                                  body: ["docid": docid, "destparent": destParentDocid, "ondup": 1])
        struct Response: Decodable { let docid: String? }
        if let moved = (try? JSONDecoder().decode(Response.self, from: data))?.docid, !moved.isEmpty {
            return moved
        }
        return FinderIdentifiers.docid(docid, replacingPrefix: docid, with: destParentDocid + "/" + FinderIdentifiers.docidLeaf(docid))
    }

    // MARK: - Search

    public func search(_ keyword: String, rows: Int = 25, start: Int = 0) async throws -> [SearchResult] {
        let body: [String: Any] = [
            "quick_search": true,
            "dimension": ["basename"],
            "keyword": keyword,
            "rows": rows,
            "start": start,
            "type": "doc",
        ]
        let data = try await sendRoot("POST", "/ecosearch/v1/file-search", body: body)
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let files = object["files"] as? [[String: Any]] else { return [] }
        func int64(_ value: Any?) -> Int64? {
            if let number = value as? NSNumber { return number.int64Value }
            if let text = value as? String { return Int64(text) }
            return nil
        }
        func string(_ value: Any?) -> String? {
            if let text = value as? String { return text }
            if let list = value as? [String] { return list.first }
            return nil
        }
        return files.compactMap { raw in
            guard let docid = raw["doc_id"] as? String, !docid.isEmpty else { return nil }
            let name = (raw["basename"] as? String) ?? string(raw["title"]) ?? ""
            let size = int64(raw["size"]) ?? 0
            let docType = string(raw["doc_type"]) ?? ""
            let isDir = size < 0 || docType == "folder"
            return SearchResult(docid: docid, name: name, isDir: isDir, size: size,
                                modified: .bhDate(micros: int64(raw["modified_at"])),
                                parentPath: raw["parent_path"] as? String)
        }
    }

    // MARK: - Revisions

    public func revisions(docid: String) async throws -> [FileRevision] {
        let data = try await send("POST", "/file/revisions", body: ["docid": docid])
        struct Raw: Decodable {
            let rev: String
            let name: String?
            let size: Int64?
            let modified: Int64?
            let editor: String?
        }
        let raw = try JSONDecoder().decode([Raw].self, from: data)
        return raw.map {
            FileRevision(rev: $0.rev, name: $0.name ?? "", size: $0.size ?? 0,
                         modified: .bhDate(micros: $0.modified), editor: $0.editor)
        }
    }

    public func restoreRevision(docid: String, rev: String) async throws -> FileRevision {
        let data = try await send("POST", "/file/restorerevision", body: ["docid": docid, "rev": rev])
        struct Raw: Decodable {
            let rev: String?
            let name: String?
            let size: Int64?
            let modified: Int64?
            let editor: String?
        }
        let raw = try JSONDecoder().decode(Raw.self, from: data)
        return FileRevision(rev: raw.rev ?? rev, name: raw.name ?? "", size: raw.size ?? 0,
                            modified: .bhDate(micros: raw.modified), editor: raw.editor)
    }

    // MARK: - Own share links

    public func listOwnShareLinks() async throws -> [OwnedShareLink] {
        var all: [OwnedShareLink] = []
        var offset = 0
        let limit = 100
        while true {
            let data = try await sendRoot("GET", "/doc-share/v1/docs-shared-with-anyone?offset=\(offset)&limit=\(limit)")
            let page = try Self.parseOwnShareLinksPage(data, server: session.server)
            all.append(contentsOf: page.links)
            offset += page.entries
            if page.entries == 0 || page.entries < limit || offset >= page.total { break }
        }
        return all
    }

    struct OwnShareLinksPage {
        let links: [OwnedShareLink]
        let entries: Int
        let total: Int
    }

    static func parseOwnShareLinksPage(_ data: Data, server: String) throws -> OwnShareLinksPage {
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw APIError(status: 500, message: "invalid share links response")
        }
        let entries = obj["entries"] as? [[String: Any]] ?? []
        let total = (obj["total_count"] as? Int) ?? entries.count
        var links: [OwnedShareLink] = []
        for entry in entries {
            guard let doc = entry["doc"] as? [String: Any] else { continue }
            let docid = (doc["id"] as? String) ?? ""
            let path = (doc["path"] as? String) ?? ""
            let isDir = (doc["type"] as? String) == "folder"
            let configs = entry["link_configs"] as? [[String: Any]] ?? []
            for cfg in configs {
                guard let id = cfg["id"] as? String else { continue }
                let password = cfg["password"] as? String
                let allow = cfg["allow"] as? [String]
                let createdAt = ShareLinkParsing.date(cfg["created_at"] as? String)?.timeIntervalSince1970
                    ?? Date().timeIntervalSince1970
                links.append(OwnedShareLink(
                    id: id,
                    title: (cfg["title"] as? String) ?? "",
                    url: OwnedShareLink.normalizedURL(id: id, server: server),
                    docid: docid.isEmpty ? nil : docid,
                    isDir: isDir,
                    path: path.isEmpty ? nil : path,
                    allow: allow,
                    expiresAt: cfg["expires_at"] as? String,
                    password: (password?.isEmpty ?? true) ? nil : password,
                    createdAt: createdAt,
                    accessedTimes: cfg["accessed_times"] as? Int,
                    limitedTimes: cfg["limited_times"] as? Int))
            }
        }
        return OwnShareLinksPage(links: links, entries: entries.count, total: total)
    }

    public func itemShareLinks(docid: String, isDir: Bool) async throws -> [OwnedShareLink] {
        let type = isDir ? "folder" : "file"
        let path = "/shared-link/v1/document/\(type)/\(Self.percentEncode(docid))?type=anonymous"
        let data = try await sendRoot("GET", path)
        struct Raw: Decodable {
            let id: String
            let title: String?
            let created_at: String?
            let expires_at: String?
            let password: String?
            let accessed_times: Int?
            let limited_times: Int?
        }
        let raw = try JSONDecoder().decode([Raw].self, from: data)
        return raw.map {
            OwnedShareLink(id: $0.id, title: $0.title ?? "",
                           url: OwnedShareLink.normalizedURL(id: $0.id, server: session.server),
                           docid: docid, isDir: isDir, expiresAt: $0.expires_at,
                           password: ($0.password?.isEmpty ?? true) ? nil : $0.password,
                           createdAt: ShareLinkParsing.date($0.created_at)?.timeIntervalSince1970 ?? Date().timeIntervalSince1970,
                           accessedTimes: $0.accessed_times, limitedTimes: $0.limited_times)
        }
    }

    public func createShareLink(docid: String, isDir: Bool, title: String, expiresAt: Date?, password: String?,
                                allow: [String] = ["display", "preview", "download"],
                                limitedTimes: Int = -1) async throws -> OwnedShareLink {
        let never = "1970-01-01T08:00:00+08:00"
        var expires = never
        if let expiresAt {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = TimeZone(identifier: "UTC")
            formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss'Z'"
            expires = formatter.string(from: expiresAt)
        }
        let body: [String: Any] = [
            "item": ["id": docid, "type": isDir ? "folder" : "file", "allow": allow],
            "title": title,
            "expires_at": expires,
            "password": password ?? "",
            "verify_mobile": false,
            "limited_times": limitedTimes,
        ]
        let data = try await sendRoot("POST", "/shared-link/v1/document/anonymous", body: body)
        struct Response: Decodable { let id: String }
        let id = try JSONDecoder().decode(Response.self, from: data).id
        return OwnedShareLink(id: id, title: title, url: OwnedShareLink.normalizedURL(id: id, server: session.server),
                              docid: docid, isDir: isDir, allow: allow, expiresAt: expires,
                              password: password, accessedTimes: 0, limitedTimes: limitedTimes)
    }

    /// Updates title / expiry / extraction code / permissions (empty password clears it). Server returns 204.
    public func updateShareLink(id: String, title: String, expiresAt: Date?, password: String?,
                                allow: [String] = ["display", "preview", "download"]) async throws {
        let never = "1970-01-01T08:00:00+08:00"
        var expires = never
        if let expiresAt {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = TimeZone(identifier: "UTC")
            formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss'Z'"
            expires = formatter.string(from: expiresAt)
        }
        let body: [String: Any] = [
            "item": ["allow": allow],
            "title": title,
            "expires_at": expires,
            "password": password ?? "",
            "verify_mobile": false,
            "limited_times": -1,
        ]
        _ = try await sendRoot("PUT", "/shared-link/v1/document/anonymous/\(Self.percentEncode(id))", body: body)
    }

    public func revokeShareLink(id: String) async throws {
        _ = try await sendRoot("DELETE", "/shared-link/v1/document/anonymous/\(Self.percentEncode(id))")
    }

    static func percentEncode(_ value: String) -> String {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    // MARK: - Transfer

    public func upload(parent: String, name: String, existingDocId: String?, fileURL: URL, length: Int64) async throws -> UploadedFile {
        try await uploadCancellable(parent: parent, name: name, existingDocId: existingDocId, fileURL: fileURL,
                                    length: length, isCancelled: nil)
    }

    public func uploadCancellable(parent: String, name: String, existingDocId: String?, fileURL: URL, length: Int64,
                                  isCancelled: (@Sendable () async -> Bool)?) async throws -> UploadedFile {
        try Task.checkCancellation()
        if let isCancelled, await isCancelled() { throw CancellationError() }
        if length > 8 * 1024 * 1024 {
            return try await uploadChunked(parent: parent, name: name, existingDocId: existingDocId, fileURL: fileURL,
                                           length: length, isCancelled: isCancelled)
        }
        var beginBody: [String: Any] = [
            "docid": existingDocId ?? parent,
            "length": length,
            "reqmethod": "PUT",
        ]
        beginBody["name"] = existingDocId == nil ? name : NSNull()
        let beginData = try await send("POST", "/file/osbeginupload", body: beginBody)
        struct Begin: Decodable {
            let docid: String
            let rev: String
            let authrequest: [String]
        }
        let begin = try JSONDecoder().decode(Begin.self, from: beginData)
        guard begin.authrequest.count >= 2, let url = URL(string: begin.authrequest[1]) else {
            throw APIError(status: 0, code: nil, message: L10n.t("上传地址无效", "Invalid upload address"))
        }
        var request = URLRequest(url: url)
        request.httpMethod = "PUT"
        for line in begin.authrequest.dropFirst(2) {
            if let range = line.range(of: ": ") {
                request.setValue(String(line[range.upperBound...]), forHTTPHeaderField: String(line[..<range.lowerBound]))
            }
        }
        let http = self.http
        let (responseData, response) = try await CancellableOperation.run(isCancelled: isCancelled) {
            try await http.upload(for: request, fromFile: fileURL)
        }
        guard let httpResponse = response as? HTTPURLResponse, (200..<300).contains(httpResponse.statusCode) else {
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            throw APIError(status: status, code: nil, message: L10n.t("上传内容失败: \(String(decoding: responseData.prefix(160), as: UTF8.self))", "Upload failed: \(String(decoding: responseData.prefix(160), as: UTF8.self))"))
        }
        if let isCancelled, await isCancelled() { throw CancellationError() }
        _ = try await send("POST", "/file/osendupload", body: ["docid": begin.docid, "rev": begin.rev])
        return UploadedFile(docid: begin.docid, rev: begin.rev, size: length, name: name)
    }

    /// Multipart upload (4 MB parts): init -> osuploadpart (signed PUT URLs) -> upload parts ->
    /// oscompleteupload (multipart/mixed XML + finalize authrequest) -> osendupload.
    private func uploadChunked(parent: String, name: String, existingDocId: String?, fileURL: URL, length: Int64,
                               isCancelled: (@Sendable () async -> Bool)? = nil) async throws -> UploadedFile {
        var initBody: [String: Any] = ["length": length]
        if let existingDocId {
            initBody["docid"] = existingDocId
        } else {
            initBody["docid"] = parent
            initBody["name"] = name
            initBody["ondup"] = 2
        }
        let initData = try await send("POST", "/file/osinitmultiupload", body: initBody)
        struct InitResponse: Decodable {
            let uploadid: String
            let docid: String
            let rev: String
        }
        let initResponse = try JSONDecoder().decode(InitResponse.self, from: initData)
        let chunkSize = 4 * 1024 * 1024
        let partCount = max(1, Int((length + Int64(chunkSize) - 1) / Int64(chunkSize)))
        let partsData = try await send("POST", "/file/osuploadpart",
                                       body: ["docid": initResponse.docid, "rev": initResponse.rev,
                                              "uploadid": initResponse.uploadid, "parts": "1-\(partCount)"])
        struct PartsResponse: Decodable { let authrequests: [String: [String]] }
        let authrequests = try JSONDecoder().decode(PartsResponse.self, from: partsData).authrequests
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }
        var partinfo: [String: [Any]] = [:]
        for index in 1...partCount {
            try Task.checkCancellation()
            if let isCancelled, await isCancelled() { throw CancellationError() }
            guard let entry = authrequests[String(index)], entry.count >= 2, let url = URL(string: entry[1]) else {
                throw APIError(status: 0, code: nil, message: L10n.t("分片上传地址无效", "Invalid part upload address"))
            }
            let chunk = try handle.read(upToCount: chunkSize) ?? Data()
            var request = URLRequest(url: url)
            request.httpMethod = entry[0]
            for line in entry.dropFirst(2) {
                if let range = line.range(of: ": ") {
                    let header = String(line[..<range.lowerBound])
                    if header.lowercased() == "x-as-userid" { continue }
                    request.setValue(String(line[range.upperBound...]), forHTTPHeaderField: header)
                }
            }
            var etag: String?
            var lastError: Error?
            let http = self.http
            for _ in 0..<3 {
                if let isCancelled, await isCancelled() { throw CancellationError() }
                do {
                    let (_, response) = try await CancellableOperation.run(isCancelled: isCancelled) {
                        try await http.upload(for: request, from: chunk)
                    }
                    guard let httpResponse = response as? HTTPURLResponse, (200..<300).contains(httpResponse.statusCode) else {
                        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                        throw APIError(status: status, code: nil, message: L10n.t("上传分片失败 (HTTP \(status))", "Part upload failed (HTTP \(status))"))
                    }
                    etag = httpResponse.value(forHTTPHeaderField: "Etag") ?? ""
                    if etag?.isEmpty ?? true {
                        throw APIError(status: 0, code: nil, message: L10n.t("分片响应缺少 ETag", "Part response is missing the ETag"))
                    }
                    lastError = nil
                    break
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    lastError = error
                }
            }
            if let lastError { throw lastError }
            partinfo["\(index)"] = [etag ?? "", chunk.count]
        }
        if let isCancelled, await isCancelled() { throw CancellationError() }
        let completeData = try await sendRawBody("POST", "/file/oscompleteupload",
                                                 body: ["partinfo": partinfo, "docid": initResponse.docid,
                                                        "rev": initResponse.rev, "uploadid": initResponse.uploadid])
        guard let multipart = String(data: completeData, encoding: .utf8) else {
            throw APIError(status: 0, code: nil, message: L10n.t("上传完成响应无效", "Invalid upload completion response"))
        }
        let xmlStart = multipart.range(of: "<CompleteMultipartUpload>")
        let xmlEnd = multipart.range(of: "</CompleteMultipartUpload>")
        let jsonMatch = multipart.range(of: #"\{\s*"authrequest"\s*:\s*\[.*?\]\s*\}"#, options: .regularExpression)
        guard let xmlStart, let xmlEnd, let jsonMatch else {
            throw APIError(status: 0, code: nil, message: L10n.t("上传完成响应解析失败", "Could not parse the upload completion response"))
        }
        let xml = String(multipart[xmlStart.lowerBound..<xmlEnd.upperBound])
        guard let jsonData = String(multipart[jsonMatch]).data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any],
              let authrequest = object["authrequest"] as? [String], authrequest.count >= 2,
              let finalizeURL = URL(string: authrequest[1]) else {
            throw APIError(status: 0, code: nil, message: L10n.t("上传完成地址无效", "Invalid upload completion address"))
        }
        var finalize = URLRequest(url: finalizeURL)
        finalize.httpMethod = authrequest[0]
        for line in authrequest.dropFirst(2) {
            if let range = line.range(of: ": ") {
                let header = String(line[..<range.lowerBound])
                if header.lowercased() == "x-as-userid" { continue }
                finalize.setValue(String(line[range.upperBound...]), forHTTPHeaderField: header)
            }
        }
        finalize.httpBody = Data(xml.utf8)
        if let isCancelled, await isCancelled() { throw CancellationError() }
        let http = self.http
        let (finalizeData, finalizeResponse) = try await CancellableOperation.run(isCancelled: isCancelled) {
            try await http.data(for: finalize)
        }
        guard let finalizeHTTP = finalizeResponse as? HTTPURLResponse, (200..<300).contains(finalizeHTTP.statusCode) else {
            let status = (finalizeResponse as? HTTPURLResponse)?.statusCode ?? 0
            throw APIError(status: status, code: nil, message: L10n.t("完成上传失败: \(String(decoding: finalizeData.prefix(160), as: UTF8.self))", "Could not finish the upload: \(String(decoding: finalizeData.prefix(160), as: UTF8.self))"))
        }
        if let isCancelled, await isCancelled() { throw CancellationError() }
        _ = try await send("POST", "/file/osendupload", body: ["docid": initResponse.docid, "rev": initResponse.rev])
        return UploadedFile(docid: initResponse.docid, rev: initResponse.rev, size: length, name: name)
    }

    public func download(docid: String, to destination: URL) async throws -> Int64 {
        try await downloadCancellable(docid: docid, to: destination, isCancelled: nil)
    }

    /// Downloads to `destination` through a partial file, resuming with HTTP Range after a
    /// transient failure and retrying up to three attempts with backoff. `progress` is
    /// called at most twice a second with (bytesDone, totalBytes).
    public func downloadCancellable(docid: String, to destination: URL, isCancelled: (@Sendable () async -> Bool)?,
                                    progress: (@Sendable (Int64, Int64) -> Void)? = nil) async throws -> Int64 {
        try Task.checkCancellation()
        if let isCancelled, await isCancelled() { throw CancellationError() }
        let data = try await send("POST", "/file/osdownload", body: ["docid": docid, "authtype": "QUERY_STRING"])
        struct Response: Decodable {
            let authrequest: [String]
            let size: Int64?
        }
        let response = try JSONDecoder().decode(Response.self, from: data)
        guard response.authrequest.count >= 2, let url = URL(string: response.authrequest[1]) else {
            throw APIError(status: 0, code: nil, message: L10n.t("下载地址无效", "Invalid download address"))
        }
        let fm = FileManager.default
        try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        let partial = destination.appendingPathExtension("part")
        defer { try? fm.removeItem(at: partial) }
        let config = (http.configuration.copy() as? URLSessionConfiguration) ?? URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 60
        config.timeoutIntervalForResource = 3600
        let expectedTotal = response.size ?? -1
        var lastError: Error?
        for attempt in 1...3 {
            try Task.checkCancellation()
            if let isCancelled, await isCancelled() { throw CancellationError() }
            let existing = ((try? fm.attributesOfItem(atPath: partial.path))?[.size] as? NSNumber)?.int64Value ?? 0
            do {
                let total = try await CancellableOperation.run(isCancelled: isCancelled) {
                    try await DownloadTaskRunner.run(url: url, partialURL: partial, existingBytes: existing,
                                                     expectedTotal: expectedTotal, configuration: config, progress: progress)
                }
                if fm.fileExists(atPath: destination.path) { try fm.removeItem(at: destination) }
                do {
                    try fm.moveItem(at: partial, to: destination)
                } catch {
                    try fm.copyItem(at: partial, to: destination)
                    try? fm.removeItem(at: partial)
                }
                let attrs = try fm.attributesOfItem(atPath: destination.path)
                return (attrs[.size] as? NSNumber)?.int64Value ?? total
            } catch let error as DownloadTaskError {
                switch error {
                case .badResponse:
                    lastError = APIError(status: 0, code: nil, message: L10n.t("无效响应", "Invalid response"))
                case .httpStatus(let status) where status == 416:
                    try? fm.removeItem(at: partial)
                    let message = L10n.t("下载失败 (HTTP \(status))", "Download failed (HTTP \(status))")
                    lastError = APIError(status: status, code: nil, message: message)
                case .httpStatus(let status) where status >= 500 || status == 408 || status == 429:
                    let message = L10n.t("下载失败 (HTTP \(status))", "Download failed (HTTP \(status))")
                    lastError = APIError(status: status, code: nil, message: message)
                case .httpStatus(let status):
                    let message = L10n.t("下载失败 (HTTP \(status))", "Download failed (HTTP \(status))")
                    throw APIError(status: status, code: nil, message: message)
                }
            } catch let error as URLError where BHPanClient.isTransient(error) {
                lastError = error
            } catch {
                throw error
            }
            if attempt < 3 {
                do {
                    try await Task.sleep(nanoseconds: UInt64(attempt) * 1_000_000_000)
                } catch {
                    throw CancellationError()
                }
            }
        }
        throw lastError ?? APIError(status: 0, code: nil, message: L10n.t("下载失败", "Download failed"))
    }

    static func isTransient(_ error: URLError) -> Bool {
        switch error.code {
        case .timedOut, .networkConnectionLost, .cannotConnectToHost, .dnsLookupFailed,
             .cannotFindHost, .notConnectedToInternet, .secureConnectionFailed, .badServerResponse:
            return true
        default:
            return false
        }
    }

    // MARK: - Transport

    private func validToken() async throws -> String {
        if !session.accessTokenNeedsRefresh() { return session.accessToken }
        try await refresh()
        return session.accessToken
    }

    private func refresh() async throws {
        do {
            if let store {
                session = try await SessionRefreshCoordinator.refreshIfNeeded(store: store, current: session)
            } else {
                let fresh = try await oauth.refresh(session: session)
                session = fresh
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as OAuthTokenRequestError where error.isAuthRejection {
            throw APIError(status: 401, code: nil,
                           message: L10n.t("登录已过期，请重新登录（\(error.localizedDescription)）",
                                            "Session expired — sign in again (\(error.localizedDescription))"))
        } catch let error as OAuthTokenRequestError {
            throw APIError(status: error.status, code: nil,
                           message: L10n.t("云盘服务暂时不可用 (HTTP \(error.status))，请稍后重试",
                                            "The drive service is temporarily unavailable (HTTP \(error.status)) — try again later"))
        } catch let error as URLError {
            throw APIError(status: 0, code: nil,
                           message: L10n.t("无法连接云盘，请稍后重试（\(error.localizedDescription)）",
                                            "Could not reach the drive — try again later (\(error.localizedDescription))"))
        } catch {
            throw APIError(status: 0, code: nil,
                           message: L10n.t("无法刷新登录令牌，请稍后重试（\(error.localizedDescription)）",
                                            "Could not refresh the sign-in token — try again later (\(error.localizedDescription))"))
        }
    }

    private func send(_ method: String, _ path: String, body: [String: Any]? = nil, retried: Bool = false) async throws -> Data {
        try await requestData(apiBase: base, method, path, body: body, retried: retried)
    }

    /// Root API (`<server>/api/...`) for services outside efast (ecosearch, shared-link).
    private func sendRoot(_ method: String, _ path: String, body: [String: Any]? = nil, retried: Bool = false) async throws -> Data {
        try await requestData(apiBase: session.server + "/api", method, path, body: body, retried: retried)
    }

    private func sendRawBody(_ method: String, _ path: String, body: [String: Any]? = nil, retried: Bool = false) async throws -> Data {
        try await requestData(apiBase: base, method, path, body: body, acceptsJSON: false, retried: retried)
    }

    private func requestData(apiBase: String, _ method: String, _ path: String, body: [String: Any]? = nil,
                             acceptsJSON: Bool = true, retried: Bool = false) async throws -> Data {
        let token = try await validToken()
        guard let url = URL(string: apiBase + path) else {
            throw APIError(status: 0, code: nil, message: L10n.t("无效 URL", "Invalid URL"))
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, response) = try await http.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw APIError(status: 0, code: nil, message: L10n.t("无效响应", "Invalid response"))
        }
        if httpResponse.statusCode == 401 && !retried {
            try await refresh()
            return try await requestData(apiBase: apiBase, method, path, body: body, acceptsJSON: acceptsJSON, retried: true)
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            let parsed = Self.parseError(data)
            throw APIError(status: httpResponse.statusCode, code: parsed.code, message: parsed.message ?? "HTTP \(httpResponse.statusCode)")
        }
        return data
    }

    static func parseError(_ data: Data) -> (code: Int?, message: String?) {
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            return (nil, text.isEmpty ? nil : String(text.prefix(160)))
        }
        let code = object["code"] as? Int
        let message = (object["message"] as? String) ?? (object["msg"] as? String) ?? (object["causemsg"] as? String)
        return (code, message)
    }
}
