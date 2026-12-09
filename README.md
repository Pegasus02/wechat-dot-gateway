# 微信 ↔ ChatGPT Dot 网关（macOS 面板）

这是一个面向微信与 ChatGPT Dot 直连的非官方 macOS 网关面板。它在菜单栏管理本地网关进程，让微信消息能由配置好的后端转到同一个 ChatGPT Dot，而不是另起一个聊天机器人。关窗口不会断线；从菜单栏选择「停止网关」或「退出并断开」才会停止。它不是系统后台守护进程：退出 App、注销或关机后不再运行。锁屏时不受窗口状态影响，但系统休眠或网络断开仍会中断网关。

![网关面板的离线界面预览](docs/panel.png)

## 三步开始

1. 启动 App，点击「导入配置…」，选择你信任的网关配置，或选仓库的 `examples/worker.json` 做离线演示。导入只检查并保存，不执行。
2. 点击「启动」，看面板上两项独立状态：「进程运行中」仅代表本机程序已启动；「最近投递」来自后端，不代表对方已读。没有报告时不猜测微信是否在线。
3. 关闭窗口继续运行；从菜单栏重新打开面板或停止网关。手动停止不会自动重启，意外退出才会按 2–60 秒退避重试。

## 编译和验证

需要 macOS、Python 3（仅测试和可选回执组件使用）和 Xcode Command Line Tools（`xcode-select --install`）。运行 `./scripts/build.sh`，生成 `build/微信 Dot 网关.app`。运行 `./scripts/test.sh`，用独立临时目录验证设置和进程启停，以及关闭窗口后子进程仍运行。构建使用本地临时签名，不是公证分发包。测试覆盖无效配置、异常退出和有上限的重试、异步停止、重复启动、只读取有大小上限的普通文件及诊断文本。运行 `./scripts/preview.sh` 可在隔离目录生成界面示例。

已经在运行网关？可先试 [不重启的离线演示](docs/offline-demo.md)，或用面板、菜单栏上的「网关自查…」检查本机状态。

## 后端

[无网络依赖的回执轮询组件](backend/README.md)只负责在限定时间内查询回执，不会提交或重发消息。它不是完整的微信或 ChatGPT Dot 后端。 私有部署可参考[显式发送附件的约定](docs/explicit-attachments.md)；公开版并不代为发送附件。

公开版包含面板、图标和本地进程接口，不包含个人微信会话、私有 Sites 服务、ChatGPT 登录态或现有私有消息桥。只打开此 App 不会自动接通微信。你可以配置自己已经部署并有权使用的网关进程；仓库提供无网络的演示配置。首次体验：
```sh
umask 077
mkdir -p "$HOME/Library/Application Support/WeChatGatewayPanel"
cp -n examples/worker.json "$HOME/Library/Application Support/WeChatGatewayPanel/worker.json"
open "build/微信 Dot 网关.app"
```
示例只启动 `/bin/sleep 60`，不会联网。换成自己的网关时，在本机 `worker.json` 中把 `executable` 设为可执行文件的绝对路径，`arguments` 是参数数组，可选 `working_directory` 和 `environment`。启动不经过 shell，也不会解析 ~。请把配置保存在本机，不要把密钥写入本仓库。受控程序可从 `ZICHAO_PANEL_PARENT_PID` 感知宿主退出，自行处理强制退出后的清理。面板不需要填写微信或 ChatGPT 密码。

网关必须以前台子进程运行（不要自行 daemonize）；收到 SIGTERM 时应退出并清理其子进程。只有信任的本地程序可放入启动配置；菜单栏显示的是子进程状态，不代表微信或其他外部服务已经连通。

## 本地后端约定

面板通过 `NSTask` 启动子进程，不经过 shell。只继承 HOME、PATH、TMPDIR、用户名和语言环境，其他环境变量需在本机配置中显式指定。它给子进程提供 `DOT_GATEWAY_STATE_DIR`（本机状态目录）和 `ZICHAO_PANEL_PARENT_PID`（兼容旧适配器的宿主 PID）。菜单栏只显示进程状态；并未查询 WeChat 服务器。公开仓库不提供用户身份认证、微信消息协议或私有 Sites 后端。

- 配置：`worker.json` 上限 64 KiB，参数最多 128 项。可执行文件和工作目录必须是存在的绝对路径；不接受命名管道或符号链接作为配置文件。
- 偏好：可选读取 `$DOT_GATEWAY_STATE_DIR/panel-settings.json` 中的 `reply_style`（normal/concise/detailed）及 `progress_notice`。不支持的后端可忽略。
- 最近投递：可选原子写入 `$DOT_GATEWAY_STATE_DIR/wechat-daily-result.json`，如 `{"state":"sent","checkedAt":"2026-01-01T14:30:00Z"}`。只显示已知状态，忽略消息内容；不要把正文、账号或凭据写进状态文件。`receipt_read_unavailable` 是暂时读不到 Dot 回复，`submit_outcome_unknown` 是请求是否已提交未知，`timeout` 是等 Dot 超时，`wechat_outcome_unknown` 是微信投递结果不确定；不要因结果未知而重发。
- 进程生命周期：短时间连续异常退出按 2/4/8/16/32/60 秒退避；稳定运行两分钟后重置。用户停止时异步发 SIGTERM，仅在该受管进程三秒内未退出时升级为 SIGKILL。子进程如果再创建子进程，应自行清理它们。当前 App 不提供登录自启。

## 隐私

不要提交本机配置、消息、凭据、登录状态、日志或任何带真实标识符的数据。公开仓库不参与本机发布和更新，不会自动向使用者下发程序。
