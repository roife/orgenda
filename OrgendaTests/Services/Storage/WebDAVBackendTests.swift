import XCTest
@testable import Orgenda

@MainActor
final class WebDAVBackendTests: XCTestCase {
    override func tearDown() {
        StorageMockURLProtocol.handler = nil
        super.tearDown()
    }

    func testRedirectsKeepWritesInsideDAVRootAndRequirePreservingStatus() {
        let root = URL(string: "https://dav.example/org/")!
        var request = URLRequest(url: root.appendingPathComponent("note.org"))
        request.httpMethod = "PUT"
        XCTAssertFalse(StorageHTTP.redirectAllowed(request: request, target: root.appendingPathComponent("canonical.org"), status: 303, pathRoot: root))
        XCTAssertTrue(StorageHTTP.redirectAllowed(request: request, target: root.appendingPathComponent("canonical.org"), status: 307, pathRoot: root))
        for target in ["https://dav.example/other/note.org", "https://dav.example/org-copy/note.org",
                       "https://dav.example/org/../outside.org", "https://dav.example/org/%2E%2E/outside.org",
                       "https://untrusted.example/org/note.org", "http://dav.example/org/note.org"] {
            XCTAssertFalse(StorageHTTP.redirectAllowed(request: request, target: URL(string: target)!, status: 307, pathRoot: root), target)
        }
        request.httpMethod = "GET"
        XCTAssertTrue(StorageHTTP.redirectAllowed(request: request, target: root, status: 301, pathRoot: root))
    }

    func testWebDAVExistingUploadUsesExactETagAndNeverRetries412() async throws {
        var requests = 0
        StorageMockURLProtocol.handler = { request in
            requests += 1
            XCTAssertEqual(request.httpMethod, "PUT")
            XCTAssertEqual(request.value(forHTTPHeaderField: "If-Match"), "\"base\"")
            XCTAssertNil(request.value(forHTTPHeaderField: "If-None-Match"))
            return .init(status: 412)
        }
        let backend = WebDAVBackend(rootURL: URL(string: "https://dav.example/org/")!, transport: transport)
        do {
            _ = try await backend.upload(path: "note.org", data: Data("edit".utf8),
                                         existing: .init(id: "note.org", path: "note.org", isDirectory: false, revision: "\"base\""))
            XCTFail("A stale write succeeded")
        } catch { XCTAssertEqual(error as? StorageError, .conflict("note.org")) }
        XCTAssertEqual(requests, 1)
    }

    func testWebDAVCreateAndMoveNeverReplaceDestination() async throws {
        StorageMockURLProtocol.handler = { request in
            if request.httpMethod == "PUT" {
                XCTAssertEqual(request.value(forHTTPHeaderField: "If-None-Match"), "*")
            } else {
                XCTAssertEqual(request.httpMethod, "MOVE")
                XCTAssertEqual(request.value(forHTTPHeaderField: "Overwrite"), "F")
                XCTAssertEqual(request.value(forHTTPHeaderField: "If-Match"), "\"base\"")
                XCTAssertEqual(request.value(forHTTPHeaderField: "Destination"), "https://dav.example/org/new.org")
            }
            return .init(status: 412)
        }
        let backend = WebDAVBackend(rootURL: URL(string: "https://dav.example/org/")!, transport: transport)
        do { _ = try await backend.upload(path: "new.org", data: Data(), existing: nil); XCTFail() }
        catch { XCTAssertEqual(error as? StorageError, .conflict("new.org")) }
        do { _ = try await backend.move(.init(id: "old.org", path: "old.org", isDirectory: false, revision: "\"base\""), to: "new.org"); XCTFail() }
        catch { XCTAssertEqual(error as? StorageError, .conflict("new.org")) }
    }

    func testNutstorePreservesFilesWithHEADOrGETVersions() async throws {
        for behavior in [WebDAVTestServer.Behavior.standard, .getOnly] {
            let server = WebDAVTestServer(behavior)
            let backend = WebDAVBackend(rootURL: server.root, transport: server)
            try await backend.verifyWritable()
            let probes = await server.files
            XCTAssertTrue(probes.isEmpty)

            let original = Data("original".utf8)
            let saved = try await backend.upload(path: "note.org", data: original, existing: nil)
            do {
                _ = try await backend.upload(path: "note.org", data: Data("replacement".utf8), existing: nil)
                XCTFail("Creating a file replaced another device's file")
            } catch { XCTAssertEqual(error as? StorageError, .conflict("note.org")) }
            let files = await server.files
            XCTAssertEqual(files, ["note.org": original])

            await server.replaceExternally("note.org", data: Data("other device".utf8))
            let count = await server.requests.count
            do {
                _ = try await backend.upload(path: "note.org", data: Data("local edit".utf8), existing: saved)
                XCTFail("A stale version overwrote another device's edit")
            } catch { XCTAssertEqual(error as? StorageError, .conflict("note.org")) }
            let requests = await server.requests
            XCTAssertEqual(requests.count, count + 1)
            XCTAssertEqual(requests.last?.value(forHTTPHeaderField: "If-Match"), saved.revision)
            let contents = await server.files["note.org"]
            XCTAssertEqual(contents, Data("other device".utf8))
        }
    }

    func testNutstoreProbeRejectsIgnoredWriteProtections() async throws {
        for (behavior, message) in [
            (WebDAVTestServer.Behavior.ignoresVersions, String(localized: "This WebDAV server does not reject conflicting changes.")),
            (.ignoresOverwrite, String(localized: "This WebDAV server does not enforce create-only writes."))
        ] {
            let server = WebDAVTestServer(behavior)
            let backend = WebDAVBackend(rootURL: server.root, transport: server)
            do {
                try await backend.verifyWritable()
                XCTFail("The connection accepted a server that ignores write protection")
            } catch { XCTAssertEqual(error as? StorageError, .unsupported(message)) }
            let files = await server.files
            XCTAssertTrue(files.isEmpty)
        }
    }

    func testStandardProbeSupportsPUTGETAndPropertyVersions() async throws {
        for behavior in [WebDAVTestServer.Behavior.standard, .putVersions, .propertyOnly] {
            let server = WebDAVTestServer(behavior, root: URL(string: "https://dav.example/org/")!)
            await server.replaceExternally("existing.org", data: Data("Keep this file".utf8))
            let backend = WebDAVBackend(rootURL: server.root, transport: server)
            try await backend.verifyWritable(createRootIfMissing: true)
            let files = await server.files
            XCTAssertEqual(files, ["existing.org": Data("Keep this file".utf8)])
            let requests = await server.requests
            let deletion = try XCTUnwrap(requests.last)
            XCTAssertEqual(deletion.httpMethod, "DELETE")
            XCTAssertNotNil(deletion.value(forHTTPHeaderField: "If-Match"))
        }
    }

    func testStandardProbeRejectsIgnoredWriteProtections() async throws {
        for (behavior, message) in [
            (WebDAVTestServer.Behavior.ignoresVersions, String(localized: "This WebDAV server does not reject conflicting changes.")),
            (.ignoresOverwrite, String(localized: "This WebDAV server does not enforce create-only writes."))
        ] {
            let server = WebDAVTestServer(behavior, root: URL(string: "https://dav.example/org/")!)
            let backend = WebDAVBackend(rootURL: server.root, transport: server)
            do {
                try await backend.verifyWritable()
                XCTFail("The connection accepted a server that ignores write protection")
            } catch { XCTAssertEqual(error as? StorageError, .unsupported(message)) }
            let files = await server.files
            XCTAssertTrue(files.isEmpty)
        }
    }

    func testProbeChecksContentsAfterRejectedStaleWrite() async throws {
        for host in ["dav.example", "dav.jianguoyun.com"] {
            let server = WebDAVTestServer(.corruptsRejectedWrite, root: URL(string: "https://\(host)/org/")!)
            let backend = WebDAVBackend(rootURL: server.root, transport: server)
            do {
                try await backend.verifyWritable()
                XCTFail("A rejected stale write still changed the probe contents")
            } catch { XCTAssertEqual(error as? StorageError, .invalidResponse) }
            let files = await server.files
            XCTAssertTrue(files.isEmpty)
        }
    }

    func testNutstoreProbeCleansUploadsWithoutMetadataAccess() async throws {
        let server = WebDAVTestServer(.uploadMetadataDenied)
        await server.replaceExternally("existing.org", data: Data("Keep this file".utf8))
        let backend = WebDAVBackend(rootURL: server.root, transport: server)
        try await backend.verifyWritable()
        let files = await server.files
        XCTAssertEqual(files, ["existing.org": Data("Keep this file".utf8)])
        let requests = await server.requests
        let deletions = requests.filter { $0.httpMethod == "DELETE" }
        XCTAssertTrue(deletions.contains { $0.url?.lastPathComponent.hasPrefix(".orgenda-upload-") == true })
        XCTAssertTrue(deletions.allSatisfy {
            let name = $0.url?.lastPathComponent ?? ""
            return name.hasPrefix(".orgenda-upload-") || name.hasPrefix(".orgenda-probe-")
        })
        let probeDeletion = try XCTUnwrap(deletions.last)
        XCTAssertNotNil(probeDeletion.value(forHTTPHeaderField: "If-Match"))
    }

    func testNutstoreProbeRejectsMissingUpdatedVersionAndCleansUp() async throws {
        let server = WebDAVTestServer(.dropsUpdatedVersion)
        let backend = WebDAVBackend(rootURL: server.root, transport: server)
        do {
            try await backend.verifyWritable()
            XCTFail("The probe accepted an update without a reliable version")
        } catch {
            XCTAssertEqual(error as? StorageError, .unsupported(String(localized: "This WebDAV server does not provide reliable file version identifiers.")))
        }
        let files = await server.files
        XCTAssertTrue(files.isEmpty)
    }

    func testProbeRejectsMissingVersionsAndCleansUp() async throws {
        let server = WebDAVTestServer(.noVersions, root: URL(string: "https://dav.example/org/")!)
        let backend = WebDAVBackend(rootURL: server.root, transport: server)
        do {
            try await backend.verifyWritable()
            XCTFail("The probe accepted files without reliable versions")
        } catch {
            XCTAssertEqual(error as? StorageError, .unsupported(String(localized: "This WebDAV server does not provide reliable file version identifiers.")))
        }
        let files = await server.files
        XCTAssertTrue(files.isEmpty)
    }

    func testOnlySetupMayCreateMissingRoot() async throws {
        let server = WebDAVTestServer(rootStatus: 404)
        let backend = WebDAVBackend(rootURL: server.root, transport: server)
        do {
            try await backend.verifyWritable()
            XCTFail("Reconnecting silently recreated a missing root")
        } catch { XCTAssertEqual(error as? StorageError, .rootUnavailable) }
        let reconnectRequests = await server.requests
        XCTAssertTrue(reconnectRequests.allSatisfy { $0.httpMethod == "PROPFIND" })

        try await backend.verifyWritable(createRootIfMissing: true)
        let requests = await server.requests
        XCTAssertTrue(requests.contains { $0.httpMethod == "MKCOL" && $0.url?.path == server.root.path })
        let files = await server.files
        XCTAssertTrue(files.isEmpty)
    }

    func testSetupDoesNotCreateRootForOtherFailures() async throws {
        for (status, error) in [(401, StorageError.authenticationRequired), (403, .http(403)), (410, .rootUnavailable)] {
            let server = WebDAVTestServer(rootStatus: status)
            let backend = WebDAVBackend(rootURL: server.root, transport: server)
            do {
                try await backend.verifyWritable(createRootIfMissing: true)
                XCTFail("Setup accepted an unavailable root")
            } catch let failure { XCTAssertEqual(failure as? StorageError, error) }
            let requests = await server.requests
            XCTAssertTrue(requests.allSatisfy { $0.httpMethod == "PROPFIND" })
        }
    }

    func testUnusableVersionsCannotAuthorizeWrites() async throws {
        StorageMockURLProtocol.handler = { _ in XCTFail("An unsafe write was sent"); return .init(status: 500) }
        for (host, revision) in [
            ("dav.jianguoyun.com", nil), ("dav.jianguoyun.com", "W/\"weak\""),
            ("dav.jianguoyun.com", "*"), ("dav.jianguoyun.com", "first,second"), ("dav.example", "bare-version")
        ] as [(String, String?)] {
            let backend = WebDAVBackend(rootURL: URL(string: "https://\(host)/org/")!, transport: transport)
            do {
                _ = try await backend.upload(path: "note.org", data: Data("edit".utf8),
                    existing: .init(id: "note.org", path: "note.org", isDirectory: false, revision: revision))
                XCTFail("An unusable version was accepted")
            } catch { XCTAssertEqual(error as? StorageError, .conflict("note.org")) }
        }
    }

    func testDownloadRetriesWhenHeaderVersionChangesDuringRead() async throws {
        let server = WebDAVTestServer()
        await server.replaceExternally("note.org", data: Data("before".utf8))
        await server.replaceAfterNextGET(with: Data("after".utf8))
        let backend = WebDAVBackend(rootURL: server.root, transport: server)
        let read = try await backend.download(.init(id: "note.org", path: "note.org", isDirectory: false), maxBytes: 1024)
        XCTAssertEqual(read.data, Data("after".utf8))
        let requests = await server.requests
        XCTAssertEqual(requests.filter { $0.httpMethod == "GET" }.count, 2)
    }

    func testMissingHEADVersionStillReadsAndVerifiesContents() async throws {
        let server = WebDAVTestServer(.getOnly)
        await server.replaceExternally("note.org", data: Data("original".utf8))
        let backend = WebDAVBackend(rootURL: server.root, transport: server)
        let file = RemoteFile(id: "note.org", path: "note.org", isDirectory: false)
        let cached = try await backend.download(file, maxBytes: 1024)
        await server.replaceExternally("note.org", data: Data("updated".utf8))
        let result = try await backend.downloadIfChanged(file, since: XCTUnwrap(cached.file.revision), maxBytes: 1024)
        XCTAssertEqual(result?.data, Data("updated".utf8))
    }

    func testRevalidationFailurePreservesCachedSnapshot() async throws {
        let server = WebDAVTestServer()
        await server.replaceExternally("note.org", data: Data("* Local cache\n".utf8))
        let backend = WebDAVBackend(rootURL: server.root, transport: server)
        let cache = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: cache) }
        let connection = StorageConnection(provider: .webDAV, displayName: "Test", rootID: server.root.absoluteString)
        let workspace = try LocalStore(connection: connection, cacheDirectory: cache, remote: backend)
        try await workspace.synchronize()
        let initial = try await workspace.snapshot()
        for (status, error) in [(405, StorageError.http(405)), (501, .http(501)), (503, .throttled(60))] {
            await server.failHEAD(status: status)
            do { try await workspace.synchronize(); XCTFail("A failed revalidation was treated as unchanged") }
            catch let failure { XCTAssertEqual(failure as? StorageError, error) }
            let snapshot = try await workspace.snapshot()
            XCTAssertEqual(snapshot.blobHashes, initial.blobHashes)
            XCTAssertEqual(snapshot.lastSync, initial.lastSync)
        }
        await workspace.close()
    }

    func testSharedTransportSeparatesResponsesAndEnforcesLimits() async throws {
        StorageMockURLProtocol.handler = { request in
            if request.httpMethod == "HEAD" {
                return .init(headers: ["Content-Length": "100000000", "ETag": "\"version\""])
            }
            return .init(body: Data(request.url!.lastPathComponent.utf8))
        }
        let shared = transport
        let root = URL(string: "https://dav.example/org/")!
        let responses = try await withThrowingTaskGroup(of: StorageHTTPResponse.self) { group in
            for name in ["one", "two", "three", "four"] {
                group.addTask { try await shared.send(URLRequest(url: root.appendingPathComponent(name)), maxBytes: 32) }
            }
            var replies: [StorageHTTPResponse] = []
            for try await response in group { replies.append(response) }
            return replies
        }
        XCTAssertEqual(Set(responses.map { String(decoding: $0.data, as: UTF8.self) }), ["one", "two", "three", "four"])
        do { _ = try await shared.send(URLRequest(url: root.appendingPathComponent("oversized")), maxBytes: 2); XCTFail() }
        catch { XCTAssertEqual(error as? StorageError, .tooLarge) }
        var head = URLRequest(url: root)
        head.httpMethod = "HEAD"
        let response = try await shared.send(head, maxBytes: 2)
        XCTAssertEqual(response.headers["etag"], "\"version\"")
        XCTAssertTrue(response.data.isEmpty)
    }

    private var transport: StorageURLSessionTransport { .init(protocolClasses: [StorageMockURLProtocol.self]) }
}

/// Defaults to Nutstore's bare HTTP ETags and ignored If-None-Match.
private actor WebDAVTestServer: StorageHTTPTransport {
    enum Behavior { case standard, getOnly, putVersions, propertyOnly, noVersions, ignoresVersions, ignoresOverwrite, corruptsRejectedWrite, uploadMetadataDenied, dropsUpdatedVersion }
    nonisolated let root: URL
    private let behavior: Behavior
    private var rootStatus: Int
    private(set) var files: [String: Data] = [:]
    private(set) var requests: [URLRequest] = []
    private var versions: [String: String] = [:]
    private var nextGETReplacement: Data?
    private var headFailure: Int?
    private var hasConditionalUpdate = false

    init(_ behavior: Behavior = .standard, root: URL = URL(string: "https://dav.jianguoyun.com/dav/org/")!, rootStatus: Int = 207) {
        self.behavior = behavior
        self.root = root
        self.rootStatus = rootStatus
    }

    func failHEAD(status: Int) { headFailure = status }

    func replaceExternally(_ path: String, data: Data) {
        files[path] = data
        let version = UUID().uuidString
        versions[path] = root.host == "dav.jianguoyun.com" ? version : "\"\(version)\""
    }

    func replaceAfterNextGET(with data: Data) { nextGETReplacement = data }

    func send(_ request: URLRequest, maxBytes: Int) async throws -> StorageHTTPResponse {
        requests.append(request)
        let url = try XCTUnwrap(request.url)
        let path = String(url.path.dropFirst(root.path.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let method = request.httpMethod ?? "GET"
        if behavior == .uploadMetadataDenied, path.hasPrefix(".orgenda-upload-"), ["PROPFIND", "HEAD"].contains(method) {
            return .init(status: 403, headers: [:], data: Data())
        }
        if behavior != .ignoresVersions, let expected = request.value(forHTTPHeaderField: "If-Match"), expected != versions[path] {
            if method == "PUT", behavior == .corruptsRejectedWrite { files[path] = request.httpBody }
            return .init(status: 412, headers: [:], data: Data())
        }
        switch method {
        case "PROPFIND":
            if path.isEmpty, rootStatus != 207 { return .init(status: rootStatus, headers: [:], data: Data()) }
            guard path.isEmpty || files[path] != nil else { return .init(status: 404, headers: [:], data: Data()) }
            func entry(_ path: String) -> String {
                let resource = path.isEmpty ? "<d:collection/>" : ""
                let href = path.isEmpty ? root.path : root.appendingPathComponent(path).path
                let version = behavior == .propertyOnly ? versions[path].map { "<d:getetag>\($0)</d:getetag>" } ?? "" : ""
                return """
                <d:response><d:href>\(href)</d:href>
                <d:propstat><d:prop><d:resourcetype>\(resource)</d:resourcetype>\(version)</d:prop>
                <d:status>HTTP/1.1 200 OK</d:status></d:propstat>
                </d:response>
                """
            }
            var entries = entry(path)
            if path.isEmpty, request.value(forHTTPHeaderField: "Depth") == "1" {
                for child in files.keys.sorted() { entries += entry(child) }
            }
            let xml = "<d:multistatus xmlns:d=\"DAV:\">\(entries)</d:multistatus>"
            return .init(status: 207, headers: [:], data: Data(xml.utf8))
        case "MKCOL":
            guard path.isEmpty, rootStatus == 404 else { return .init(status: 405, headers: [:], data: Data()) }
            rootStatus = 207
            return .init(status: 201, headers: [:], data: Data())
        case "HEAD", "GET":
            if method == "HEAD", let headFailure { return .init(status: headFailure, headers: [:], data: Data()) }
            guard let data = files[path] else { return .init(status: 404, headers: [:], data: Data()) }
            let omitVersion = (method == "HEAD" && behavior == .getOnly) || behavior == .propertyOnly || behavior == .noVersions
                || (behavior == .dropsUpdatedVersion && hasConditionalUpdate)
            let headers = omitVersion ? [:] : versions[path].map { ["etag": $0] } ?? [:]
            if method == "GET", let replacement = nextGETReplacement {
                nextGETReplacement = nil
                replaceExternally(path, data: replacement)
            }
            if method == "GET", data.count > maxBytes { throw StorageError.tooLarge }
            return .init(status: 200, headers: headers, data: method == "GET" ? data : Data())
        case "PUT":
            if root.host != "dav.jianguoyun.com", behavior != .ignoresOverwrite,
               request.value(forHTTPHeaderField: "If-None-Match") == "*", files[path] != nil {
                return .init(status: 412, headers: [:], data: Data())
            }
            if request.value(forHTTPHeaderField: "If-Match") != nil { hasConditionalUpdate = true }
            replaceExternally(path, data: request.httpBody ?? Data())
            let headers = behavior == .putVersions ? versions[path].map { ["etag": $0] } ?? [:] : [:]
            return .init(status: 201, headers: headers, data: Data())
        case "MOVE":
            let destination = try XCTUnwrap(request.value(forHTTPHeaderField: "Destination").flatMap(URL.init(string:)))
            let target = String(destination.path.dropFirst(root.path.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            guard let data = files[path] else { return .init(status: 404, headers: [:], data: Data()) }
            if files[target] != nil, request.value(forHTTPHeaderField: "Overwrite") == "F", behavior != .ignoresOverwrite {
                return .init(status: 412, headers: [:], data: Data())
            }
            replaceExternally(target, data: data)
            files.removeValue(forKey: path); versions.removeValue(forKey: path)
            return .init(status: 201, headers: [:], data: Data())
        case "DELETE":
            files.removeValue(forKey: path); versions.removeValue(forKey: path)
            return .init(status: 204, headers: [:], data: Data())
        default: throw StorageError.invalidResponse
        }
    }
}

private final class StorageMockURLProtocol: URLProtocol {
    struct Reply {
        var status = 200
        var headers: [String: String] = [:]
        var body = Data()
    }
    static var handler: ((URLRequest) throws -> Reply)?
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        do {
            guard let handler = Self.handler else { throw StorageError.invalidResponse }
            let reply = try handler(request)
            let response = HTTPURLResponse(url: request.url!, statusCode: reply.status, httpVersion: "HTTP/1.1", headerFields: reply.headers)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            if !reply.body.isEmpty { client?.urlProtocol(self, didLoad: reply.body) }
            client?.urlProtocolDidFinishLoading(self)
        } catch { client?.urlProtocol(self, didFailWithError: error) }
    }
    override func stopLoading() {}
}
