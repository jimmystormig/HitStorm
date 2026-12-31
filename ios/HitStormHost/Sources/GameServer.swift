import Foundation
import Network

/// Serves the player page over HTTP and talks to the players over WebSocket (next port up).
/// Everything runs on the main queue: traffic is a handful of small messages.
@MainActor
final class GameServer {
    typealias ClientID = ObjectIdentifier

    static let httpPort: NWEndpoint.Port = 8080
    static let socketPort: NWEndpoint.Port = 8081

    var onMessage: ((ClientID, ClientMessage) -> Void)?
    var onDisconnect: ((ClientID) -> Void)?
    var onStatus: ((String?) -> Void)?

    private let page: Data
    private var listeners: [NWListener] = []
    private var readyCount = 0
    private var failures = 0
    private var pendingStart: DispatchWorkItem?
    private var clients: [ClientID: NWConnection] = [:]
    private let encoder = JSONEncoder()

    init(page: Data) { self.page = page }

    /// Starts the server, or restarts it if it is already running.
    func start() {
        let wasRunning = !listeners.isEmpty
        failures = 0
        stop()
        // Cancelled listeners hold on to their ports for a moment.
        if wasRunning { listen(after: 0.3) } else { listen() }
    }

    private func listen(after delay: TimeInterval) {
        pendingStart?.cancel()
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.listen() } }
        pendingStart = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    /// Keeps trying, and tells the host if it doesn't work out within a couple of seconds.
    private func retry(after error: Error) {
        failures += 1
        if failures > 3 { onStatus?(String(localized: "Server problem: \(error.localizedDescription)")) }
        stop()
        listen(after: 0.7)
    }

    private func listen() {
        do {
            let http = try NWListener(using: Self.tcp(), on: Self.httpPort)
            http.newConnectionHandler = { [weak self] connection in
                MainActor.assumeIsolated { self?.serve(connection) }
            }

            let parameters = Self.tcp()
            let webSocket = NWProtocolWebSocket.Options()
            webSocket.autoReplyPing = true
            webSocket.maximumMessageSize = 4096
            parameters.defaultProtocolStack.applicationProtocols.insert(webSocket, at: 0)
            let socket = try NWListener(using: parameters, on: Self.socketPort)
            socket.newConnectionHandler = { [weak self] connection in
                MainActor.assumeIsolated { self?.accept(connection) }
            }

            listeners = [http, socket]
            for listener in listeners {
                listener.stateUpdateHandler = { [weak self, weak listener] state in
                    MainActor.assumeIsolated {
                        guard let self, let listener, self.listeners.contains(where: { $0 === listener }) else { return }
                        switch state {
                        case .ready:
                            self.readyCount += 1
                            if self.readyCount == self.listeners.count {
                                self.failures = 0
                                self.onStatus?(nil)
                            }
                        case .waiting(let error), .failed(let error):
                            self.retry(after: error)
                        default:
                            break
                        }
                    }
                }
                listener.start(queue: .main)
            }
        } catch {
            retry(after: error)
        }
    }

    private func stop() {
        pendingStart?.cancel()
        listeners.forEach { $0.cancel() }
        listeners = []
        readyCount = 0
        for id in Array(clients.keys) { drop(id) }
    }

    func send(_ message: some Encodable, to id: ClientID) {
        guard let connection = clients[id], let data = try? encoder.encode(message) else { return }
        let context = NWConnection.ContentContext(
            identifier: "message", metadata: [NWProtocolWebSocket.Metadata(opcode: .text)])
        connection.send(content: data, contentContext: context, completion: .contentProcessed { _ in })
    }

    func drop(_ id: ClientID) {
        guard let connection = clients.removeValue(forKey: id) else { return }
        connection.cancel()
        onDisconnect?(id)
    }

    private static func tcp() -> NWParameters {
        let options = NWProtocolTCP.Options()
        options.noDelay = true
        let parameters = NWParameters(tls: nil, tcp: options)
        parameters.allowLocalEndpointReuse = true
        return parameters
    }

    // MARK: - WebSocket

    private func accept(_ connection: NWConnection) {
        let id = ObjectIdentifier(connection)
        clients[id] = connection
        connection.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated {
                switch state {
                case .failed, .cancelled: self?.drop(id)
                default: break
                }
            }
        }
        connection.start(queue: .main)
        receive(from: connection, id: id)
    }

    private func receive(from connection: NWConnection, id: ClientID) {
        connection.receiveMessage { [weak self] data, context, _, error in
            MainActor.assumeIsolated {
                guard let self, self.clients[id] != nil else { return }
                let metadata = context?.protocolMetadata(definition: NWProtocolWebSocket.definition)
                    as? NWProtocolWebSocket.Metadata
                if error != nil || metadata == nil || metadata?.opcode == .close { return self.drop(id) }
                if let data, let message = try? JSONDecoder().decode(ClientMessage.self, from: data) {
                    self.onMessage?(id, message)
                }
                self.receive(from: connection, id: id)
            }
        }
    }

    // MARK: - HTTP

    private func serve(_ connection: NWConnection) {
        connection.start(queue: .main)
        readRequest(connection, buffer: Data())
        // Browsers open spare connections and leave them idle.
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { connection.cancel() }
    }

    private func readRequest(_ connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, done, error in
            MainActor.assumeIsolated {
                guard let self else { return connection.cancel() }
                let buffer = buffer + (data ?? Data())
                if buffer.range(of: Data("\r\n\r\n".utf8)) != nil {
                    self.respond(to: buffer, on: connection)
                } else if done || error != nil || buffer.count > 16_384 {
                    connection.cancel()
                } else {
                    self.readRequest(connection, buffer: buffer)
                }
            }
        }
    }

    private func respond(to request: Data, on connection: NWConnection) {
        let line = String(decoding: request.prefix { $0 != 13 }, as: UTF8.self).split(separator: " ")
        let path = line.count > 1 ? line[1].split(separator: "?", omittingEmptySubsequences: false)[0] : ""
        let found = line.first == "GET" && path == "/"
        let body = found ? page : Data("Not found".utf8)
        let head = """
        HTTP/1.1 \(found ? "200 OK" : "404 Not Found")\r
        Content-Type: \(found ? "text/html" : "text/plain"); charset=utf-8\r
        Content-Length: \(body.count)\r
        Cache-Control: no-store\r
        Connection: close\r
        \r\n
        """
        connection.send(content: Data(head.utf8) + body, isComplete: true,
                        completion: .contentProcessed { _ in connection.cancel() })
    }
}
