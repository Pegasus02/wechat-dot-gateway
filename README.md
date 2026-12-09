# 自嘲熊微信网关面板

一个原生 macOS 菜单栏 App，用来管理作为本地子进程运行的网关。关窗口不会断线；从菜单栏选择「停止网关」或「退出并断开」才会停止。它不是系统后台守护进程：退出 App、注销或关机后不再运行。锁屏时不受窗口状态影响，但系统休眠或网络断开仍会中断网关。

## 编译和验证

需要 macOS 和 Xcode Command Line Tools（`xcode-select --install`）。运行 `./scripts/build.sh`，生成 `build/自嘲熊微信网关.app`。运行 `./scripts/test.sh`，用独立临时目录验证设置和进程启停，以及关闭窗口后子进程仍运行。构建使用本地临时签名，不是公证分发包。

## 后端

公开版包含面板、图标和本地进程接口，不包含个人微信会话、私有 Sites 服务、ChatGPT 登录态或现有私有消息桥。只打开此 App 不会自动接通微信。你可以配置自己已经部署并有权使用的网关进程；仓库提供无网络的演示配置。首次体验：
```sh
umask 077
mkdir -p "$HOME/Library/Application Support/WeChatGatewayPanel"
cp -n examples/worker.json "$HOME/Library/Application Support/WeChatGatewayPanel/worker.json"
open "build/自嘲熊微信网关.app"
```
示例只启动 `/bin/sleep 60`，不会联网。换成自己的网关时，在本机 `worker.json` 中把 `executable` 设为可执行文件的绝对路径，`arguments` 是参数数组，可选 `working_directory` 和 `environment`。启动不经过 shell，也不会解析 ~。请把配置保存在本机，不要把密钥写入本仓库。受控程序可从 `ZICHAO_PANEL_PARENT_PID` 感知宿主退出，自行处理强制退出后的清理。面板不需要填写微信或 ChatGPT 密码。

网关必须以前台子进程运行（不要自行 daemonize）；收到 SIGTERM 时应退出并清理其子进程。只有信任的本地程序可放入启动配置；菜单栏显示的是子进程状态，不代表微信或其他外部服务已经连通。

## 隐私

不要提交本机配置、消息、凭据、登录状态、日志或任何带真实标识符的数据。公开仓库不参与本机发布和更新，不会自动向使用者下发程序。
