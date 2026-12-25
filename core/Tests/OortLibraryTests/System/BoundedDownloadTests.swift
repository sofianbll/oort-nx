import XCTest
#if os(Windows)
import WinSDK
#endif
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import OortLibrary

/// Serves a fixed body in several chunks without the network.
private final class ChunkedStub: URLProtocol {
    nonisolated(unsafe) static var chunks: [Data] = []
    nonisolated(unsafe) static var declaredLength: Int?
    // allowed: this suite sets the signals before starting its isolated session.
    nonisolated(unsafe) static var heldOpen: (sent: XCTestExpectation, stopped: XCTestExpectation)?
    // allowed: set before the isolated session of one test starts, and cleared after it.
    nonisolated(unsafe) static var beforeEnd: (() -> Void)?
    private var stopped: XCTestExpectation?
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let heldOpen = Self.heldOpen
        stopped = heldOpen?.stopped
        let url = request.url!
        var headers: [String: String] = [:]
        if let length = Self.declaredLength { headers["Content-Length"] = String(length) }
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        for chunk in Self.chunks { client?.urlProtocol(self, didLoad: chunk) }
        if let heldOpen { heldOpen.sent.fulfill() }
        else {
            Self.beforeEnd?()
            client?.urlProtocolDidFinishLoading(self)
        }
    }
    override func stopLoading() {
        stopped?.fulfill()
        stopped = nil
    }
}

/// The read to cancel, known to the stub once a semaphore says it was written.
private final class Reading: @unchecked Sendable {
    var task: Task<(Data, URLResponse), Error>?
}

final class BoundedDownloadTests: XCTestCase {
    private let url = URL(string: "https://example.invalid/page")!
    private func session() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ChunkedStub.self]
        return URLSession(configuration: config)
    }
    override func setUp() {
        ChunkedStub.chunks = []; ChunkedStub.declaredLength = nil
    }

    func testCollectsEveryChunkUpToTheLimit() async throws {
        ChunkedStub.chunks = [Data(repeating: 1, count: 4), Data(repeating: 2, count: 4), Data(repeating: 3, count: 2)]
        let (data, response) = try await BoundedDownload.data(for: URLRequest(url: url), session: session(), limit: 10)
        XCTAssertEqual(data, Data([1, 1, 1, 1, 2, 2, 2, 2, 3, 3]))
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
        XCTAssertEqual(response.url, url)
    }

    func testStopsWhenTheBodyGrowsPastTheLimit() async {
        ChunkedStub.chunks = [Data(repeating: 1, count: 6), Data(repeating: 2, count: 6)]
        do {
            _ = try await BoundedDownload.data(for: URLRequest(url: url), session: session(), limit: 10)
            XCTFail("An oversized body must not be returned")
        } catch { XCTAssertEqual((error as? URLError)?.code, .dataLengthExceedsMaximum) }
    }

    func testRefusesADeclaredLengthPastTheLimit() async {
        ChunkedStub.chunks = [Data(repeating: 1, count: 4)]
        ChunkedStub.declaredLength = 11
        do {
            _ = try await BoundedDownload.data(for: URLRequest(url: url), session: session(), limit: 10)
            XCTFail("A declared oversized body must not be read")
        } catch { XCTAssertEqual((error as? URLError)?.code, .dataLengthExceedsMaximum) }
    }

    func testNeverFollowsARedirect() async throws {
        // FoundationNetworking cannot simulate redirects through a custom URLProtocol.
        #if os(Windows)
        var winsock = WSADATA()
        XCTAssertEqual(WSAStartup(0x0202, &winsock), 0)
        defer { WSACleanup() }
        let server = socket(AF_INET, SOCK_STREAM, Int32(IPPROTO_TCP.rawValue))
        guard server != INVALID_SOCKET else { return XCTFail("Cannot create loopback socket") }
        defer { closesocket(server) }
        var address = sockaddr_in()
        address.sin_family = ADDRESS_FAMILY(AF_INET)
        address.sin_addr.S_un.S_addr = inet_addr("127.0.0.1")
        var length = Int32(MemoryLayout<sockaddr_in>.size)
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(server, $0, length) }
        }
        guard bound == 0, listen(server, 1) == 0 else { return XCTFail("Cannot listen on loopback") }
        let named = withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(server, $0, &length) }
        }
        guard named == 0 else { return XCTFail("No loopback port") }
        let port = UInt16(bigEndian: address.sin_port)
        DispatchQueue.global().async {
            let client = accept(server, nil, nil)
            guard client != INVALID_SOCKET else { return }
            defer { closesocket(client) }
            var wait: DWORD = 3000
            _ = withUnsafePointer(to: &wait) {
                $0.withMemoryRebound(to: CChar.self, capacity: MemoryLayout<DWORD>.size) {
                    setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, $0, Int32(MemoryLayout<DWORD>.size))
                }
            }
            var request = [CChar](repeating: 0, count: 4096)
            guard recv(client, &request, Int32(request.count), 0) > 0 else { return }
            let reply = "HTTP/1.1 302 Found\r\nLocation: /elsewhere\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
            _ = reply.withCString { send(client, $0, Int32(reply.utf8.count), 0) }
        }
        #else
        var hints = addrinfo()
        hints.ai_family = AF_INET
        hints.ai_protocol = Int32(IPPROTO_TCP)
        var addresses: UnsafeMutablePointer<addrinfo>?
        XCTAssertEqual(getaddrinfo("127.0.0.1", "0", &hints, &addresses), 0)
        let address = try XCTUnwrap(addresses)
        defer { freeaddrinfo(address) }
        let server = socket(address.pointee.ai_family, address.pointee.ai_socktype, address.pointee.ai_protocol)
        guard server >= 0 else { return XCTFail("Cannot create loopback socket") }
        defer { _ = shutdown(server, Int32(SHUT_RDWR)); _ = OortSystem.close(server) }
        guard bindLoopback(server, address.pointee) == 0, listen(server, 1) == 0 else {
            return XCTFail("Cannot listen on loopback")
        }
        var length = address.pointee.ai_addrlen
        guard getsockname(server, address.pointee.ai_addr, &length) == 0 else { return XCTFail("No loopback port") }
        let port = address.pointee.ai_addr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) {
            UInt16(bigEndian: $0.pointee.sin_port)
        }
        DispatchQueue.global().async {
            let client = accept(server, nil, nil)
            guard client >= 0 else { return }
            defer { _ = OortSystem.close(client) }
            var ready = pollfd(fd: client, events: Int16(POLLIN), revents: 0)
            guard poll(&ready, 1, 3_000) == 1 else { return }
            var request = [UInt8](repeating: 0, count: 4096)
            guard request.withUnsafeMutableBytes({ OortSystem.read(client, $0.baseAddress!, $0.count) }) > 0 else { return }
            let reply = Array("HTTP/1.1 302 Found\r\nLocation: /elsewhere\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8)
            _ = reply.withUnsafeBytes { send(client, $0.baseAddress, $0.count, 0) }
        }
        #endif
        let url = try XCTUnwrap(URL(string: "http://127.0.0.1:\(port)/start"))
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 3
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        let (_, response) = try await BoundedDownload.data(for: URLRequest(url: url), session: session, limit: 10)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 302)
        XCTAssertEqual(response.url, url)
    }

    // The read waits for its cancellation: started at once, it could end before `cancel()` and rightly return its data.
    func testCancellationStopsTheRead() async {
        ChunkedStub.chunks = [Data(repeating: 1, count: 4)]
        let session = session()
        let task = Task {
            while !Task.isCancelled { await Task.yield() }
            return try await BoundedDownload.data(for: URLRequest(url: self.url), session: session, limit: 10)
        }
        task.cancel()
        do { _ = try await task.value; XCTFail("A cancelled read must not return data") }
        catch { XCTAssertTrue(error is CancellationError) }
    }

    // FoundationNetworking cancels later, on its own queue: an answer that ends meanwhile is still reported as a success.
    func testCancellationJustBeforeTheAnswerEndsReturnsNoData() async {
        let known = DispatchSemaphore(value: 0)
        let reading = Reading()
        ChunkedStub.chunks = [Data(repeating: 1, count: 4)]
        ChunkedStub.beforeEnd = { known.wait(); reading.task?.cancel() }
        defer { ChunkedStub.beforeEnd = nil }
        let session = session()
        let task = Task { try await BoundedDownload.data(for: URLRequest(url: self.url), session: session, limit: 10) }
        reading.task = task
        known.signal()
        do { _ = try await task.value; XCTFail("A read cancelled before its answer ended must not return data") }
        catch { XCTAssertTrue(error is CancellationError) }
    }

    // Cancelling a metadata read could leave data downloading in the background.
    func testCancellationAfterFirstChunkStopsTheActiveTask() async {
        let sent = expectation(description: "The transport delivered the first chunk")
        let stopped = expectation(description: "The active transport stopped")
        let finished = expectation(description: "The reader completed with cancellation")
        ChunkedStub.chunks = [Data(repeating: 1, count: 4)]
        ChunkedStub.heldOpen = (sent, stopped)
        defer { ChunkedStub.heldOpen = nil }
        let session = session()
        defer { session.invalidateAndCancel() }
        let request = URLRequest(url: url)
        let task = Task {
            defer { finished.fulfill() }
            do {
                _ = try await BoundedDownload.data(for: request, session: session, limit: 10)
                XCTFail("An active read must not return data after cancellation")
            } catch {
                XCTAssertTrue(error is CancellationError)
            }
        }
        await fulfillment(of: [sent], timeout: 5)
        task.cancel()
        await fulfillment(of: [stopped, finished], timeout: 5)
    }
}

#if !os(Windows)
private func bindLoopback(_ socket: Int32, _ address: addrinfo) -> Int32 {
    bind(socket, address.ai_addr, address.ai_addrlen)
}
#endif
