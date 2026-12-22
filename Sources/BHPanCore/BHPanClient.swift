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
        }
        let raw = try JSONDecoder().decode([Raw].self, from: data)
        return raw.map { Library(id: $0.id, name: $0.name, category: category, rev: $0.rev) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    public func allLibraries() async throws -> [Library] {
        var result: [Library] = []
        for category in LibraryCategory.allCases {
            result += try await libraries(category)
        }
        return result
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
        }
        struct Response: Decodable {
            let dirs: [Raw]?
            let files: [Raw]?
        }
        let response = try JSONDecoder().decode(Response.self, from: data)
        let dirs = (response.dirs ?? []).map {
            DirEntry(docid: $0.docid, name: $0.name, isDir: true, size: -1, rev: $0.rev ?? "", modified: .bhDate(micros: $0.modified))
        }
        let files = (response.files ?? []).map {
            DirEntry(docid: $0.docid, name: $0.name, isDir: false, size: $0.size ?? 0, rev: $0.rev ?? "", modified: .bhDate(micros: $0.modified))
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

    // MARK: - Transfer

    public func upload(parent: String, name: String, existingDocId: String?, fileURL: URL, length: Int64) async throws -> UploadedFile {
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
            throw APIError(status: 0, code: nil, message: "上传地址无效")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "PUT"
        for line in begin.authrequest.dropFirst(2) {
            if let range = line.range(of: ": ") {
                request.setValue(String(line[range.upperBound...]), forHTTPHeaderField: String(line[..<range.lowerBound]))
            }
        }
        let (responseData, response) = try await http.upload(for: request, fromFile: fileURL)
        guard let httpResponse = response as? HTTPURLResponse, (200..<300).contains(httpResponse.statusCode) else {
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            throw APIError(status: status, code: nil, message: "上传内容失败: \(String(decoding: responseData.prefix(160), as: UTF8.self))")
        }
        _ = try await send("POST", "/file/osendupload", body: ["docid": begin.docid, "rev": begin.rev])
        return UploadedFile(docid: begin.docid, rev: begin.rev, size: length, name: name)
    }

    public func download(docid: String, to destination: URL) async throws -> Int64 {
        let data = try await send("POST", "/file/osdownload", body: ["docid": docid, "authtype": "QUERY_STRING"])
        struct Response: Decodable {
            let authrequest: [String]
            let size: Int64?
        }
        let response = try JSONDecoder().decode(Response.self, from: data)
        guard response.authrequest.count >= 2, let url = URL(string: response.authrequest[1]) else {
            throw APIError(status: 0, code: nil, message: "下载地址无效")
        }
        let (temporary, urlResponse) = try await http.download(from: url)
        guard let httpResponse = urlResponse as? HTTPURLResponse, (200..<300).contains(httpResponse.statusCode) else {
            let status = (urlResponse as? HTTPURLResponse)?.statusCode ?? 0
            throw APIError(status: status, code: nil, message: "下载失败 (HTTP \(status))")
        }
        let fm = FileManager.default
        try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: destination.path) {
            try fm.removeItem(at: destination)
        }
        do {
            try fm.moveItem(at: temporary, to: destination)
        } catch {
            try fm.copyItem(at: temporary, to: destination)
            try? fm.removeItem(at: temporary)
        }
        let attrs = try fm.attributesOfItem(atPath: destination.path)
        return (attrs[.size] as? NSNumber)?.int64Value ?? response.size ?? 0
    }

    // MARK: - Transport

    private func validToken() async throws -> String {
        if session.expiresAt.timeIntervalSinceNow > 120 { return session.accessToken }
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
        } catch {
            throw APIError(status: 401, code: nil, message: "登录已过期，请重新登录（\(error.localizedDescription)）")
        }
    }

    private func send(_ method: String, _ path: String, body: [String: Any]? = nil, retried: Bool = false) async throws -> Data {
        let token = try await validToken()
        guard let url = URL(string: base + path) else {
            throw APIError(status: 0, code: nil, message: "无效 URL")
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
            throw APIError(status: 0, code: nil, message: "无效响应")
        }
        if httpResponse.statusCode == 401 && !retried {
            try await refresh()
            return try await send(method, path, body: body, retried: true)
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
