import Foundation
import Testing
@testable import BHPanCore

private func makeLibraryAPI() -> (FakeRemoteAPI, [Library]) {
    let api = FakeRemoteAPI()
    let home = api.addDir("home")
    let shared = api.addDir("shared")
    let dept = api.addDir("dept")
    api.addDir("docs", parent: home)
    api.addFile("a.txt", parent: api.docid(of: "home/docs")!, data: Data("x".utf8))
    api.addDir("2026", parent: shared)
    let libraries = [
        Library(id: home, name: "安泰_73246201", category: .personal),
        Library(id: shared, name: "课程资料", category: .shared),
        Library(id: dept, name: "教学院系_学生", category: .department),
    ]
    return (api, libraries)
}

@Test func resolvesCategoryLibraryAndPath() async throws {
    let (api, libraries) = makeLibraryAPI()
    let resolver = RemotePathResolver(libraries: libraries, api: api)
    let resolved = try await resolver.resolve("我的文档库/安泰_73246201/docs/a.txt")
    #expect(resolved.isDir == false)
    #expect(resolved.docid == api.docid(of: "home/docs/a.txt"))
    #expect(resolved.library.category == .personal)
}

@Test func resolvesBarePathInPersonalLibrary() async throws {
    let (api, libraries) = makeLibraryAPI()
    let resolver = RemotePathResolver(libraries: libraries, api: api)
    let dir = try await resolver.resolve("docs")
    #expect(dir.isDir == true)
    #expect(dir.docid == api.docid(of: "home/docs"))
    let file = try await resolver.resolve("docs/a.txt")
    #expect(file.docid == api.docid(of: "home/docs/a.txt"))
}

@Test func resolvesLibraryNameAndSharedCategory() async throws {
    let (api, libraries) = makeLibraryAPI()
    let resolver = RemotePathResolver(libraries: libraries, api: api)
    let byName = try await resolver.resolve("安泰_73246201")
    #expect(byName.docid == api.docid(of: "home"))
    #expect(byName.isDir == true)
    let shared = try await resolver.resolve("共享文档库/课程资料/2026")
    #expect(shared.library.category == .shared)
    #expect(shared.isDir == true)
}

@Test func resolverErrors() async throws {
    let (api, libraries) = makeLibraryAPI()
    let resolver = RemotePathResolver(libraries: libraries, api: api)
    await #expect(throws: RemotePathError.libraryNotFound("不存在")) {
        _ = try await resolver.resolve("我的文档库/不存在")
    }
    await #expect(throws: RemotePathError.notFound("docs/missing.txt")) {
        _ = try await resolver.resolve("docs/missing.txt")
    }
    await #expect(throws: RemotePathError.empty) {
        _ = try await resolver.resolve("")
    }
}
