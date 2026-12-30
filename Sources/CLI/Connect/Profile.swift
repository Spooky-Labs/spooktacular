import CryptoKit
import Foundation
import SwiftProtobuf

typealias ConnectRequest = Spooktacular_Server_V1alpha1_ConnectRequest
typealias ConnectCommand = Spooktacular_Server_V1alpha1_Command
typealias ConnectOutcome = Spooktacular_Server_V1alpha1_CommandResult
typealias ConnectFetch = Spooktacular_Server_V1alpha1_FetchJitConfigRequest
typealias ConnectDeliver = @Sendable (ConnectFetch) async throws -> String

enum ConnectProblem: Error { case invalid, timeout, denied }

struct ConnectProfile: Codable, Sendable {
  enum Kind: String, Codable { case disposable, runner, agent, job, launch }
  let kind: Kind
  var source: String?
  var instance: UUID?
  var image: String?

  var resultOrigin: String?

  var os: String?
  var diskGiB: UInt64?
  var allowUserData: Bool?
  var networkMode: GuestNetwork.Mode?
  var networkPolicy: NetworkPolicy?
  var networkGroup: String?

  var approvedNetwork: GuestNetwork {
    GuestNetwork(mode: networkMode ?? .shared, group: networkGroup,
                 policy: networkPolicy, pooled: networkGroup == nil ? nil : true)
  }

  func available(on daemon: Response) -> Bool {
    guard valid else { return false }
    guard let networkMode else { return true }
    guard daemon.networkModes?.contains(networkMode.rawValue) == true else { return false }
    if networkGroup != nil && daemon.networkModes?.contains("restricted") != true { return false }
    return true
  }

  func network(for launch: Spooktacular_Server_V1alpha1_LaunchConfiguration) throws -> GuestNetwork? {
    guard valid, (launch.networkMode.isEmpty ? "shared" : launch.networkMode) == approvedNetwork.mode.rawValue,
          launch.networkPolicy == (networkPolicy?.name ?? ""), launch.networkGroup == (networkGroup ?? "") else { throw ConnectProblem.denied }
    return launch.networkMode.isEmpty ? nil : approvedNetwork
  }

  var offer: Spooktacular_Server_V1alpha1_LaunchProfile? {
    guard kind == .launch, let os, Guest(rawValue: os) != nil,
      let diskGiB, (1...65536).contains(diskGiB), resultOrigin == nil else { return nil }
    return .with {
      $0.os = os
      $0.diskBytes = diskGiB * gib
      $0.allowUserData = allowUserData == true
      $0.networkMode = approvedNetwork.mode.rawValue
      $0.networkPolicy = networkPolicy?.name ?? ""
      $0.networkGroup = networkGroup ?? ""
    }
  }

  var valid: Bool {
    if kind == .launch {
      return offer != nil && (try? approvedNetwork.validate()) != nil
    }
    guard networkGroup == nil, (try? approvedNetwork.validate()) != nil,
          networkMode == nil || (kind != .agent && networkMode == .restricted) else { return false }
    guard os == nil, diskGiB == nil, allowUserData == nil else { return false }
    if kind == .job || kind == .runner {
      guard let origin = resultOrigin, !origin.hasSuffix("/"),
        (try? ServerConnection.parse(origin)) != nil else { return false }
      return true
    }
    return resultOrigin == nil
  }

  var validSource: Bool {
    guard let image else { return source.map(validIdentifier) == true && instance != nil }
    return kind != .agent && source == nil && instance == nil && (try? OCIReference(image).digest) != nil
  }

  var digest: Data {
    get throws {
      let encoder = JSONEncoder()
      encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
      // The registry pin is portable. Local instance IDs still fence every clone.
      var identity = self
      if image != nil { identity.source = nil; identity.instance = nil }
      return Data(SHA256.hash(data: try encoder.encode(identity)))
    }
  }
}
