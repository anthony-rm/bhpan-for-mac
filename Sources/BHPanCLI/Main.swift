import Foundation
import BHPanCore
import Darwin

struct CliError: Error, LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

enum Cli {
    static let valueOptions: Set<String> = ["--root", "--dest", "--account", "--password", "--server", "--interval", "--expires", "--title", "--rows", "--save", "--lang"]

    @main
    struct Entry {
        static func main() async {
            let args = Array(CommandLine.arguments.dropFirst())
            do {
                try await dispatch(args)
            } catch {
                FileHandle.standardError.write(Data("错误: \(error.localizedDescription)\n".utf8))
                exit(1)
            }
        }
    }

    static func dispatch(_ args: [String]) async throws {
        guard let command = args.first else {
            printUsage()
            return
        }
        let rest = Array(args.dropFirst())
        switch command {
        case "login": try await login(rest)
        case "logout":
            SessionStore().clear()
            print("已退出登录")
        case "status": try status()
        case "whoami": try await whoami()
        case "ls": try await ls(rest)
        case "mkdir": try await mkdir(rest)
        case "upload": try await upload(rest)
        case "download": try await download(rest)
        case "mv": try await mv(rest)
        case "link": try await link(rest)
        case "share": try await share(rest)
        case "search": try await search(rest)
        case "url": try await url(rest)
        case "revisions", "history": try await revisions(rest)
        case "restore": try await restore(rest)
        case "fav", "favorite": try await favorite(rest)
        case "pins": try await pins(rest)
        case "rm": try await rm(rest)
        case "sync": try await sync(rest)
        case "help", "--help", "-h": printUsage()
        default:
            printUsage()
            throw CliError(message: "未知命令: \(command)")
        }
    }

    // MARK: - Argument helpers

    static func parse(_ args: [String]) -> (positionals: [String], options: [String: String], flags: Set<String>) {
        var positionals: [String] = []
        var options: [String: String] = [:]
        var flags: Set<String> = []
        var index = 0
        while index < args.count {
            let arg = args[index]
            if arg.hasPrefix("--") {
                if valueOptions.contains(arg), index + 1 < args.count {
                    options[arg] = args[index + 1]
                    index += 2
                    continue
                }
                flags.insert(arg)
                index += 1
            } else if arg.hasPrefix("-"), arg.count > 1 {
                flags.insert(arg)
                index += 1
            } else {
                positionals.append(arg)
                index += 1
            }
        }
        return (positionals, options, flags)
    }

    // MARK: - Session

    static func requireSession() throws -> (session: UserSession, paths: BHPanPaths, store: SessionStore) {
        let paths = BHPanPaths.standard()
        let store = SessionStore(paths: paths)
        guard let session = store.load() else {
            throw CliError(message: "尚未登录，请先运行 `bhpan login`")
        }
        return (session, paths, store)
    }

    // MARK: - Commands

    static func login(_ args: [String]) async throws {
        let parsed = parse(args)
        let server = parsed.options["--server"] ?? AuthFlow.defaultServer
        let session: UserSession
        if parsed.flags.contains("--browser") {
            session = try await AuthFlow.browserLogin(server: server) { url in
                print("已打开浏览器；若未打开，请手动访问:\n\(url.absoluteString)")
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
                process.arguments = [url.absoluteString]
                try? process.run()
            }
        } else {
            let account = parsed.options["--account"] ?? prompt("学号: ")
            guard !account.isEmpty else { throw CliError(message: "缺少学号") }
            let password: String
            if let provided = parsed.options["--password"] ?? ProcessInfo.processInfo.environment["BHPAN_PASSWORD"] {
                password = provided
            } else {
                password = String(cString: getpass("密码: "))
            }
            guard !password.isEmpty else { throw CliError(message: "缺少密码") }
            session = try await AuthFlow.passwordLogin(server: server, account: account, password: password)
        }
        var final = session
        if final.account.isEmpty {
            let client = BHPanClient(session: final)
            if let library = try? await client.libraries(.personal).first {
                final.account = library.name
            }
        }
        try SessionStore().save(final)
        print("已登录 \(final.account) @ \(final.server)")
    }

    static func status() throws {
        let paths = BHPanPaths.standard()
        let config = ConfigStore(paths: paths).load()
        let state = SyncStateStore(paths: paths).load()
        print("数据目录: \(paths.root.path)")
        if let session = SessionStore(paths: paths).load() {
            let formatter = ISO8601DateFormatter()
            print("账号: \(session.account)")
            print("服务器: \(session.server)")
            print("令牌到期: \(formatter.string(from: session.expiresAt))")
        } else {
            print("未登录")
        }
        print("同步文件夹: \(config.expandedLocalRoot)")
        print("同步状态: \(state.libraries.count) 个文档库, \(state.libraries.values.reduce(0) { $0 + $1.entries.count }) 个条目")
    }

    static func whoami() async throws {
        let (session, _, store) = try requireSession()
        let client = BHPanClient(session: session, store: store)
        let libraries = try await client.allLibraries()
        print("账号: \(session.account)")
        for category in LibraryCategory.allCases {
            let count = libraries.filter { $0.category == category }.count
            print("\(category.folderName): \(count)")
        }
    }

    static func ls(_ args: [String]) async throws {
        let parsed = parse(args)
        let (session, _, store) = try requireSession()
        let client = BHPanClient(session: session, store: store)
        let libraries = try await client.allLibraries()
        guard let target = parsed.positionals.first else {
            for category in LibraryCategory.allCases {
                let libs = libraries.filter { $0.category == category }
                guard !libs.isEmpty else { continue }
                print("\(category.folderName)/")
                for lib in libs {
                    print("  \(lib.name)")
                }
            }
            return
        }
        let resolver = RemotePathResolver(libraries: libraries, api: client)
        let resolved = try await resolver.resolve(target)
        if resolved.isDir {
            let entries = try await client.listDir(docid: resolved.docid)
            if parsed.flags.contains("--json") {
                let payload = entries.map { entry -> [String: Any] in
                    ["name": entry.name, "docid": entry.docid, "isDir": entry.isDir, "size": entry.size,
                     "rev": entry.rev, "modified": ISO8601DateFormatter().string(from: entry.modified)]
                }
                print(String(decoding: try JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]), as: UTF8.self))
            } else {
                for entry in entries {
                    let size = entry.isDir ? "-" : ByteCountFormatter.string(fromByteCount: entry.size, countStyle: .file)
                    print("\(entry.isDir ? "d" : "-")  \(size)\t\(entry.name)")
                }
            }
        } else {
            print(target)
        }
    }

    static func mkdir(_ args: [String]) async throws {
        let parsed = parse(args)
        guard parsed.positionals.count == 2 else { throw CliError(message: "用法: bhpan mkdir <父目录> <名称>") }
        let (session, _, store) = try requireSession()
        let client = BHPanClient(session: session, store: store)
        let libraries = try await client.allLibraries()
        let resolver = RemotePathResolver(libraries: libraries, api: client)
        let parent = try await resolver.resolve(parsed.positionals[0])
        guard parent.isDir else { throw CliError(message: "父路径不是目录") }
        let docid = try await client.createDir(parent: parent.docid, name: parsed.positionals[1])
        print(docid)
    }

    static func upload(_ args: [String]) async throws {
        let parsed = parse(args)
        guard parsed.positionals.count == 2 else { throw CliError(message: "用法: bhpan upload <本地文件或目录> <远端目录>") }
        let (session, _, store) = try requireSession()
        let client = BHPanClient(session: session, store: store)
        let libraries = try await client.allLibraries()
        let resolver = RemotePathResolver(libraries: libraries, api: client)
        let localURL = URL(fileURLWithPath: (parsed.positionals[0] as NSString).expandingTildeInPath)
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: localURL.path, isDirectory: &isDir) else {
            throw CliError(message: "本地路径不存在: \(localURL.path)")
        }
        let parent = try await resolver.resolve(parsed.positionals[1])
        guard parent.isDir else { throw CliError(message: "远端目标不是目录") }
        if isDir.boolValue {
            let rootDocid = try await uploadDirectory(localURL, parentDocid: parent.docid, client: client)
            print("已上传目录 \(localURL.lastPathComponent) → \(rootDocid)")
            return
        }
        let attributes = try FileManager.default.attributesOfItem(atPath: localURL.path)
        let size = (attributes[.size] as? NSNumber)?.int64Value ?? 0
        let uploaded = try await client.upload(parent: parent.docid, name: localURL.lastPathComponent, existingDocId: nil, fileURL: localURL, length: size)
        print("已上传 \(uploaded.name) (\(uploaded.size) B) \(uploaded.docid)")
    }

    static func uploadDirectory(_ localDir: URL, parentDocid: String, client: BHPanClient) async throws -> String {
        try await client.uploadDirectory(at: localDir, parentDocid: parentDocid)
    }

    static func download(_ args: [String]) async throws {
        let parsed = parse(args)
        guard let remote = parsed.positionals.first else { throw CliError(message: "用法: bhpan download <远端文件> [本地路径]") }
        let (session, paths, store) = try requireSession()
        let client = BHPanClient(session: session, store: store)
        let libraries = try await client.allLibraries()
        let resolver = RemotePathResolver(libraries: libraries, api: client)
        let resolved = try await resolver.resolve(remote)
        guard !resolved.isDir else { throw CliError(message: "不支持下载整个目录，请使用 sync") }
        let destination: URL
        if parsed.positionals.count > 1 {
            destination = URL(fileURLWithPath: (parsed.positionals[1] as NSString).expandingTildeInPath)
        } else {
            destination = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent((remote as NSString).lastPathComponent)
        }
        try paths.ensureTempDir()
        let temporary = paths.tempDir.appendingPathComponent(UUID().uuidString)
        let length = try await client.download(docid: resolved.docid, to: temporary)
        let fm = FileManager.default
        try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: destination.path) { try fm.removeItem(at: destination) }
        do {
            try fm.moveItem(at: temporary, to: destination)
        } catch {
            try fm.copyItem(at: temporary, to: destination)
            try? fm.removeItem(at: temporary)
        }
        print("已下载 \(destination.path) (\(length) B)")
    }

    static func mv(_ args: [String]) async throws {
        let parsed = parse(args)
        guard parsed.positionals.count == 2 else { throw CliError(message: "用法: bhpan mv <远端源> <远端目标>") }
        let source = parsed.positionals[0]
        let destination = parsed.positionals[1]
        let (session, _, store) = try requireSession()
        let client = BHPanClient(session: session, store: store)
        let libraries = try await client.allLibraries()
        let resolver = RemotePathResolver(libraries: libraries, api: client)
        let resolved = try await resolver.resolve(source)
        guard resolved.docid != resolved.library.id else { throw CliError(message: "不能移动文档库") }
        let sourceName = String(source.split(separator: "/").last ?? "")
        let leaf = FinderIdentifiers.docidLeaf(resolved.docid)
        let suffix = "/" + leaf
        let sourceParentDocid = resolved.docid.hasSuffix(suffix) ? String(resolved.docid.dropLast(suffix.count)) : resolved.library.id

        var destParentDocid: String
        var newName: String
        if let target = try? await resolver.resolve(destination), target.isDir {
            destParentDocid = target.docid
            newName = sourceName
        } else {
            let components = destination.split(separator: "/")
            guard let name = components.last else { throw CliError(message: "缺少目标名称") }
            let parentPath = components.dropLast().joined(separator: "/")
            if parentPath.isEmpty {
                guard let personal = libraries.first(where: { $0.category == .personal }) else {
                    throw CliError(message: "未找到个人文档库")
                }
                destParentDocid = personal.id
            } else {
                let parent = try await resolver.resolve(parentPath)
                guard parent.isDir else { throw CliError(message: "目标父路径不是目录") }
                destParentDocid = parent.docid
            }
            newName = String(name)
        }

        var docid = resolved.docid
        if destParentDocid != sourceParentDocid {
            docid = try await client.move(docid: docid, destParentDocid: destParentDocid, isDir: resolved.isDir)
        }
        if newName != sourceName {
            try await client.rename(docid: docid, name: newName, isDir: resolved.isDir)
        }
        print("已移动 \(source) → \(destination)")
    }

    static func link(_ args: [String]) async throws {
        let parsed = parse(args)
        guard let raw = parsed.positionals.first else {
            throw CliError(message: "用法: bhpan link <分享链接> [--password <提取码>] [--json] [--save <远端目录>]")
        }
        guard let linkID = ShareLinkClient.linkID(from: raw) else { throw CliError(message: "链接格式不正确") }
        var server = AuthFlow.defaultServer
        if let url = URL(string: raw), let scheme = url.scheme, let host = url.host {
            server = scheme + "://" + host
        }
        let password = parsed.options["--password"] ?? ProcessInfo.processInfo.environment["BHPAN_LINK_PASSWORD"]
        let client = ShareLinkClient(server: server)
        let info = try await client.info(linkID: linkID)
        let link = ShareLink(id: linkID, url: server + "/link/" + linkID, title: info.title ?? linkID,
                             password: (password?.isEmpty ?? true) ? nil : password)
        if let savePath = parsed.options["--save"] {
            let (session, _, store) = try requireSession()
            let api = BHPanClient(session: session, store: store)
            let libraries = try await api.allLibraries()
            let resolver = RemotePathResolver(libraries: libraries, api: api)
            let dest = try await resolver.resolve(savePath)
            guard dest.isDir else { throw CliError(message: "远端目标不是目录") }
            let created = try await ShareLinkImporter.importLink(link, linkClient: client, api: api, intoParent: dest.docid,
                                                                 name: info.title ?? linkID) { done, total, current in
                if total > 0, !current.isEmpty {
                    print("  [\(done)/\(total)] \(current)")
                }
            }
            print("已保存到 \(savePath)  \(created)")
            return
        }
        var entries = try await client.entries(for: link)
        if entries.count == 1, entries[0].isDir {
            entries = try await client.listDir(link, docid: entries[0].docid)
        }
        if parsed.positionals.count >= 3 {
            let wanted = parsed.positionals[1]
            let destination = URL(fileURLWithPath: (parsed.positionals[2] as NSString).expandingTildeInPath)
            guard let entry = entries.first(where: { $0.name == wanted }) else { throw CliError(message: "未找到: \(wanted)") }
            guard !entry.isDir else { throw CliError(message: "不支持下载整个目录") }
            let length = try await client.download(link, docid: entry.docid, rev: entry.rev, to: destination)
            print("已下载 \(destination.path) (\(length) B)")
            return
        }
        if parsed.flags.contains("--json") {
            let payload: [String: Any] = [
                "id": linkID, "title": link.title, "passwordRequired": info.passwordRequired,
                "expiresAt": info.expiresAt ?? "", "entries": entries.map { entry -> [String: Any] in
                    ["name": entry.name, "docid": entry.docid, "isDir": entry.isDir, "size": entry.size, "rev": entry.rev]
                },
            ]
            if let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]) {
                print(String(decoding: data, as: UTF8.self))
            }
            return
        }
        print("标题: \(link.title)")
        if let expires = info.expiresDate {
            print("有效期至: \(ISO8601DateFormatter().string(from: expires))")
        } else {
            print("有效期: 永久")
        }
        if info.passwordRequired { print("需要提取码: 是") }
        if info.verifyMobile { print("需要手机验证: 是") }
        for entry in entries {
            let size = entry.isDir ? "-" : ByteCountFormatter.string(fromByteCount: entry.size, countStyle: .file)
            print("\(entry.isDir ? "d" : "-")  \(size)\t\(entry.name)")
        }
    }

    static func share(_ args: [String]) async throws {
        let parsed = parse(args)
        let store = OwnedLinkStore()
        if parsed.positionals.first == "rm" {
            guard parsed.positionals.count >= 2 else { throw CliError(message: "用法: bhpan share rm <链接 ID 或 URL>") }
            guard let linkID = ShareLinkClient.linkID(from: parsed.positionals[1]) else { throw CliError(message: "链接格式不正确") }
            let (session, _, sessionStore) = try requireSession()
            let client = BHPanClient(session: session, store: sessionStore)
            try await client.revokeShareLink(id: linkID)
            _ = try? store.remove(id: linkID)
            print("已取消分享 \(linkID)")
            return
        }
        if parsed.positionals.first == "list" {
            let (session, _, sessionStore) = try requireSession()
            let client = BHPanClient(session: session, store: sessionStore)
            let links = try await client.listOwnShareLinks()
            if links.isEmpty {
                print("没有分享链接")
                return
            }
            for link in links {
                let expiry = link.expiresDate.map { ISO8601DateFormatter().string(from: $0) } ?? "永久"
                print("\(link.id)\t\(link.title)\t\(expiry)\t\(link.path ?? "-")\t\(link.url)")
            }
            return
        }
        if parsed.positionals.first == "ls" {
            guard parsed.positionals.count >= 2 else { throw CliError(message: "用法: bhpan share ls <远端路径>") }
            let (client, _, resolver) = try await ambientClient()
            let resolved = try await resolver.resolve(parsed.positionals[1])
            let links = try await client.itemShareLinks(docid: resolved.docid, isDir: resolved.isDir)
            if links.isEmpty {
                print("该路径没有匿名分享链接")
                return
            }
            for link in links {
                print("\(link.id)\t\(link.title)\t\(link.url)")
            }
            return
        }
        if parsed.positionals.first == "edit" {
            guard parsed.positionals.count >= 2 else {
                throw CliError(message: "用法: bhpan share edit <ID或URL> [--title 名称] [--expires YYYY-MM-DD|never] [--password <提取码>] [--clear-password]")
            }
            guard let linkID = ShareLinkClient.linkID(from: parsed.positionals[1]) else { throw CliError(message: "链接格式不正确") }
            var links = store.load()
            guard let index = links.firstIndex(where: { $0.id == linkID }) else {
                throw CliError(message: "本地记录中未找到该链接，请先在本应用中创建或从路径查看")
            }
            let current = links[index]
            let (session, _, sessionStore) = try requireSession()
            let client = BHPanClient(session: session, store: sessionStore)
            let title = parsed.options["--title"] ?? current.title
            let utc = DateFormatter()
            utc.locale = Locale(identifier: "en_US_POSIX")
            utc.timeZone = TimeZone(identifier: "UTC")
            utc.dateFormat = "yyyy-MM-dd'T'HH:mm:ss'Z'"
            var expiresAt = current.expiresDate
            if let raw = parsed.options["--expires"] {
                if raw == "never" {
                    expiresAt = nil
                } else {
                    let dayFormatter = DateFormatter()
                    dayFormatter.locale = Locale(identifier: "en_US_POSIX")
                    dayFormatter.timeZone = .current
                    dayFormatter.dateFormat = "yyyy-MM-dd"
                    guard let day = dayFormatter.date(from: raw) else { throw CliError(message: "--expires 需要 YYYY-MM-DD 或 never") }
                    expiresAt = day.addingTimeInterval(86399)
                }
            }
            var password = current.password
            if let raw = parsed.options["--password"] { password = raw.isEmpty ? nil : raw }
            if parsed.flags.contains("--clear-password") { password = nil }
            try await client.updateShareLink(id: linkID, title: title, expiresAt: expiresAt, password: password)
            var updated = current
            updated.title = title
            updated.expiresAt = expiresAt.map { utc.string(from: $0) } ?? "1970-01-01T08:00:00+08:00"
            updated.password = password
            links[index] = updated
            try store.save(links)
            print("已更新分享链接: \(updated.url)")
            return
        }
        if parsed.positionals.isEmpty {
            let links = store.load()
            if links.isEmpty { print("尚未创建分享链接"); return }
            for link in links {
                let state: String
                if link.isExpired() {
                    state = "已过期"
                } else if let expires = link.expiresDate {
                    state = "到期 " + ISO8601DateFormatter().string(from: expires)
                } else {
                    state = "永久"
                }
                let visits = link.accessedTimes.map { "\($0) 次访问" } ?? "-"
                print("\(link.id)\t\(state)\t\(visits)\t\(link.title)\t\(link.url)")
            }
            return
        }
        let (client, _, resolver) = try await ambientClient()
        let path = parsed.positionals[0]
        let resolved = try await resolver.resolve(path)
        guard resolved.docid != resolved.library.id else { throw CliError(message: "不能分享整个文档库") }
        let title = parsed.options["--title"] ?? String(path.split(separator: "/").last ?? "")
        var expiresAt: Date?
        if let raw = parsed.options["--expires"] {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = .current
            formatter.dateFormat = "yyyy-MM-dd"
            guard let day = formatter.date(from: raw) else { throw CliError(message: "--expires 需要 YYYY-MM-DD 格式") }
            expiresAt = day.addingTimeInterval(86399)
        }
        let password = parsed.options["--password"]
        let link = try await client.createShareLink(docid: resolved.docid, isDir: resolved.isDir, title: title,
                                                     expiresAt: expiresAt, password: (password?.isEmpty ?? true) ? nil : password)
        _ = try? store.add(link)
        print("已创建分享链接: \(link.url)")
        if link.password != nil { print("提取码: 已设置") }
    }

    static func search(_ args: [String]) async throws {
        let parsed = parse(args)
        guard let keyword = parsed.positionals.first else { throw CliError(message: "用法: bhpan search <关键词> [--rows N] [--json]") }
        let (client, _, _) = try await ambientClient()
        let rows = Int(parsed.options["--rows"] ?? "") ?? 25
        let results = try await client.search(keyword, rows: rows)
        if parsed.flags.contains("--json") {
            let payload = results.map { item -> [String: Any] in
                ["name": item.name, "docid": item.docid, "isDir": item.isDir, "size": item.size,
                 "modified": ISO8601DateFormatter().string(from: item.modified), "parentPath": item.parentPath ?? "",
                 "webURL": WebURL.item(docid: item.docid, isDir: item.isDir)?.absoluteString ?? ""]
            }
            print(String(decoding: try JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]), as: UTF8.self))
            return
        }
        for item in results {
            let size = item.isDir ? "-" : ByteCountFormatter.string(fromByteCount: item.size, countStyle: .file)
            print("\(item.isDir ? "d" : "-")  \(size)\t\(item.name)")
        }
        if results.isEmpty { print("未找到匹配项") }
    }

    static func url(_ args: [String]) async throws {
        let parsed = parse(args)
        guard let path = parsed.positionals.first else { throw CliError(message: "用法: bhpan url <远端路径> [--open]") }
        let (_, _, resolver) = try await ambientClient()
        let resolved = try await resolver.resolve(path)
        let server = SessionStore().load()?.server ?? AuthFlow.defaultServer
        let language = parsed.options["--lang"] ?? "zh-cn"
        guard let target = WebURL.item(docid: resolved.docid, isDir: resolved.isDir, server: server, language: language) else {
            throw CliError(message: "无法生成网页链接")
        }
        print(target.absoluteString)
        if parsed.flags.contains("--open") {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
            process.arguments = [target.absoluteString]
            try? process.run()
        }
    }

    static func revisions(_ args: [String]) async throws {
        let parsed = parse(args)
        guard let path = parsed.positionals.first else { throw CliError(message: "用法: bhpan revisions <远端文件>") }
        let (client, _, resolver) = try await ambientClient()
        let resolved = try await resolver.resolve(path)
        guard !resolved.isDir else { throw CliError(message: "目录没有版本历史") }
        let revisions = try await client.revisions(docid: resolved.docid)
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        for (index, item) in revisions.enumerated() {
            let size = ByteCountFormatter.string(fromByteCount: item.size, countStyle: .file)
            print("#\(index + 1)  \(formatter.string(from: item.modified))  \(size)  \(item.rev)  \(item.editor ?? "")")
        }
        if revisions.isEmpty { print("没有历史版本") }
    }

    static func restore(_ args: [String]) async throws {
        let parsed = parse(args)
        guard parsed.positionals.count >= 2 else { throw CliError(message: "用法: bhpan restore <远端文件> <版本号|rev>") }
        let (client, _, resolver) = try await ambientClient()
        let resolved = try await resolver.resolve(parsed.positionals[0])
        guard !resolved.isDir else { throw CliError(message: "目录没有版本历史") }
        let selector = parsed.positionals[1].replacingOccurrences(of: "#", with: "")
        let targetRev: String
        if let index = Int(selector), index >= 1 {
            let revisions = try await client.revisions(docid: resolved.docid)
            guard index <= revisions.count else { throw CliError(message: "版本号超出范围（共 \(revisions.count) 个版本）") }
            targetRev = revisions[index - 1].rev
        } else {
            targetRev = parsed.positionals[1]
        }
        let restored = try await client.restoreRevision(docid: resolved.docid, rev: targetRev)
        print("已恢复到版本 \(targetRev)，新版本 rev: \(restored.rev)")
    }

    static func favorite(_ args: [String]) async throws {
        let parsed = parse(args)
        let store = FavoriteStore()
        let action = parsed.positionals.first ?? "ls"
        switch action {
        case "add":
            guard parsed.positionals.count >= 2 else { throw CliError(message: "用法: bhpan fav add <远端路径>") }
            let (_, _, resolver) = try await ambientClient()
            let resolved = try await resolver.resolve(parsed.positionals[1])
            let name = String(parsed.positionals[1].split(separator: "/").last ?? "")
            let item = FavoriteItem(id: FinderIdentifiers.stableIdentifier(forDocid: resolved.docid), name: name,
                                    docid: resolved.docid, isDir: resolved.isDir)
            let items = try store.add(item)
            print("已收藏 \(name)（共 \(items.count) 个）")
        case "rm", "remove":
            guard parsed.positionals.count >= 2 else { throw CliError(message: "用法: bhpan fav rm <序号|ID>") }
            var items = store.load()
            if let index = Int(parsed.positionals[1]), index >= 1, index <= items.count {
                items.remove(at: index - 1)
            } else {
                items.removeAll { $0.id == parsed.positionals[1] || $0.name == parsed.positionals[1] }
            }
            try store.save(items)
            print("已移除，剩余 \(items.count) 个收藏")
        default:
            let items = store.load()
            if items.isEmpty { print("暂无收藏"); return }
            for (index, item) in items.enumerated() {
                print("\(index + 1)\t\(item.isDir ? "d" : "-")\t\(item.name)\t\(item.id)")
            }
        }
    }

    static func pins(_ args: [String]) async throws {
        let parsed = parse(args)
        let store = PinStore()
        if parsed.positionals.first == "rm", parsed.positionals.count >= 2 {
            var pins = store.load()
            if let index = Int(parsed.positionals[1]), index >= 1, index <= pins.count {
                pins.remove(at: index - 1)
            } else {
                pins.removeAll { $0.id == parsed.positionals[1] || $0.name == parsed.positionals[1] }
            }
            try store.save(pins)
            print("已取消离线标记，剩余 \(pins.count) 个")
            return
        }
        let items = store.load()
        if items.isEmpty { print("暂无离线标记（在 Finder 中右键「保持离线」）"); return }
        for (index, item) in items.enumerated() {
            print("\(index + 1)\t\(item.isDir ? "d" : "-")\t\(item.name)\t\(item.id)")
        }
    }

    static func ambientClient() async throws -> (BHPanClient, [Library], RemotePathResolver) {
        let (session, _, store) = try requireSession()
        let client = BHPanClient(session: session, store: store)
        let libraries = try await client.allLibraries()
        return (client, libraries, RemotePathResolver(libraries: libraries, api: client))
    }

    static func rm(_ args: [String]) async throws {
        let parsed = parse(args)
        guard let remote = parsed.positionals.first else { throw CliError(message: "用法: bhpan rm <远端路径>") }
        let (session, _, store) = try requireSession()
        let client = BHPanClient(session: session, store: store)
        let libraries = try await client.allLibraries()
        let resolver = RemotePathResolver(libraries: libraries, api: client)
        let resolved = try await resolver.resolve(remote)
        if resolved.isDir {
            try await client.deleteDir(docid: resolved.docid)
        } else {
            try await client.deleteFile(docid: resolved.docid)
        }
        print("已删除 \(remote)")
    }

    static func sync(_ args: [String]) async throws {
        let parsed = parse(args)
        let (session, paths, store) = try requireSession()
        let config = ConfigStore(paths: paths).load()
        let stateStore = SyncStateStore(paths: paths)
        var stateFile = stateStore.load()
        let client = BHPanClient(session: session, store: store)
        let libraries = try await client.allLibraries()
        let engine = SyncEngine()
        let watch = parsed.flags.contains("--watch")

        if let root = parsed.options["--root"] {
            guard let dest = parsed.options["--dest"] else {
                throw CliError(message: "--root 需要配合 --dest <本地目录>")
            }
            let resolver = RemotePathResolver(libraries: libraries, api: client)
            let resolved = try await resolver.resolve(root)
            guard resolved.isDir else { throw CliError(message: "同步根必须是目录") }
            let localDir = URL(fileURLWithPath: (dest as NSString).expandingTildeInPath, isDirectory: true)
            try FileManager.default.createDirectory(at: localDir, withIntermediateDirectories: true)
            var libraryState = stateFile.libraries[resolved.docid] ?? LibrarySyncState(libraryId: resolved.docid)
            libraryState.localPath = localDir.path
            let fs = RealFileSystem(root: localDir, tempDirectory: paths.tempDir)
            let report = await engine.sync(rootDocid: resolved.docid, localDir: localDir, state: &libraryState, api: client, fs: fs)
            stateFile.libraries[resolved.docid] = libraryState
            try stateStore.save(stateFile)
            printReport(label: root, report: report, json: parsed.flags.contains("--json"))
            return
        }

        var targets = libraries.filter { $0.category == .personal }
        guard !targets.isEmpty else { throw CliError(message: "未找到个人文档库；可使用 --root/--dest 指定目录") }

        repeat {
            for library in targets {
                let localDir = URL(fileURLWithPath: config.expandedLocalRoot)
                    .appendingPathComponent(library.category.folderName, isDirectory: true)
                    .appendingPathComponent(PathRules.sanitizeComponent(library.name), isDirectory: true)
                try FileManager.default.createDirectory(at: localDir, withIntermediateDirectories: true)
                var libraryState = stateFile.libraries[library.id] ?? LibrarySyncState(libraryId: library.id)
                libraryState.localPath = localDir.path
                let fs = RealFileSystem(root: localDir, tempDirectory: paths.tempDir)
                let report = await engine.sync(rootDocid: library.id, localDir: localDir, state: &libraryState, api: client, fs: fs)
                stateFile.libraries[library.id] = libraryState
                try stateStore.save(stateFile)
                printReport(label: "\(library.category.folderName)/\(library.name)", report: report, json: parsed.flags.contains("--json"))
            }
            if !watch { break }
            try await Task.sleep(nanoseconds: UInt64(max(config.syncIntervalSeconds, 5) * 1_000_000_000))
        } while true
    }

    static func printReport(label: String, report: SyncReport, json: Bool) {
        if json {
            let payload: [String: Any] = [
                "root": label, "localRoot": report.localRoot, "downloaded": report.downloaded,
                "uploaded": report.uploaded, "deletedRemote": report.deletedRemote,
                "deletedLocal": report.deletedLocal, "conflicts": report.conflicts, "errors": report.errors,
            ]
            if let data = try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys]) {
                print(String(decoding: data, as: UTF8.self))
            }
            return
        }
        print("\(label): 下载 \(report.downloaded) · 上传 \(report.uploaded) · 删除远端 \(report.deletedRemote) · 删除本地 \(report.deletedLocal) · 冲突 \(report.conflicts)")
        for error in report.errors {
            print("  ! \(error)")
        }
    }

    static func prompt(_ text: String) -> String {
        print(text, terminator: "")
        return readLine()?.trimmingCharacters(in: .whitespaces) ?? ""
    }

    static func printUsage() {
        print("""
        bhpan — 北航云盘命令行

        用法: bhpan <命令> [参数]

          login [--browser] [--account 学号] [--server URL]
                                登录（默认学号+密码；--browser 走浏览器统一认证）
          logout                退出登录
          whoami                显示账号与文档库数量
          status                显示配置与同步状态
          ls [路径] [--json]    列出文档库或目录
          mkdir <父目录> <名称>  新建目录
          upload <本地文件或目录> <远端目录>
                                上传文件或整个目录（>8 MB 自动分片上传）
          download <远端文件> [本地路径]
          mv <远端源> <远端目标> 移动或重命名文件/目录
          link <分享链接> [--password <提取码>] [--json] [--save <远端目录>]
                                查看分享链接内容；`link <链接> <文件名> <本地路径>` 下载单个文件；
                                `--save` 将链接内容保存到自己的网盘
          share [list | ls <路径> | edit <ID或URL> [--title 名称] [--expires YYYY-MM-DD|never] [--password <提取码>] [--clear-password] | rm <ID或URL> | <远端路径> [--expires YYYY-MM-DD] [--password <提取码>] [--title 名称]]
                                创建/查看/编辑/取消自己的分享链接；不带参数列出本地记录的链接
          search <关键词> [--rows N] [--json]
          url <远端路径> [--open]  打印/打开对应网页地址
          revisions <远端文件>     列出历史版本
          restore <远端文件> <版本号|rev>
                                恢复历史版本
          fav [add <路径> | rm <序号|ID>]   收藏/快捷位置
          pins [rm <序号|ID>]      查看/移除离线标记
          rm <远端路径>
          sync [--root <远端目录> --dest <本地目录>] [--watch] [--json]
                                同步已启用的文档库；或同步指定目录到本地

        路径示例: 我的文档库/安泰_73246201/notes/  （裸路径默认在个人文档库内解析）
        数据目录: 默认 ~/Library/Application Support/BHPan，可用 BHPAN_HOME 覆盖
        """)
    }
}
