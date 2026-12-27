import CryptoKit
import Foundation
import SwiftProtobuf

typealias ConnectRequest = Spooktacular_Server_V1alpha1_ConnectRequest
typealias ConnectCommand = Spooktacular_Server_V1alpha1_Command
typealias ConnectOutcome = Spooktacular_Server_V1alpha1_CommandResult
typealias ConnectFetch = Spooktacular_Server_V1alpha1_FetchJitConfigRequest
typealias ConnectDeliver = @Sendable (ConnectFetch) async throws -> String
typealias ConnectOutput = AsyncStream<ConnectRequest>.Continuation

enum ConnectProblem: Error { case invalid, timeout, denied }

struct ConnectProfile: Codable, Sendable {
  enum Kind: String, Codable { case disposable, runner, agent, job }
  let kind: Kind
  let source: String
  let instance: UUID

  var resultOrigin: String?

  var valid: Bool {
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
