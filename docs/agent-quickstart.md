# Agent 快速路径

简体中文 | [English](agent-quickstart.en.md)

给电脑上的 AI Agent：按下面的固定步骤安装 iYoung 并连接手机，不用自己权衡方案。完整说明见[安装](computer-install.md)和[CLI](cli.md)。

## 1. 准备同版本源码

使用随 iYoung 安装包提供的配套源码，在源码根目录执行下方命令。

## 2. 选 Skill、CLI 还是 MCP

- 你是 MCP 客户端（能加 MCP 服务器）：**默认用 MCP**，跳过第 1、3、4 步，按下面「5. 用 MCP 连接」。经 MCP 你像用户一样跟 iYoung 说话，和用户在手机上用 iYoung 是同一段对话、同样的能力。
- 加不了 MCP、但支持 Skill：装 Skill，它自带 CLI 脚本。
- 两样都不行、但能执行命令：装 CLI：`pipx install ./companions/mika`。

## 3. 安装 Skill

将 `companions/mika` 整个目录复制到所用客户端的本地技能目录，保留内部脚本及目录结构。更新前先备份自己修改过的版本。

## 4. 连接

用户发来的连接说明里写了远程地址和访问令牌时，就用它连那台手机，不走 USB（电脑上插着的可能是另一台）：令牌存成私有令牌文件，CLI 用远程地址加 `--token-file`，MCP 用远程地址加 `/mcp`。没有远程地址时：手机用数据线连着这台电脑（`adb devices` 里有它）就走 USB；没插线时走 Wi-Fi / 私有 VPN。Agent 看不到手机：拿不准时问用户一次，不要猜。

1. USB：用已授权的 ADB。
   ```sh
   mika devices --json
   mika connect --device SERIAL --json
   ```
   不止一台在线时问用户用哪台，之后一直用这一台。
2. Wi-Fi / 私有 VPN：用用户给的 HTTP 地址；连接说明里带了令牌就先存成私有令牌文件，再用这个文件（令牌只从文件读，不显示内容）：
   ```sh
   mika --url http://PHONE:8765 --token-file /path/to/token doctor --json
   ```

状态 `unauthorized`：让用户在手机上允许 USB 调试。`offline`：让用户重新插拔数据线。读不到连接信息（`connection_info`）：让用户解锁手机、打开一次 iYoung，再运行 `connect`。

## 5. 用 MCP 连接

把 iYoung 加成你的 MCP 服务器（Streamable HTTP，也叫「HTTP」类型）。完整说明见[电脑连接（MCP）](mcp.md)。

1. USB（能执行命令时）：
   ```sh
   adb shell sh /sdcard/Android/data/com.wangzan101.mika/files/connect-computer.sh
   adb forward tcp:8765 tcp:8765
   ```
   第一条打印的 JSON 里有 `url`（`http://127.0.0.1:8765/mcp`）和令牌；以手机上显示的端口为准。
2. Wi-Fi / 私有 VPN：请用户在手机 设置 › 让 AI 用 iYoung › 其他连接方式 打开「经 Wi-Fi 连接」，复制下面列出的地址，再在 让 AI 用 iYoung 页「接一个新的 AI」的「填地址和令牌」里复制「请求头的值」（`Bearer ` 后面是令牌），自己按 [MCP 说明](mcp.md) 填进 MCP 设置（地址加 `/mcp`，请求头 `Authorization: Bearer <令牌>`）。用户发来的连接说明里已经带了令牌和地址时，直接用它填，不用再找用户要。
3. 配置写法：
   ```json
   { "mcpServers": { "mika": { "type": "http", "url": "<url>", "headers": { "Authorization": "Bearer <令牌>" } } } }
   ```
   令牌写进配置文件即可，不要在对话里显示。加好后列出工具，看到 `mika_send`、`mika_read`、`mika_file` 就算连上。
4. 用法：用户要 iYoung 做事时，用 `mika_send` 把用户的原话交给 iYoung，把 iYoung 的回话原样给用户看；在办的事用 `mika_read` 带上返回的 `cursor` 跟着，直到做完。连上这一步本身不用发消息。

## 导出运行记录

任务卡住或结果不对时，把这一轮的脱敏记录拉下来（和手机「查看过程」同一份事件，默认不含截图），再对照 `task status`：

```sh
mika task export TASK_OR_RUN_ID --json
```

头里的 `task_id`、`conversation_id`、run_id 写明对应关系。`partial: true` 表示还在进行。未知编号是明确错误，不是一份空记录。

## 注意

- 不提交手机任务，不打印、不回贴令牌。
- `connect` / `doctor` 成功只说明连通，不代表任务能成功。
