# WeChat refresh tool

`wechat_refresh_chat` is a ChatGPT-only MCP tool for triggering a fixed, local WeChat export refresh. It returns a small receipt and never returns chat message content.

## Contract

- Input: `contact`, an alias matching `^[a-z0-9][a-z0-9-]{0,47}$`.
- The local refresh script enforces its own contact whitelist and returns `contact_not_allowed` for every other alias.
- The Bridge service writes one request under `~/Library/Application Support/WeChatSync/requests/`, invokes `/bin/launchctl kickstart gui/<uid>/com.codexbridge.wechat-sync`, and polls the matching response for at most 60 seconds.
- Request files contain only `version`, `id`, and `contact`. Response files only contain status metadata and the relative index path.
- Both request and response files are removed before the MCP call finishes.
- The tool is hidden from non-ChatGPT clients and is rejected again by the dispatcher if called through another client.
- The tool does not expose a shell, arbitrary executable, arbitrary file read/write, or task submission path.

## Deployment boundary

The sync LaunchAgent, contact whitelist, and local export script are deployment-owned. The Bridge repository does not contain contact names, exported chats, or machine-specific paths.

For a side-by-side Bridge build, set `CODEX_BRIDGE_VAULT_SERVICE` to a dedicated Keychain service name. The default vault service remains unchanged for upstream installations.
