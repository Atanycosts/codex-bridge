import BridgeSecurity
import Foundation
import MCP

extension MCPServiceToolDispatcher {
  func callWeChatRefresh(
    _ name: MCPServiceToolName,
    arguments: [String: Value]?
  ) async throws -> CallTool.Result {
    guard name == .weChatRefreshChat else {
      throw MCPError.invalidParams("Unknown tool name.")
    }
    let values = try StrictToolArguments(
      arguments,
      allowed: ["contact"],
      required: ["contact"]
    )
    let contact = try values.requiredIdentifier("contact", maximumUTF8Bytes: 48)
    guard contact.range(of: #"^[a-z0-9][a-z0-9-]{0,47}$"#, options: .regularExpression) != nil
    else {
      throw MCPError.invalidParams(
        "Argument 'contact' must be a lowercase whitelist alias."
      )
    }

    let deadline = clock.now.advanced(by: .seconds(60))
    let receipt = try await withToolDeadline(until: deadline) {
      try await service.serviceWeChatRefreshChat(contact: contact, deadline: deadline)
    }
    guard receipt.contact == contact else {
      throw MCPToolAdapterError.invalidQueryOutput
    }
    if let error = receipt.error {
      let code = receipt.errorCode ?? "wechat_refresh_failed"
      let message = OutboundContentSecurity.redacted(error, maximumUTF8Bytes: 512)
      let dto: MCPToolErrorDTO
      switch code {
      case "contact_not_allowed", "invalid_request", "ambiguous_contact":
        dto = MCPToolErrorDTO(
          code: code,
          category: .callerError,
          message: message.isEmpty ? "The contact is not allowed by the local whitelist." : message,
          retryable: false,
          nextAction: "read_wechat_chat_index"
        )
      case "busy":
        dto = MCPToolErrorDTO(
          code: code,
          category: .stateConflict,
          message: message.isEmpty ? "This contact is already refreshing. Retry shortly." : message,
          retryable: true,
          nextAction: "retry"
        )
      default:
        dto = MCPToolErrorDTO(
          code: code,
          category: .infrastructureFailure,
          message: message.isEmpty ? "The local WeChat refresh task failed." : message,
          retryable: true,
          nextAction: "retry_or_check_local_sync"
        )
      }
      return try resultEncoder.encode(MCPToolErrorOutput(error: dto), isError: true)
    }
    guard receipt.index == "contacts/\(contact)/bridge-index.md" else {
      throw MCPToolAdapterError.invalidQueryOutput
    }
    return try resultEncoder.encode(ServiceWeChatRefreshOutput(receipt: receipt))
  }
}
