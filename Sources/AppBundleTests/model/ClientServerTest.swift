@testable import AppBundle
import Common
import Foundation
import Testing

@MainActor
@Suite(.serializedGlobally)
struct ClientServerTest {
    @Test func testClientRequestJsonV1_decoding() {
        let data = """
            { "command": "deprecated", "args": ["foo", "bar"], "stdin": "stdin" }
            """.data(using: .utf8)!
        let expected = ClientRequest(args: ["foo", "bar"], stdin: "stdin", windowId: nil, workspace: nil)
            .with(\.windowId, nil)
            .with(\.workspace, nil)
        assertSucc(ClientRequest.decodeJson(data), expected)
    }

    @Test func testClientRequestJsonV2_decoding() {
        let data = """
            { "args": ["foo", "bar"], "stdin": "stdin" }
            """.data(using: .utf8)!
        let expected = ClientRequest(args: ["foo", "bar"], stdin: "stdin", windowId: nil, workspace: nil)
            .with(\.windowId, nil)
            .with(\.workspace, nil)
        assertSucc(ClientRequest.decodeJson(data), expected)
    }

    @Test func testClientRequestJsonV3_decoding() {
        let data = """
            { "args": ["foo", "bar"], "stdin": "stdin", "windowId": null, "workspace": null }
            """.data(using: .utf8)!
        let expected = ClientRequest(args: ["foo", "bar"], stdin: "stdin", windowId: nil, workspace: nil)
        assertSucc(ClientRequest.decodeJson(data), expected)
    }

    @Test func testClientRequestJsonV3_decoding2() {
        let data = """
            { "args": ["foo", "bar"], "stdin": "stdin", "windowId": 1, "workspace": "foo" }
            """.data(using: .utf8)!
        let expected = ClientRequest(args: ["foo", "bar"], stdin: "stdin", windowId: 1, workspace: "foo")
        assertSucc(ClientRequest.decodeJson(data), expected)
    }

    @Test func testClientRequestJsonV9999_decoding() {
        let data = """
            { "args": ["foo", "bar"], "stdin": "stdin", "yet another future field": 1 }
            """.data(using: .utf8)!
        assertSucc(ClientRequest.decodeJson(data))
    }

    @Test func testClientRequestJsonCompatibility_encoding() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let testData = [
            (ClientRequest(args: ["args"], stdin: "stdin", windowId: 0, workspace: "foo"), """
                {"args":["args"],"stdin":"stdin","windowId":0,"workspace":"foo"}
                """),
            (ClientRequest(args: ["args"], stdin: "stdin", windowId: nil, workspace: nil), """
                {"args":["args"],"stdin":"stdin","windowId":null,"workspace":null}
                """),
        ]
        for (req, expectedJson) in testData {
            let data = try! encoder.encode(req)
            let str = String.init(data: data, encoding: .utf8)!
            assertEquals(str, expectedJson)
        }
    }

    @Test func testServerEventEncoding() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let testData: [(ServerEvent, String)] = [
            (.focusChanged(windowId: 123, workspace: "1"),
             #"{"_event":"focus-changed","windowId":123,"workspace":"1"}"#),

            (.focusedMonitorChanged(workspace: "2", monitorId_oneBased: 1),
             #"{"_event":"focused-monitor-changed","monitorId":1,"workspace":"2"}"#),

            (.workspaceChanged(workspace: "2", prevWorkspace: "1"),
             #"{"_event":"focused-workspace-changed","prevWorkspace":"1","workspace":"2"}"#),

            (.modeChanged(mode: "resize"),
             #"{"_event":"mode-changed","mode":"resize"}"#),

            (.windowDetected(windowId: 456, workspace: "1", appBundleId: "com.example", appName: "Example"),
             #"{"_event":"window-detected","appBundleId":"com.example","appName":"Example","windowId":456,"workspace":"1"}"#),

            (.bindingTriggered(mode: "main", binding: "alt-h"),
             #"{"_event":"binding-triggered","binding":"alt-h","mode":"main"}"#),
        ]
        for (event, expectedJson) in testData {
            let data = try! encoder.encode(event)
            let str = String(data: data, encoding: .utf8)!
            assertEquals(str, expectedJson)
        }
    }

    @Test func testServerEventDecoding() {
        let testData: [(String, ServerEventType)] = [
            (#"{"_event":"focus-changed","windowId":123,"workspace":"1","monitorId":1}"#, .focusChanged),
            (#"{"_event":"focused-monitor-changed","workspace":"2","monitorId":1}"#, .focusedMonitorChanged),
            (#"{"_event":"focused-workspace-changed","workspace":"2","prevWorkspace":"1"}"#, .workspaceChanged),
            (#"{"_event":"mode-changed","mode":"resize"}"#, .modeChanged),
            (#"{"_event":"window-detected","windowId":456}"#, .windowDetected),
            (#"{"_event":"binding-triggered","mode":"main","binding":"alt-h"}"#, .bindingTriggered),
        ]
        for (json, expectedEventType) in testData {
            let data = json.data(using: .utf8)!
            let event = try! JSONDecoder().decode(ServerEvent.self, from: data)
            assertEquals(event.eventType, expectedEventType)
        }
    }
}

@Suite
struct BlockingSocketClientTest {
    private func socketPair() throws -> (FileHandle, FileHandle) {
        var fds: [Int32] = [-1, -1]
        guard unsafe socketpair(AF_UNIX, SOCK_STREAM, 0, &fds) == 0 else { throw POSIXError(.EIO) }
        return (FileHandle(fileDescriptor: fds[0], closeOnDealloc: true), FileHandle(fileDescriptor: fds[1], closeOnDealloc: true))
    }

    private func bytes(_ value: UInt32) -> Data {
        withUnsafeBytes(of: value) { unsafe Data($0) }
    }

    @Test func testHandshakeRequestAndStream() throws {
        let (client, peer) = try socketPair()
        try peer.write(contentsOf: bytes(SOCKET_PROTOCOL_VERSION))
        let connection = try BlockingSocketClient(handle: client)
        let request = ClientRequest(args: ["echo", "--", "✓"], stdin: "input", windowId: 42, workspace: nil)
        try connection.write(request)
        let payload = try JSONEncoder().encode(request)
        #expect(try peer.read(upToCount: 4) == bytes(SOCKET_PROTOCOL_VERSION))
        #expect(try peer.read(upToCount: 4) == bytes(UInt32(payload.count)))
        assertSucc(ClientRequest.decodeJson(try #require(try peer.read(upToCount: payload.count))), request)

        try peer.write(contentsOf: bytes(3) + Data("one".utf8) + bytes(0) + bytes(3) + Data("two".utf8))
        #expect(try connection.readMessage() == Data("one".utf8))
        #expect(try connection.readMessage().isEmpty)
        #expect(try connection.readMessage() == Data("two".utf8))
    }

    @Test func testTruncatedResponse() throws {
        let (client, peer) = try socketPair()
        try peer.write(contentsOf: bytes(SOCKET_PROTOCOL_VERSION) + bytes(8) + Data([1, 2]))
        let connection = try BlockingSocketClient(handle: client)
        try peer.close()
        #expect(throws: (any Error).self) { try connection.readMessage() }
    }

    @Test func testIncompatibleVersion() throws {
        let (client, peer) = try socketPair()
        try peer.write(contentsOf: bytes(SOCKET_PROTOCOL_VERSION + 1))
        #expect(throws: SocketVersionMismatch.self) { try BlockingSocketClient(handle: client) }
    }

    @Test func testOversizedUnixPath() {
        #expect(throws: POSIXError(.ENAMETOOLONG)) { try BlockingSocketClient(path: String(repeating: "é", count: 100)) }
    }
}
