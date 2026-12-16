import Foundation

/// Podstawiony serwer: przechwytuje żądania `URLSession.shared` i odpowiada według zarejestrowanych tras.
/// Zapamiętuje wszystkie żądania (metoda, ścieżka, treść), żeby test mógł sprawdzić, co aplikacja wysłała.
nonisolated final class StubURLProtocol: URLProtocol, @unchecked Sendable {
    struct Recorded: Sendable {
        let method: String
        let path: String
        let body: Data
        let authorization: String?
    }

    enum Reply: Sendable {
        case json(Int, String)
        case failure(URLError.Code)
        /// Odsyła treść żądania (jak backend po PUT /subscriptions).
        case echo
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var routes: [String: Reply] = [:]
    nonisolated(unsafe) private static var recorded: [Recorded] = []
    nonisolated(unsafe) private static var installed = false

    static func install() {
        lock.withLock {
            if !installed {
                installed = true
                URLProtocol.registerClass(StubURLProtocol.self)
            }
            routes = [:]
            recorded = []
        }
    }

    /// Klucz trasy: "METODA /ścieżka", np. "PUT /subscriptions".
    static func on(_ route: String, _ reply: Reply) {
        lock.withLock { routes[route] = reply }
    }

    static var requests: [Recorded] { lock.withLock { recorded } }
    static func requests(_ route: String) -> [Recorded] {
        requests.filter { "\($0.method) \($0.path)" == route }
    }

    override class func canInit(with request: URLRequest) -> Bool { request.url?.host() == "stub.test" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        var data = request.httpBody ?? Data()
        if data.isEmpty, let stream = request.httpBodyStream {
            stream.open()
            var buffer = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable {
                let n = stream.read(&buffer, maxLength: buffer.count)
                if n <= 0 { break }
                data.append(buffer, count: n)
            }
            stream.close()
        }
        let method = request.httpMethod ?? "GET"
        let path = request.url?.path() ?? ""
        let reply = Self.lock.withLock {
            Self.recorded.append(Recorded(method: method, path: path, body: data,
                                          authorization: request.value(forHTTPHeaderField: "Authorization")))
            return Self.routes["\(method) \(path)"] ?? .json(404, #"{"error":"Nie znaleziono."}"#)
        }
        switch reply {
        case .failure(let code):
            client?.urlProtocol(self, didFailWithError: URLError(code))
        case .json(let status, let json):
            finish(status, Data(json.utf8))
        case .echo:
            finish(200, data)
        }
    }

    private func finish(_ status: Int, _ payload: Data) {
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1",
                                       headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: payload)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
