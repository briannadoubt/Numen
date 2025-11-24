import Foundation
import Vapor
import NIOCore
@testable import NumenNetworkVapor
@testable import NumenNetwork

final class MockWebSocketConnection: WebSocketConnection, @unchecked Sendable {
    weak var peer: MockWebSocketConnection?
    private var isClosedFlag: Bool = false

    private var binaryHandler: (@Sendable (ByteBuffer) -> Void)?
    private var closeHandler: (@Sendable () -> Void)?

    var isClosed: Bool { get async { isClosedFlag } }

    func send(_ data: Data) async throws {
        guard !isClosedFlag else { return }
        var buffer = ByteBufferAllocator().buffer(capacity: data.count)
        buffer.writeBytes(data)
        peer?.emit(buffer)
    }

    func close() async throws {
        isClosedFlag = true
        closeHandler?()
        peer?.notifyClose()
    }

    func setBinaryHandler(_ handler: @escaping @Sendable (ByteBuffer) -> Void) {
        binaryHandler = handler
    }

    func setCloseHandler(_ handler: @escaping @Sendable () -> Void) {
        closeHandler = handler
    }

    private func emit(_ buffer: ByteBuffer) {
        binaryHandler?(buffer)
    }

    private func notifyClose() {
        closeHandler?()
    }
}

struct LoopbackIO {
    let hostSocket: MockWebSocketConnection
    let clientSocket: MockWebSocketConnection

    init() {
        hostSocket = MockWebSocketConnection()
        clientSocket = MockWebSocketConnection()
        hostSocket.peer = clientSocket
        clientSocket.peer = hostSocket
    }

    var io: IO {
        IO(
            connectClient: { _, _, onConnect in
                onConnect(clientSocket)
            },
            startServer: { app, _, _, _, onConnect in
                let req = Request(application: app, on: app.eventLoopGroup.any())
                onConnect(req, hostSocket)
                app.shutdown()
                return ServerHandle { }
            }
        )
    }
}
