import CryptoKit
import Foundation
import Testing
import TrueSightCore

@testable import TrueSightIngestProxy

@Test func authorizationBearerProducesDeterministicFingerprintWithoutStoringRawKey() async throws {
    let rawKey = "sk-test-123"
    let expectedDigest = SHA256.hash(data: Data(rawKey.utf8))
    let expectedFingerprint = expectedDigest.prefix(8).map { String(format: "%02x", $0) }.joined()

    let body = Data(
        #"{"model":"deepseek-chat","usage":{"prompt_tokens":10,"completion_tokens":4}}"#.utf8
    )
    let response = ProxyTestSupport.response(
        headers: ["Content-Type": "application/json"],
        body: body
    )
    let upstream = try MockUpstream(response: response)
    let upstreamPort = try await upstream.start()
    let route = try ProxyTestSupport.mockRoute(upstreamPort: upstreamPort)
    let (proxy, proxyPort) = try await ProxyTestSupport.startProxy(routes: [route])
    defer { Task { await proxy.stop() } }
    let events = proxy.events()

    let request = ProxyTestSupport.request(
        path: "/deepseek/chat/completions",
        headers: ["Authorization": "Bearer \(rawKey)"],
        body: Data(#"{"model":"deepseek-chat"}"#.utf8)
    )
    _ = try await ProxyTestSupport.exchange(port: proxyPort, request: request)
    let collected = try await ProxyTestSupport.collectEvents(events, count: 2)
    let worker = try #require(ProxyTestSupport.workers(in: collected).first)
    let usage = try #require(ProxyTestSupport.usages(in: collected).first)

    #expect(expectedFingerprint.count == 16)
    #expect(worker.keyFingerprint == expectedFingerprint)
    #expect(usage.keyFingerprint == expectedFingerprint)
    #expect(worker.keyFingerprint == usage.keyFingerprint)

    let encoder = JSONEncoder()
    let workerJSON = String(data: try encoder.encode(worker), encoding: .utf8) ?? ""
    let usageJSON = String(data: try encoder.encode(usage), encoding: .utf8) ?? ""
    #expect(!workerJSON.contains(rawKey))
    #expect(!usageJSON.contains(rawKey))
    #expect(!String(describing: worker).contains(rawKey))
    #expect(!String(describing: usage).contains(rawKey))

    await upstream.stop()
}

@Test func twoDifferentAPIKeysProduceDistinctFingerprints() async throws {
    let body = Data(
        #"{"model":"deepseek-chat","usage":{"prompt_tokens":5,"completion_tokens":2}}"#.utf8
    )
    let response = ProxyTestSupport.response(
        headers: ["Content-Type": "application/json"],
        body: body
    )
    let upstream = try MockUpstream(response: response)
    let upstreamPort = try await upstream.start()
    let route = try ProxyTestSupport.mockRoute(upstreamPort: upstreamPort)
    let (proxy, proxyPort) = try await ProxyTestSupport.startProxy(routes: [route])
    defer { Task { await proxy.stop() } }
    let events = proxy.events()

    let firstRequest = ProxyTestSupport.request(
        path: "/deepseek/chat/completions",
        headers: ["Authorization": "Bearer sk-first-key"],
        body: Data(#"{"model":"deepseek-chat"}"#.utf8)
    )
    _ = try await ProxyTestSupport.exchange(port: proxyPort, request: firstRequest)

    let secondRequest = ProxyTestSupport.request(
        path: "/deepseek/chat/completions",
        headers: ["Authorization": "Bearer sk-second-key"],
        body: Data(#"{"model":"deepseek-chat"}"#.utf8)
    )
    _ = try await ProxyTestSupport.exchange(port: proxyPort, request: secondRequest)

    // Both requests originate from this test process, so WorkerAnnouncer emits
    // one workerAppeared event and two usage events.
    let collected = try await ProxyTestSupport.collectEvents(events, count: 3)
    let worker = try #require(ProxyTestSupport.workers(in: collected).first)
    let usages = ProxyTestSupport.usages(in: collected)

    #expect(usages.count == 2)
    #expect(worker.keyFingerprint == usages[0].keyFingerprint)
    #expect(usages[0].keyFingerprint != nil)
    #expect(usages[1].keyFingerprint != nil)
    #expect(usages[0].keyFingerprint != usages[1].keyFingerprint)

    await upstream.stop()
}

@Test func missingAuthorizationHeaderYieldsNilKeyFingerprint() async throws {
    let body = Data(
        #"{"model":"deepseek-chat","usage":{"prompt_tokens":3,"completion_tokens":1}}"#.utf8
    )
    let response = ProxyTestSupport.response(
        headers: ["Content-Type": "application/json"],
        body: body
    )
    let upstream = try MockUpstream(response: response)
    let upstreamPort = try await upstream.start()
    let route = try ProxyTestSupport.mockRoute(upstreamPort: upstreamPort)
    let (proxy, proxyPort) = try await ProxyTestSupport.startProxy(routes: [route])
    defer { Task { await proxy.stop() } }
    let events = proxy.events()

    let request = ProxyTestSupport.request(
        path: "/deepseek/chat/completions",
        body: Data(#"{"model":"deepseek-chat"}"#.utf8)
    )
    _ = try await ProxyTestSupport.exchange(port: proxyPort, request: request)
    let collected = try await ProxyTestSupport.collectEvents(events, count: 2)
    let worker = try #require(ProxyTestSupport.workers(in: collected).first)
    let usage = try #require(ProxyTestSupport.usages(in: collected).first)

    #expect(worker.keyFingerprint == nil)
    #expect(usage.keyFingerprint == nil)

    await upstream.stop()
}

@Test func keyFingerprintHandlesBearerCaseInsensitivityWhitespaceAndXAPIKey() {
    let bearerHead = HTTPRequestHead(
        method: "POST",
        target: "/v1/messages",
        version: "HTTP/1.1",
        headers: [
            HTTPHeader(
                name: "authorization",
                value: "  bEaReR   sk-test-123  ",
                rawLine: Data("Authorization:   bEaReR   sk-test-123  ".utf8)
            )
        ]
    )
    let xAPIKeyHead = HTTPRequestHead(
        method: "POST",
        target: "/v1/messages",
        version: "HTTP/1.1",
        headers: [
            HTTPHeader(
                name: "x-api-key",
                value: "sk-test-123",
                rawLine: Data("x-api-key: sk-test-123".utf8)
            )
        ]
    )
    let emptyBearerHead = HTTPRequestHead(
        method: "POST",
        target: "/v1/messages",
        version: "HTTP/1.1",
        headers: [
            HTTPHeader(
                name: "authorization",
                value: "Bearer   ",
                rawLine: Data("Authorization: Bearer   ".utf8)
            )
        ]
    )

    let bearerFingerprint = KeyFingerprint.from(bearerHead)
    let xAPIKeyFingerprint = KeyFingerprint.from(xAPIKeyHead)
    #expect(bearerFingerprint != nil)
    #expect(bearerFingerprint?.count == 16)
    #expect(bearerFingerprint == xAPIKeyFingerprint)
    #expect(KeyFingerprint.from(emptyBearerHead) == nil)
}
