import BridgeMCP
import Foundation

#if os(macOS)
  import Darwin
#endif

extension BridgeServiceApplication {
  public func serviceWeChatRefreshChat(
    contact: String,
    deadline: ContinuousClock.Instant
  ) async throws -> MCPWeChatRefreshReceipt {
    try Self.checkDeadline(deadline)
    return try await ServiceWeChatRefreshClient.live.refresh(
      contact: contact,
      deadline: deadline
    )
  }
}

private struct ServiceWeChatRefreshClient: Sendable {
  static let live = ServiceWeChatRefreshClient()

  private struct QueueRequest: Encodable {
    let version = 1
    let id: String
    let contact: String
  }

  private struct QueueResponse: Decodable {
    let version: Int
    let id: String
    let contact: String
    let status: String
    let messages: Int?
    let first: String?
    let last: String?
    let index: String?
    let error: String?
    let errorCode: String?

    private enum CodingKeys: String, CodingKey {
      case version
      case id
      case contact
      case status
      case messages
      case first
      case last
      case index
      case error
      case errorCode = "error_code"
    }
  }

  func refresh(
    contact: String,
    deadline: ContinuousClock.Instant
  ) async throws -> MCPWeChatRefreshReceipt {
    #if os(macOS)
      let fileManager = FileManager.default
      let queueRoot =
        fileManager.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/WeChatSync", isDirectory: true)
      let requestsDirectory = queueRoot.appendingPathComponent(
        "requests", isDirectory: true)
      let responsesDirectory = queueRoot.appendingPathComponent(
        "responses", isDirectory: true)
      try ensurePrivateDirectory(queueRoot, fileManager: fileManager)
      try ensurePrivateDirectory(requestsDirectory, fileManager: fileManager)
      try ensurePrivateDirectory(responsesDirectory, fileManager: fileManager)

      let requestID = UUID().uuidString.lowercased()
      let requestURL = requestsDirectory.appendingPathComponent("\(requestID).json")
      let responseURL = responsesDirectory.appendingPathComponent("\(requestID).json")
      let request = QueueRequest(id: requestID, contact: contact)
      let requestData = try JSONEncoder().encode(request)
      try requestData.write(to: requestURL, options: [.atomic])
      try fileManager.setAttributes(
        [.posixPermissions: 0o600],
        ofItemAtPath: requestURL.path
      )

      let outcome: Result<MCPWeChatRefreshReceipt, Error>
      do {
        let receipt = try await waitForResponse(
          requestID: requestID,
          contact: contact,
          responseURL: responseURL,
          fileManager: fileManager,
          deadline: deadline
        )
        outcome = .success(receipt)
      } catch {
        outcome = .failure(error)
      }
      return try finish(
        outcome,
        files: [requestURL, responseURL],
        fileManager: fileManager
      )
    #else
      throw BridgeMCPQueryError.unavailable
    #endif
  }

  #if os(macOS)
    private func ensurePrivateDirectory(
      _ url: URL,
      fileManager: FileManager
    ) throws {
      try fileManager.createDirectory(
        at: url,
        withIntermediateDirectories: true,
        attributes: [.posixPermissions: 0o700]
      )
      try fileManager.setAttributes(
        [.posixPermissions: 0o700],
        ofItemAtPath: url.path
      )
    }

    private func waitForResponse(
      requestID: String,
      contact: String,
      responseURL: URL,
      fileManager: FileManager,
      deadline: ContinuousClock.Instant
    ) async throws -> MCPWeChatRefreshReceipt {
      guard ContinuousClock.now < deadline else {
        throw BridgeMCPQueryError.timeout
      }
      var kickstartSucceeded = await kickstartRefreshTask()
      var pollCount = 0
      while ContinuousClock.now < deadline {
        if fileManager.fileExists(atPath: responseURL.path) {
          return try decodeResponse(
            at: responseURL,
            requestID: requestID,
            contact: contact,
            fileManager: fileManager
          )
        }
        if (!kickstartSucceeded && pollCount == 25) || pollCount == 75 {
          kickstartSucceeded = await kickstartRefreshTask()
        }
        pollCount += 1
        try await Task.sleep(for: .milliseconds(200))
      }
      throw BridgeMCPQueryError.timeout
    }

    private func decodeResponse(
      at url: URL,
      requestID: String,
      contact: String,
      fileManager: FileManager
    ) throws -> MCPWeChatRefreshReceipt {
      let attributes = try fileManager.attributesOfItem(atPath: url.path)
      if let size = (attributes[.size] as? NSNumber)?.intValue, size > 16 * 1_024 {
        throw BridgeMCPQueryError.unavailable
      }
      let response = try JSONDecoder().decode(
        QueueResponse.self,
        from: Data(contentsOf: url)
      )
      guard response.version == 1,
        response.id == requestID,
        response.contact == contact
      else {
        throw BridgeMCPQueryError.unavailable
      }
      if response.status == "error" {
        return MCPWeChatRefreshReceipt(
          contact: contact,
          status: "error",
          error: response.error ?? "The local WeChat refresh task failed.",
          errorCode: response.errorCode ?? "refresh_failed"
        )
      }
      guard response.status == "updated" || response.status == "unchanged",
        let messages = response.messages,
        messages >= 0,
        let first = response.first,
        let last = response.last,
        let index = response.index,
        !first.isEmpty,
        first.utf8.count <= 64,
        first.rangeOfCharacter(from: .controlCharacters) == nil,
        !last.isEmpty,
        last.utf8.count <= 64,
        last.rangeOfCharacter(from: .controlCharacters) == nil,
        index == "contacts/\(contact)/bridge-index.md",
        response.error == nil,
        response.errorCode == nil
      else {
        throw BridgeMCPQueryError.unavailable
      }
      return MCPWeChatRefreshReceipt(
        contact: contact,
        status: response.status,
        messages: messages,
        first: first,
        last: last,
        index: index
      )
    }

    private func kickstartRefreshTask() async -> Bool {
      let launchctl = URL(fileURLWithPath: "/bin/launchctl")
      let arguments = [
        "kickstart",
        "gui/\(getuid())/com.codexbridge.wechat-sync",
      ]
      return await Task.detached(priority: .utility) {
        let process = Process()
        process.executableURL = launchctl
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
          try process.run()
          process.waitUntilExit()
          return process.terminationStatus == 0
        } catch {
          return false
        }
      }.value
    }

    private func finish(
      _ outcome: Result<MCPWeChatRefreshReceipt, Error>,
      files: [URL],
      fileManager: FileManager
    ) throws -> MCPWeChatRefreshReceipt {
      var cleanupError: Error?
      for file in files {
        do {
          try fileManager.removeItem(at: file)
        } catch let error as CocoaError
          where error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile
        {
          continue
        } catch {
          if cleanupError == nil {
            cleanupError = error
          }
        }
      }
      switch outcome {
      case .success(let receipt):
        if let cleanupError {
          throw cleanupError
        }
        return receipt
      case .failure(let error):
        throw error
      }
    }
  #endif
}
