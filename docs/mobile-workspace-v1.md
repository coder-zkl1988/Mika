# 移动工作区同步 v1

同一服务环境内，用经验证的 `(tenant_id, user_id)` 定位一份工作区。iOS 和 Android 各自保存本机副本和上次确认的版本，联网同步后共享下列数据。对话正文和附件原件继续走 `chat-history`，不写入工作区。**客户端和本仓库的参考实现不会自动开通生产接口。**

## 服务端接入

在现有 Harness 服务挂载 `GET` 和 `POST /api/v1/dsh/mobile-workspace`。两种请求都用与 `chat-history` 相同的 Bearer 会话和 HTTPS。必须先验证会话、租户成员资格及访问权限，不能从客户端传入的账号字段、路径或 `X-User` 等请求头选择所有者。响应使用 UTF-8 JSON 和 `Cache-Control: no-store`。

[Python 参考实现](../tools/mobile_workspace/workspace.py) 提供 `workspace_app(WorkspaceStore(db_path), authenticate)`。`authenticate(environ)` 由宿主实现，返回已验证的两个非空字符串 `(tenant_id, user_id)`，未认证返回 `None`。保留完整 `PATH_INFO`，传递实际请求长度，不记录令牌或请求正文。参考存储用 SQLite 文件和写事务；多实例部署需使用同一个支持事务与条件更新的持久存储，不能各自保存独立副本。为工作区数据配置访问控制、静态加密、备份与账号注销清理。

## 读写示例

`GET` 不带请求体。初次访问返回 200：

```json
{"version":1,"revision":0,"data":{"persona":null,"memories":[],"projects":[],"tasks":[],"skills":[],"threads":[]}}
```

`POST` 使用 `Content-Type: application/json`。提交完整合并结果而非增量，`revision` 是刚读取的服务端版本。例如保存一条任务：

```json
{"version":1,"revision":0,"data":{"memories":[],"projects":[],"tasks":[{"id":"brief","title":"简报","text":"整理今日进度","fillIn":false}],"skills":[],"threads":[]}}
```

在同一事务中比较版本并写入。成功返回 200，版本加一，原样返回已接受数据：

```json
{"version":1,"revision":1,"status":"saved","data":{"memories":[],"projects":[],"tasks":[{"id":"brief","title":"简报","text":"整理今日进度","fillIn":false}],"skills":[],"threads":[]}}
```

另一台设备仍提交版本 0 时，**不写入**，返回 200 和当前完整快照：

```json
{"version":1,"revision":1,"status":"conflict","data":{"memories":[],"projects":[],"tasks":[{"id":"brief","title":"简报","text":"整理今日进度","fillIn":false}],"skills":[],"threads":[]}}
```

`status` 只出现在 POST 响应中。参考接口错误码：400 格式或字段无效，401 会话无效，404 接口未开通，405 方法不支持，413 请求超过 3 MiB，415 媒体类型不支持，503 存储不可用。旧服务返回 404 时，客户端保留本机更改并单独提示，不影响原有历史同步。不要用空文档代替读取错误。

## 字段与边界

见[两端和服务端共用的完整样例](mobile-workspace-v1.json)。五个数组必须存在；`persona` 和 `projectID` 可以省略或为 `null`。版本号、时间戳都是非负有符号 64 位整数，时间单位为 Unix 毫秒。各数组内 ID 唯一，通常为 1–64 个 ASCII 字母、数字、`_` 或 `-`。不接受未知字段。

| 字段 | 同步内容及限制 |
| --- | --- |
| `persona` | 当前称呼（最多 16 个 Unicode 码点）、提示词（最多 4000 个 UTF-16 单元）、`base`（`default/crisp/warm/playful`）及 `emoji/length/progress`（`less/default/more`）。全默认时不传对象。 |
| `memories` | 最多 500 条生效中的 `fact/preference/procedure`，正文最多 500 个码点，包含置顶和时间，不传来源原话或检索词。 |
| `projects` | 最多 500 个分组，名称最多 80 个 UTF-16 单元。Android 为外来项目分配独立本机 ID，不能用远端 ID 关联本机目录和凭据。 |
| `tasks` | 最多 50 条，保留顺序。标题和正文分别最多 500、8000 个码点，`fillIn` 必须是布尔值。 |
| `skills` | 最多 256 份，单份 Markdown 最多 256 KiB，正文非空。ID 为小写字母或数字组成的短横线分词，必须与 `---` 头部的 `name` 一致。仅共享文本和启用状态，不继承本机执行信任。 |
| `threads` | 最多 4096 条。ID 为 `chat-history` 的 32 位小写十六进制 ID。只传置顶、归档或分配项目的记录，项目必须存在于本次文档中。先到的标记不得因正文尚未下载而被删除。 |

访客资料、未选择上传的旧会话、个人模型与 MCP 配置和密钥、代理、定时计划、设备权限、沙箱文件、技能脚本与资源都不在此协议内。客户端过滤可识别的敏感记忆；不要把凭据写在任务、技能或人格等自由文本中，模式校验不能识别所有秘密。两端本机 ZIP 各自恢复，不用于跨端同步。

## 合并与验收

客户端先 GET，再按稳定 ID 对上次确认值、本机值、服务端值做三方合并。单方改动保留；双方修改同一条时保留服务端已接受的版本；删除优先于并发修改。删除项目时解除相关对话的项目引用。结果与服务端相同时不 POST。遇到冲突用返回快照重新合并，每轮至多尝试三次。请求期间产生的本机修改保留到下一轮。不能把过期会话的结果应用到新账号。

从仓库根目录执行：

```sh
python3 -B -m unittest discover -s tools/mobile_workspace -v
HIYOUNG_CROSS_PLATFORM=1 PYTHONDONTWRITEBYTECODE=1 ./ios/Testing/test-simulator.sh
```

第二条需要 Xcode、iPhone 模拟器、Android 构建环境和已缓存的离线 Gradle 依赖。它启动仅监听 `127.0.0.1` 的临时服务，先用 Android JVM 的实际存储和网络客户端写入，再让 iOS 模拟器读取、修改、换号检查隔离，最后由新的 Android 存储读回。重复刷新不应增加版本。测试服务使用合成账号，不能用作生产认证。

上线前在受控测试环境复验真实会话续期、跨租户隔离、两端离线冲突、退出重登及移除云端会话；确认网关不缓存响应、不重写 `conflict`，最后再启用生产路由。
