import Darwin
import Foundation
import SwiftProtobuf

typealias EC2Report = Spooktacular_Server_V1alpha1_EC2Metadata
typealias ConnectHostReport = Spooktacular_Server_V1alpha1_HostMetrics

struct InventorySharing: Decodable, Sendable {
  var network: Bool?
  var ec2: Bool?

  static func read(_ root: URL) -> Self {
    let url = root.appendingPathComponent("inventory.json")
    guard let data = try? Data(contentsOf: url),
      let flags = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
    return flags
  }

  func report(cloud: EC2Report?) -> ConnectHostReport {
    let machine = ProcessInfo.processInfo
    var result = ConnectHostReport()
    result.system = machine.operatingSystemVersionString
    result.model = Self.hardware("hw.model")
    result.chip = Self.hardware("machdep.cpu.brand_string")
    result.processors = UInt32(clamping: machine.processorCount)
    result.memoryBytes = machine.physicalMemory
    result.uptimeSeconds = UInt64(machine.systemUptime)
    result.thermal = switch machine.thermalState {
    case .nominal: "Nominal"
    case .fair: "Fair"
    case .serious: "Serious"
    case .critical: "Critical"
    @unknown default: "Unknown"
    }
    var samples = [Double](repeating: 0, count: 3)
    if getloadavg(&samples, 3) == 3 { result.load = samples }
    result.networkEnabled = network == true
    result.ec2Enabled = ec2 == true
    if result.networkEnabled { result.addresses = Self.addresses() }
    if result.ec2Enabled, let cloud { result.ec2 = cloud }
    return result
  }

  private static func hardware(_ name: String) -> String {
    var data = [UInt8](repeating: 0, count: 256)
    var count = data.count
    guard sysctlbyname(name, &data, &count, nil, 0) == 0 else { return "" }
    return String(decoding: data.prefix(while: { $0 != 0 }), as: UTF8.self)
  }

  private static func addresses() -> [Spooktacular_Server_V1alpha1_HostAddress] {
    var first: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&first) == 0, let first else { return [] }
    defer { freeifaddrs(first) }
    var result = [Spooktacular_Server_V1alpha1_HostAddress]()
    for node in sequence(first: first, next: { $0.pointee.ifa_next }) {
      let entry = node.pointee
      guard let addr = entry.ifa_addr,
        entry.ifa_flags & UInt32(IFF_UP | IFF_LOOPBACK) == UInt32(IFF_UP),
        [AF_INET, AF_INET6].contains(Int32(addr.pointee.sa_family)) else { continue }
      var buffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
      guard getnameinfo(addr, socklen_t(addr.pointee.sa_len), &buffer, socklen_t(NI_MAXHOST),
                        nil, 0, NI_NUMERICHOST) == 0 else { continue }
      let address = String(decoding: buffer.prefix(while: { $0 != 0 }).map { UInt8(bitPattern: $0) }, as: UTF8.self)
      result.append(.with { $0.interface = String(cString: entry.ifa_name); $0.address = address })
      if result.count == 64 { break }
    }
    return result
  }
}

// Only opted-in EC2 hosts query the local, link-local IMDSv2 service.
// The operator and server cannot supply a URL. Never forward the session token.
private final class MetadataRedirectGuard: NSObject, URLSessionTaskDelegate {
  func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                  newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
    completionHandler(nil)
  }
}

enum EC2Inventory {
  private struct Identity: Decodable {
    let instanceId, instanceType, region, availabilityZone, imageId, accountId: String
    var privateIp: String?
  }

  static func collect(network: Bool) async -> EC2Report? {
    let config = URLSessionConfiguration.ephemeral
    config.connectionProxyDictionary = [:]
    config.httpCookieStorage = nil
    config.urlCredentialStorage = nil
    config.urlCache = nil
    config.timeoutIntervalForResource = 2
    let session = URLSession(configuration: config, delegate: MetadataRedirectGuard(), delegateQueue: nil)
    defer { session.invalidateAndCancel() }
    let deadline = ContinuousClock.now.advanced(by: .seconds(10))
    return await collect(network: network) { request in
      guard !Task.isCancelled, ContinuousClock.now < deadline else { return nil }
      do {
        let (stream, response) = try await session.bytes(for: request)
        defer { stream.task.cancel() }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        var data = Data()
        for try await byte in stream {
          guard data.count < 16384 else { return nil }
          data.append(byte)
        }
        return String(data: data, encoding: .utf8)
      } catch { return nil }
    }
  }

  static func collect(network: Bool, fetch: (URLRequest) async -> String?) async -> EC2Report? {
    let base = URL(string: "http://169.254.169.254/latest/")!
    var put = URLRequest(url: base.appending(path: "api/token"))
    put.httpMethod = "PUT"
    put.setValue("60", forHTTPHeaderField: "X-aws-ec2-metadata-token-ttl-seconds")
    guard let token = await fetch(put), !token.isEmpty, !token.contains(where: \.isNewline) else { return nil }
    func read(_ path: String) async -> String {
      var request = URLRequest(url: base.appending(path: path))
      request.setValue(token, forHTTPHeaderField: "X-aws-ec2-metadata-token")
      return await fetch(request)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }
    let json = await read("dynamic/instance-identity/document")
    guard let identity = try? JSONDecoder().decode(Identity.self, from: Data(json.utf8)) else { return nil }
    var report = EC2Report()
    report.instance = identity.instanceId
    report.instanceType = identity.instanceType
    report.region = identity.region
    report.zone = identity.availabilityZone
    report.image = identity.imageId
    report.account = identity.accountId
    report.dedicatedHost = await read("meta-data/placement/host-id")
    report.observed = Int64(Date.now.timeIntervalSince1970)
    guard network else { return report }
    report.privateIp = identity.privateIp ?? ""
    report.publicIp = await read("meta-data/public-ipv4")
    report.privateDns = await read("meta-data/local-hostname")
    let root = "meta-data/network/interfaces/macs/"
    for line in await read(root).split(whereSeparator: \.isNewline).prefix(16) {
      let mac = String(line.trimmingCharacters(in: CharacterSet(charactersIn: "/")))
      guard mac.wholeMatch(of: #/([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}/#) != nil else { continue }
      let prefix = root + mac + "/"
      var item = Spooktacular_Server_V1alpha1_CloudInterface()
      item.mac = mac
      item.id = await read(prefix + "interface-id")
      item.vpc = await read(prefix + "vpc-id")
      item.subnet = await read(prefix + "subnet-id")
      item.groups = await read(prefix + "security-group-ids")
      item.localIps = await read(prefix + "local-ipv4s")
      item.ipv6 = await read(prefix + "ipv6s")
      report.interfaces.append(item)
    }
    return report
  }
}
