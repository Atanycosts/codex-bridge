import MCP

extension MCPServiceToolCatalog {
  static let weChatRefreshChat = Tool(
    name: MCPServiceToolName.weChatRefreshChat.rawValue,
    title: "Refresh WeChat chat export",
    description:
      "Refresh the local read-only export for one explicitly whitelisted WeChat contact. "
      + "Pass the alias from bridge-index.md, wait for the fixed local sync task, and return "
      + "only a receipt. This tool does not return chat messages. After success, read the "
      + "returned index with read_project_file and then read only the needed daily files.",
    inputSchema: objectSchema(
      properties: [
        "contact": [
          "type": "string",
          "minLength": 1,
          "maxLength": 48,
          "pattern": "^[a-z0-9][a-z0-9-]{0,47}$",
          "description":
            "Whitelisted contact alias from the project's bridge-index.md, for example contact-alias.",
        ]
      ],
      required: ["contact"]
    ),
    annotations: Tool.Annotations(
      readOnlyHint: false,
      destructiveHint: false,
      idempotentHint: false,
      openWorldHint: false
    ),
    outputSchema: outputSchema(
      properties: [
        "contact": stringSchema,
        "status": [
          "type": "string",
          "enum": ["updated", "unchanged"],
        ],
        "messages": integerSchema(minimum: 0),
        "first": stringSchema,
        "last": stringSchema,
        "index": stringSchema,
      ],
      required: ["contact", "status", "messages", "first", "last", "index"]
    )
  )
}
