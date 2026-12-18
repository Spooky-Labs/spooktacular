/// A bounded request for the named VM. Only the service chooses the network endpoint.
struct GreetingRequest: Codable, Sendable {
    /// The machine identity the operator inspected before waiting.
    let hostAlias: String
    /// The remaining time for this attempt, capped at ten seconds.
    let milliseconds: Int
}

/// The identity observed by the service after revalidating the same running boot.
struct GreetingResponse: Codable, Sendable {
    /// The SSH identity of the running VM.
    let hostAlias: String
    /// The address actually probed by the service.
    let address: String
    /// Nil only when a supported SSH identification line arrived.
    let issue: SSHProbeIssue?
}

/// The last observed stage of the SSH greeting probe.
enum SSHProbeIssue: String, Error, Codable, Sendable {
    /// Network.framework explicitly reported a local network policy denial.
    case denied
    /// The destination refused port 22.
    case refused
    /// No usable route to the guest was reported.
    case unreachable
    /// The TCP connection did not become ready.
    case connection
    /// TCP opened but no valid SSH identification line arrived.
    case greeting

    /// Report a second explicit denial separately from TCP and SSH failures.
    static let bothDenied = "macOS denied Local Network access to both spookd and spook. Check the host’s Local Network policy and the session running the command."

    /// Advice specific to the failed stage without logging guest data.
    var explanation: String {
        switch self {
        case .denied:
            return "macOS denied Local Network access to spookd. Check the host’s Local Network policy."
        case .refused: return "TCP port 22 refused the connection."
        case .unreachable: return "No route to the guest."
        case .connection: return "TCP port 22 did not connect."
        case .greeting: return "TCP connected without a valid SSH greeting."
        }
    }
}
