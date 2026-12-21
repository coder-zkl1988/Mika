# 新氧豌豆对话功能卡片

卡片在用户需要查看状态、作出选择或处理异常时出现。任务名称和当前结果优先显示，次要说明使用较小字号。深色模式跟随应用配色。

## 视觉与操作

| 元素 | 当前实现 |
| --- | --- |
| 外层 | 20 pt / dp 圆角、细边框，正文两侧留白 16 pt / dp。卡片里的文件和提示用浅底分组，避免重复边框。 |
| 蓝色 | 时间、选中项、运行中、可操作入口。选择控件还显示选中标记。 |
| 绿色 | 已完成、发送成功。 |
| 琥珀色 | 失败、待确认、需要处理。配有状态文字与图标。 |
| 主操作 | 每张卡最多一个高对比度实心按钮。用户选好选项后才允许提交。 |
| 辅助操作 | 计划和任务的次要入口可在更多菜单中查看。取消计划仍需二次确认。 |
| 结果 | 执行和投递分别显示。结果较长时可以展开，附件单独打开或下载。补发只处理已有结果。 |

## 代码入口

- iOS 的 [FunctionalCard.swift](../ios/HiYoung/Views/FunctionalCard.swift) 和 Android 的 [FunctionalCard.kt](../app/src/main/java/com/wangzan101/mika/chat/ui/FunctionalCard.kt) 提供表面、状态、选项和操作组件。
- 两端的 MobileCardView 展示模型生成的选择、确认、进度、数据和文件卡片。交互只产生普通回复，文件使用消息实际携带的附件。
- 两端的 TaskDialogue 只接收企业认证接口的卡片。操作绑定当前账号及会话，展示层不从任务名、正文、文件名或图标推导授权，也不把操作令牌写入聊天记录。
- 设备确认沿用原有的目标设备、解锁和有效期检查。设备名称较长时允许换行。

## 回归入口

Android 覆盖 FeishuEntryTest、MobileCardDeviceTest、ChatCardsTest、DeviceScreenTest 和 ChatAttachmentsTest 的文件与菜单用例。iOS 通过 HiYoungUITests.testEnterpriseConversationAndDownload 检查任务菜单、时间选择、计划确认、交付异常、仅补发、结果展开和继续聊天。
