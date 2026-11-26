import XCTest
import Network
@testable import FrenchDiag

@MainActor private final class LoopbackAdapter {
    let listener: NWListener
    var clients: [NWConnection] = []
    var received: [String] = []
    var buffer = ""
    init() throws { listener = try NWListener(using: .tcp, on: .any) }
    func start() async throws -> UInt16 {
        listener.newConnectionHandler = { [weak self] connection in
            Task { @MainActor in
                guard let self = self else { return }
                self.clients.append(connection); connection.start(queue: .main); self.receive(connection)
            }
        }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            var completed = false
            listener.stateUpdateHandler = { state in
                guard !completed else { return }
                switch state {
                case .ready: completed = true; continuation.resume()
                case .failed(let error): completed = true; continuation.resume(throwing: error)
                default: break
                }
            }
            listener.start(queue: .main)
        }
        return try XCTUnwrap(listener.port?.rawValue)
    }
    func receive(_ connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) { [weak self] data, _, complete, error in
            Task { @MainActor in
                guard let self = self else { return }
                if let data = data {
                    let text = String(decoding: data, as: UTF8.self)
                    if text == " " {
                        self.received.append("interrupt")
                        connection.send(content: Data("STOPPED\r>".utf8), completion: .contentProcessed { _ in })
                    } else {
                        self.buffer += text
                        while let end = self.buffer.firstIndex(of: "\r") {
                            let command = String(self.buffer[..<end]); self.buffer.removeSubrange(...end); self.received.append(command)
                            if command == "010C" {
                                connection.send(content: Data("7E8 04 41 0C 27 10 00 00 00\r>".utf8), completion: .contentProcessed { _ in })
                            } else if command != "22FFFF" {
                                connection.send(content: Data("OK\r>".utf8), completion: .contentProcessed { _ in })
                            }
                        }
                    }
                }
                if error == nil && !complete { self.receive(connection) }
            }
        }
    }
    func close() { listener.cancel(); clients.forEach { $0.cancel() } }
}
final class TransportRecoveryTests: XCTestCase {
    @MainActor func testOptionalTimeoutKeepsSameScannerSocketUsable() async throws {
        let adapter = try LoopbackAdapter(); let port = try await adapter.start()
        let transport = ELMTransport()
        defer { transport.close(); adapter.close() }
        try await transport.connectWiFi(host: "127.0.0.1", port: port)
        let missing = try await transport.command("22FFFF", timeout: 0.15, recoverTimeout: true)
        XCTAssertTrue(missing.contains("STOPPED"))
        let response = try await transport.command("010C", timeout: 2)
        XCTAssertEqual(Decoder.pid(response, "0C"), 2500)
        XCTAssertEqual(adapter.received, ["22FFFF", "interrupt", "010C"])
        XCTAssertEqual(transport.timeouts, 1)
    }
}
