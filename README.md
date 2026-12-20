# Dreamtide (SillyTavern APP · Long-Context Fork)

[![CI](https://github.com/yanamiasuka1017-emmett/Dreamtide/actions/workflows/ci.yml/badge.svg)](https://github.com/yanamiasuka1017-emmett/Dreamtide/actions/workflows/ci.yml)
[![MIT](https://img.shields.io/badge/license-MIT-252528)](LICENSE)

> 本项目基于原作者 **DearLicy** 的开源项目 [DearLicy/SillyTavern](https://github.com/DearLicy/SillyTavern)（MIT 许可）进行底座架构升级，完整保留原有的本地优先、极简界面、系统密钥存储与 SillyTavern V2/V3 角色卡兼容性。

面向 Android 和 iOS 的独立角色聊天客户端。把自己的角色卡、世界书和模型带到手机上，无需搭建服务器或注册应用账号。界面使用 Flutter 和 Forui，直接调用系统文件选择器、相册、分享面板与安全存储。

## 本分支差异化与底座升级

相比上游基础版本，本分支重点面向**超长上下文对话、Prompt Cache 成本优化与可观测性**做了以下工程改造：

| 升级模块 | 具体能力 |
| :--- | :--- |
| **4 层超长上下文与 KV-Cache 架构** | 默认上下文窗口提升至 **32,768 tokens**（设置页支持 `1024–131072` 自由调节，并自动预留输出预算）。提示词按「顶部静态缓存区 → 半静态记忆（固定记忆/摘要）→ 批量阶梯长历史 → 尾部动态区」严格分层；每轮变化的关键词触发世界书下沉至尾部，避免击穿前段长历史前缀缓存。 |
| **批量阶梯截断（Hysteresis Trim）** | 会话持久化维护 `windowStart` 指针：未超上下文上限时不移动历史起点；触顶时一次性推进至约 **72% 低水位**，避免传统滑动窗口每轮裁掉 1 条导致整段历史缓存反复失效。 |
| **多协议 Prefix Completion 兼容** | 支持「预填重生成」与可选的「异常回复自动重试」：自动适配硅基流动（SiliconFlow）顶层 `prefix` 字段、OpenAI/DeepSeek 消息级 `prefix: true`，Anthropic 协议自动剥离不支持键；内置防重复硬拼接检测，并在上游返回 HTTP 400/422 时自动静默降级为普通生成。 |
| **流式容错与上下文连贯性** | 优化连接（35s）与流空闲（45s）超时，支持标准多行 SSE `data:` 聚合与流中断检测；发送前自动合并因上次失败/超时产生的相邻连续 `user` 消息，保持稳定的角色交替。 |
| **实时请求监控面板** | 聊天页右上角新增监控入口，记录最近 **25 次请求**的模式标签、HTTP 状态码、**TTFT 首字延迟**、总耗时、精确 Token 用量（硅基流动自动开启 `stream_options.include_usage`）、上游原始错误文本及一键复制格式化 Raw Payload JSON（不包含 API Key）。 |
| **叙事协议与模板自由自定义** | 在「设置 → 生成设置」中可直接自定义顶部基础协议、尾部叙事锚点与开头预填模板（支持 `{{char}}` / `{{user}}`），留空即使用内置精简版，支持一键恢复默认。 |

<p>
  <img src="docs/images/light-empty.png" width="23%" alt="首次进入空角色库">
  <img src="docs/images/light-shelf.png" width="23%" alt="置顶与最近聊天">
  <img src="docs/images/dark-chat.png" width="23%" alt="深色模式与候选回复">
  <img src="docs/images/dark-settings.png" width="23%" alt="连接与创作工具">
</p>

图中人物和消息仅用于展示。首次使用时角色库和会话均为空。

## 获取移动版

[GitHub Actions 测试包](https://github.com/yanamiasuka1017-emmett/Dreamtide/actions/workflows/ci.yml) · [上游原仓库](https://github.com/DearLicy/SillyTavern)

主分支为 **3.0**。在 Actions 选择对应提交中通过的 CI，展开 Artifacts 下载并解压。Release 页面可能仍显示较早版本，请核对版本号。

- **Android**　下载 `android-release`。多数手机选择 `app-arm64-v8a-release.apk`，另有 armeabi-v7a 和 x86_64。当前测试包使用构建机的调试签名，跨构建可能无法覆盖安装。
- **iOS**　下载 `ios-unsigned` 中的 `SillyTavern-unsigned.ipa`，使用自己的证书和描述文件签名后安装。未签名的 IPA 无法直接安装。

**升级前请先导出重要资料。** 3.0 使用独立数据库，不会读取旧版数据库、备份或密钥。卸载可能删除本机数据。角色卡和聊天记录需要分别导出。

## 第一次聊天

1. 选择「创建角色」，填入名字，按需补充性格和第一句对白。已有角色卡可以选择「导入角色卡」，从文件选择原始 PNG 或 JSON。
2. 第一次发送时选择服务商。默认使用 DeepSeek 官方接口，也可以填写 OpenAI 兼容地址或选择 Anthropic。粘贴自己的 API Key，点「获取模型」，选好后保存。服务商需支持模型列表接口。
3. 在回复上左右滑动切换候选。滑到最后一条回复的末尾，可以再生成一个版本。长按消息可以编辑、复制、删除、固定记忆或从此处创建分支。
4. 在聊天右上角打开设置，切换身份、编辑作者注记、导出记录或重新开始。「清空本次聊天」保留角色、其他会话与分支，清除本次记录、草稿、记忆与作者注记。

## 和 SillyTavern 交换资料

本项目独立实现了 [SillyTavern](https://github.com/SillyTavern/SillyTavern) 的部分文件格式与聊天方式，未获上游官方授权或背书。手机直接连接模型，暂不与桌面端同步。

| 功能 | 当前支持范围 |
| --- | --- |
| 角色卡 | 导入 JSON 和原始 PNG 的 chara、ccv3 数据。编辑角色、开场白、对话示例、提示词和标签。导出 JSON，带头像可导出 PNG |
| 会话 | 导入单聊 JSONL，保留已选候选。单聊和群聊均可导出文本 JSONL。支持搜索、置顶、草稿、续写、重试、停止和分支 |
| 世界书 | 导入 JSON，编辑、停用和删除条目。按最近 6 条消息匹配关键词或常驻条目，最多加入 32 条。角色卡内嵌条目只用于该角色 |
| 身份与群聊 | 为新会话选择默认身份，已有会话可独立切换。选择两名以上角色发起群聊，可点名、指定发言者或暂停成员发言 |
| 写作工具 | 快捷回复填入草稿。系统提示词、温度、输出长度可调。支持 `{{char}}` 和 `{{user}}`。括号动作单独排版，正文支持 Markdown |
| 记忆 | 每次请求只使用已选回复，按上下文窗口上限（默认 32,768 tokens）与批量阶梯截断带入未摘要历史。可写固定记忆、作者注记和前文摘要。自动摘要按会话单独开启 |

不会执行角色卡内脚本，不支持直接安装桌面扩展。使用图片软件压缩或转发 PNG 可能会丢失卡片数据，请分享原始文件。

## 隐私与费用

- 仅供已年满 18 岁且达到当地法定成年年龄的用户使用。导入后请检查角色卡中的提示词和世界书。
- 角色、头像、会话和设置保存在本机 SQLite 中，数据库未额外加密。密钥单独存入系统安全存储，与接口和协议绑定。导出的文件为明文，分享前请检查内容。
- 生成时会把相关设定、命中的世界书、记忆与聊天上下文发送给所选服务商。服务商按其规则处理请求和计费。流式接口没有给出正文时会再尝试一次非流式请求。
- 自动摘要默认关闭。开启后保留最近 6 条原文，每积累至少 6 条更早的消息，会向同一模型额外请求一次摘要。用户可查看、修改或清空摘要。

## 开发

[贡献说明](CONTRIBUTING.md) · [第三方组件](THIRD_PARTY_NOTICES.md) · [MIT 许可](LICENSE)

`lib/core` 负责数据、模型协议和上下文，`lib/mobile` 负责手机界面，`lib/platform` 对接 SQLite 和系统密钥存储。打包统一交给 GitHub Actions，仅产出 Android 和 iOS 客户端。
