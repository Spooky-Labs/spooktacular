import Foundation
import Testing
@testable import SpookCore

@Suite("ORAS registry transport", .timeLimit(.minutes(1)))
struct ORASTransportTests {
    private let repository = "localhost:5000/build/mac"
    private let digest = "sha256:" + String(repeating: "a", count: 64)

    /// Run a stand-in executable through the real process and file-descriptor boundary.
    private func withORAS(_ script: String, test: (String) async throws -> Void) async throws {
        let manager = FileManager.default
        let directory = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try manager.createDirectory(at: directory, withIntermediateDirectories: false,
                                    attributes: [.posixPermissions: 0o700])
        defer { try? manager.removeItem(at: directory) }
        let executable = directory.appendingPathComponent("fake oras")
        try "#!/bin/sh\nset -eu\n\(script)\n".write(to: executable, atomically: false, encoding: .utf8)
        try manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
        try await test(executable.path)
    }

    @Test(arguments: ["oras", "", "/usr/bin", "/nonexistent/oras", "/usr/bin/true\0ignored"])
    func invalidOverrideFailsClosed(_ path: String) {
        #expect(throws: Failure.self) { try ORASTransport(plaintextForLoopback: false, path: path) }
    }

    @Test func preservesExactManifestAndBlobBytesOverTLS() async throws {
        try await withORAS("""
        [ "$#" -eq 7 ]
        case "$*" in
          "manifest fetch --output - --plain-http=false -- \(repository):v1") printf '%s' '{ "schemaVersion": 2 }' ;;
          "blob fetch --output - --plain-http=false -- \(repository)@\(digest)") printf '\\000\\377\\n' ;;
          *) exit 1 ;;
        esac
        """) { path in
            let transport = try ORASTransport(plaintextForLoopback: false, path: path)
            let manifest = try await transport.fetchManifest("\(repository):v1")
            #expect(manifest == Data(#"{ "schemaVersion": 2 }"#.utf8))
            let blob = try await transport.fetchBlob(digest, size: 3, repository: repository)
            #expect(blob == Data([0, 255, 10]))
        }
    }

    @Test func privateUploadsAllowSkippedBlobs() async throws {
        try await withORAS("""
        [ "$#" -eq 8 ]
        echo "$1" >> "$0.calls"
        [ "$(/usr/bin/stat -f '%Lp %l')" = '600 0' ]
        case "$*" in
          "manifest push --media-type application/vnd.oci.image.manifest.v1+json --plain-http=false -- \(repository):v1 -")
            [ "$(/bin/cat)" = '{"schemaVersion":2}' ] ;;
          "blob push --size 1048576 --plain-http=false -- \(repository)@\(digest) -")
            exit 0 ;; # Already present. Skip reading stdin.
          *) exit 1 ;;
        esac
        """) { path in
            let transport = try ORASTransport(plaintextForLoopback: false, path: path)
            try await transport.pushManifest(Data(#"{"schemaVersion":2}"#.utf8), to: "\(repository):v1")
            try await transport.pushBlob(Data(count: 1_048_576), digest: digest, repository: repository)
            let calls = try String(contentsOfFile: path + ".calls", encoding: .utf8)
            #expect(calls.split(separator: "\n") == ["manifest", "blob"])
        }
    }

    @Test func plaintextIsConfinedToLoopbackTests() async throws {
        try await withORAS(#"[ "$5" = "--plain-http=true" ] && printf '{}'"#) { path in
            let transport = try ORASTransport(plaintextForLoopback: true, path: path)
            for host in ["127.0.0.1:5000", "localhost", "[::1]:5000"] {
                #expect(try await transport.fetchManifest("\(host)/build/mac:v1") == Data("{}".utf8))
            }
            for host in ["registry.example.com", "localhost.example.com", "127.0.0.1:5000@remote"] {
                await #expect(throws: Failure.self) { try await transport.fetchManifest("\(host)/build/mac:v1") }
            }
        }
    }

    @Test(arguments: [-1, 65_536, 65_537, 65_538, Int.max])
    func acceptsOnlyExactBlobLength(size: Int) async throws {
        try await withORAS("exec /usr/bin/head -c 65537 /dev/zero") { path in
            let transport = try ORASTransport(plaintextForLoopback: false, path: path)
            if size == 65_537 {
                #expect(try await transport.fetchBlob(digest, size: size, repository: repository) == Data(count: size))
            } else {
                await #expect(throws: Failure.self) { try await transport.fetchBlob(digest, size: size, repository: repository) }
            }
        }
    }

    @Test(arguments: [("exec /usr/bin/yes", 10.0, "exceeds"), ("exec /bin/sleep 30", 1.0, "timed out"),
                      ("exec 1>&-; exec /bin/sleep 30", 1.0, "timed out")])
    func stopsUnboundedOutputAndStalledChildren(script: String, timeout: TimeInterval, expected: String) async throws {
        try await withORAS(script) { path in
            let transport = try ORASTransport(plaintextForLoopback: false, path: path, timeout: timeout)
            let error = await #expect(throws: Failure.self) { try await transport.fetchManifest("\(repository):v1") }
            #expect(error?.localizedDescription.contains(expected) == true)
        }
    }

    @Test func failedCommandHidesRegistryOutput() async throws {
        try await withORAS("echo partial; echo sensitive-marker >&2; exit 1") { path in
            let transport = try ORASTransport(plaintextForLoopback: false, path: path)
            let error = await #expect(throws: Failure.self) { try await transport.fetchManifest("\(repository):v1") }
            #expect(error?.localizedDescription.contains("manifest fetch failed") == true)
            #expect(error?.localizedDescription.contains("sensitive-marker") == false)
        }
    }

    @Test func retriesTransientBlobFailureAndDrainsLargeDiagnostics() async throws {
        try await withORAS("""
        if [ ! -e "$0.retry" ]; then
            touch "$0.retry"
            echo '503 Service Unavailable' >&2
            head -c 131072 /dev/zero >&2
            exit 1
        fi
        printf 'ok'
        """) { path in
            let transport = try ORASTransport(plaintextForLoopback: false, path: path)
            #expect(try await transport.fetchBlob(digest, size: 2, repository: repository) == Data("ok".utf8))
        }
    }

    @Test func tagTimeoutAndAuthenticationErrorsAreNeverReplayed() async throws {
        try await withORAS("""
        echo "$1" >> "$0.calls"
        if [ "$1" = manifest ]; then echo '504 Gateway Timeout' >&2; else echo '401 Unauthorized' >&2; fi
        exit 1
        """) { path in
            let transport = try ORASTransport(plaintextForLoopback: false, path: path)
            await #expect(throws: Failure.self) { try await transport.pushManifest(Data(), to: "\(repository):v1") }
            await #expect(throws: Failure.self) { try await transport.fetchBlob(digest, size: 1, repository: repository) }
            #expect(try String(contentsOfFile: path + ".calls", encoding: .utf8) == "manifest\nblob\n")
        }
    }

    @Test func cancelsBlockedChild() async throws {
        try await withORAS(": > \"$0.started\"; exec /bin/sleep 30") { path in
            let transport = try ORASTransport(plaintextForLoopback: false, path: path)
            let request = Task { try await transport.fetchManifest("\(repository):v1") }
            defer { request.cancel() }
            // Process startup can queue behind other tests. Time cancellation only once the child is live.
            let marker = path + ".started"
            let deadline = ContinuousClock.now + .seconds(20)
            while !FileManager.default.fileExists(atPath: marker), ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(20))
            }
            try #require(FileManager.default.fileExists(atPath: marker), "ORAS test child did not start")
            let start = ContinuousClock.now
            request.cancel()
            await #expect(throws: CancellationError.self) { try await request.value }
            #expect(start.duration(to: .now) < .seconds(3))
        }
    }
}
