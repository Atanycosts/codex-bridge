import Foundation

public struct MCPWeChatRefreshReceipt: Codable, Equatable, Sendable {
  public let contact: String
  public let status: String
  public let messages: Int?
  public let first: String?
  public let last: String?
  public let index: String?
  public let error: String?
  public let errorCode: String?

  public init(
    contact: String,
    status: String,
    messages: Int? = nil,
    first: String? = nil,
    last: String? = nil,
    index: String? = nil,
    error: String? = nil,
    errorCode: String? = nil
  ) {
    self.contact = contact
    self.status = status
    self.messages = messages
    self.first = first
    self.last = last
    self.index = index
    self.error = error
    self.errorCode = errorCode
  }

  private enum CodingKeys: String, CodingKey {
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

struct ServiceWeChatRefreshOutput: Codable, Sendable {
  let schemaVersion = 1
  let contact: String
  let status: String
  let messages: Int
  let first: String
  let last: String
  let index: String

  init(receipt: MCPWeChatRefreshReceipt) throws {
    guard receipt.status == "updated" || receipt.status == "unchanged",
      let messages = receipt.messages,
      let first = receipt.first,
      let last = receipt.last,
      let index = receipt.index,
      receipt.error == nil
    else {
      throw MCPToolAdapterError.invalidQueryOutput
    }
    contact = receipt.contact
    status = receipt.status
    self.messages = messages
    self.first = first
    self.last = last
    self.index = index
  }

  private enum CodingKeys: String, CodingKey {
    case schemaVersion = "schema_version"
    case contact
    case status
    case messages
    case first
    case last
    case index
  }
}
