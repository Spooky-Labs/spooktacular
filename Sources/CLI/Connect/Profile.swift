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
  let source: String
  let instance: UUID

  var resultOrigin: String?

  var os: String?
  var diskGiB: UInt64?
  var allowUserData: Bool?

  var offer: Spooktacular_Server_V1alpha1_LaunchProfile? {
    guard kind == .launch, let os, Guest(rawValue: os) != nil,
      let diskGiB, (1...65536).contains(diskGiB), resultOrigin == nil else { return nil }
    return .with {
      $0.os = os
      $0.diskBytes = diskGiB * gib
      $0.allowUserData = allowUserData == true
    }
  }

  var valid: Bool {
    if kind == .launch { return offer != nil }
    guard os == nil, diskGiB == nil, allowUserData == nil else { return false }
    if kind == .job || kind == .runner {
      guard let origin = resultOrigin, !origin.hasSuffix("/"),
        (try? ServerConnection.parse(origin)) != nil else { return false }
      return true
    }
    return resultOrigin == nil
  }

  var digest: Data {
    get throws {
      let encoder = JSONEncoder()
      encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
      return Data(SHA256.hash(data: try encoder.encode(self)))
    }
  }
}
