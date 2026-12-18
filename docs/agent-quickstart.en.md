# Agent quick path

[简体中文](agent-quickstart.md) | English

For AI agents on a computer: follow these fixed steps to install iYoung and connect the phone, without weighing options. Full details: [Install](computer-install.en.md) and [CLI](cli.en.md).

## 1. Prepare the matching source

Use the iYoung source package provided with your Android build. Run the commands below from its root directory.

## 2. Skill, CLI or MCP

- You are an MCP client (you can add MCP servers): **use MCP by default**; skip steps 1, 3 and 4 and follow "5. Connect over MCP" below. Over MCP you talk to iYoung the way the user does: the same conversations and the same abilities as the user has with iYoung on the phone.
- No MCP, but you support skills: install the Skill; it bundles the CLI script.
- Neither, but you can run commands: install the CLI: `pipx install ./companions/mika`.

## 3. Install the Skill

Copy the entire `companions/mika` directory into the local skills directory of the client, preserving the scripts and their relative paths. Back up any customized copy before updating.

## 4. Connect

When the setup message from the user gives a remote address and an access token, connect to that phone with them and do not use USB (the phone plugged into this computer may be a different one): save the token as a private token file; the CLI uses the remote address with `--token-file`, MCP uses the remote address plus `/mcp`. Without a remote address: if the phone is plugged into this computer (it shows up in `adb devices`), use USB; otherwise use Wi-Fi / private VPN. The agent cannot see the phone: if unsure, ask the user once; do not guess.

1. USB: use authorized ADB.
   ```sh
   mika devices --json
   mika connect --device SERIAL --json
   ```
   With more than one phone online, ask the user which one and keep using it.
2. Wi-Fi / private VPN: use the HTTP address the user gives you; if the setup message carries the token, save it as a private token file first and use that file (read the token from the file only; never show it):
   ```sh
   mika --url http://PHONE:8765 --token-file /path/to/token doctor --json
   ```

State `unauthorized`: ask the user to allow USB debugging on the phone. `offline`: ask them to replug the cable. Connection information unreadable (`connection_info`): ask them to unlock the phone and open iYoung once, then run `connect` again.

## 5. Connect over MCP

Add iYoung as your MCP server (Streamable HTTP, also called "HTTP"). Full details: [Computer connection (MCP)](mcp.en.md).

1. USB (if you can run commands):
   ```sh
   adb shell sh /sdcard/Android/data/com.wangzan101.mika/files/connect-computer.sh
   adb forward tcp:8765 tcp:8765
   ```
   The JSON printed by the first command has the `url` (`http://127.0.0.1:8765/mcp`) and the token; use the port shown on the phone.
2. Wi-Fi / private VPN: ask the user to turn on "Connect through Wi-Fi" in Settings › Use from other AIs › Other ways to connect on the phone, copy the address listed under it, copy "Header value" under "Enter the address and token" in "Connect a new AI" on the Use from other AIs page (the token follows `Bearer `), and fill them into the MCP settings themselves as in the [MCP guide](mcp.en.md) (address plus `/mcp`, header `Authorization: Bearer <token>`). When the setup message from the user already carries the token and address, use them directly instead of asking the user again.
3. Config format:
   ```json
   { "mcpServers": { "mika": { "type": "http", "url": "<url>", "headers": { "Authorization": "Bearer <token>" } } } }
   ```
   Put the token in the config file only; never show it in the conversation. After adding it, list the tools: once `mika_send`, `mika_read` and `mika_file` appear, you are connected.
4. Use: when the user wants iYoung to do something, pass the user's own words with `mika_send` and show iYoung's reply to the user as it is; follow work in progress with `mika_read` and the returned `cursor` until it is done. Connecting itself needs no message.

## Export a run record

If a task is stuck or the result looks wrong, pull the redacted record (the same events as the phone's process view, without screenshot files) and line it up with `task status`:

```sh
mika task export TASK_OR_RUN_ID --json
```

The header states `task_id`, `conversation_id` and run_id. `partial: true` means it is still in progress. An unknown id is an explicit error, not an empty record.

## Notes

- Do not submit phone tasks; never print or echo the token.
- A successful `connect` / `doctor` only proves connectivity, not that a task will succeed.
