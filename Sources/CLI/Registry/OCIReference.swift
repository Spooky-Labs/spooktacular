import Foundation

/// A fully qualified repository and an explicit tag or immutable digest.
/// Reject credentials, URLs and option-like arguments before invoking the transport.
struct OCIReference: Sendable {
    let repository: String
    let value: String
    let digest: String?

    init(_ value: String, pushing: Bool = false) throws {
        let usage = Failure(pushing
            ? "Publish to a tagged reference such as ghcr.io/team/build:v1."
            : "Use registry/repository:tag or registry/repository@sha256:<64 lowercase hex digits>.", code: 2)
        guard value.utf8.count <= 512, let slash = value.firstIndex(of: "/"),
              let split = value[slash...].lastIndex(where: { $0 == "@" || $0 == ":" }) else { throw usage }
        let host = value[..<slash].split(separator: ":", omittingEmptySubsequences: false)
        guard host.count <= 2, let domain = host.first, !domain.isEmpty, domain.count <= 253,
              domain.contains(".") || domain == "localhost" || host.count == 2,
              domain.split(separator: ".", omittingEmptySubsequences: false).allSatisfy({
                  $0.wholeMatch(of: #/[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?/#) != nil
              }) else { throw usage }
        if host.count == 2 {
            guard host[1].wholeMatch(of: #/[0-9]{1,5}/#) != nil,
                  let port = UInt16(host[1]), port > 0 else { throw usage }
        }
        let separator: String.Index
        if let at = value.firstIndex(of: "@") {
            let digest = String(value[value.index(after: at)...])
            guard !pushing, at > slash, OCIDigest.valid(digest) else { throw usage }
            self.digest = digest
            separator = at
        } else {
            guard value[value.index(after: split)...].wholeMatch(of: #/[a-zA-Z0-9_][a-zA-Z0-9_.-]{0,127}/#) != nil else { throw usage }
            digest = nil
            separator = split
        }
        let path = value[value.index(after: slash)..<separator]
        guard !path.isEmpty, path.count <= 255,
              path.split(separator: "/", omittingEmptySubsequences: false).allSatisfy({
                  $0.wholeMatch(of: #/[a-z0-9]+(?:(?:[._]|__|-+)[a-z0-9]+)*/#) != nil
              }) else { throw usage }
        repository = String(value[..<separator])
        self.value = value
    }
}
