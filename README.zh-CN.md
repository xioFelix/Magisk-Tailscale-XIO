# Tailscale XIO

[English](README.md) · **简体中文**

在已 root 的 Android 手机上运行 [Tailscale](https://tailscale.com)。这是一个 Magisk / KernelSU / APatch 模块，自动跟随 Tailscale 官方 stable 版本更新，并带一个图形界面。

**非官方模块，与 Tailscale Inc. 无关。** Tailscale 是 Tailscale Inc. 的商标。模块内的 `tailscale` / `tailscaled` 是官方发布的静态二进制，构建时会校验官方提供的 SHA-256。

## 功能

- **不占 VPN 位**：默认以 userspace 模式运行 `tailscaled`，不改路由表，可以和 sing-box 等 VPN App 同时使用。其他设备照常能通过 100.x 地址访问这台手机上的服务。
- **守护进程**：`tailscaled` 崩溃后自动重启（指数退避）。在 root 管理器里停用模块会立即停止服务，重新启用后自动恢复，不需要重启手机。
- **自动跟随官方版本**：GitHub Actions 每 6 小时检查一次官方 stable 版本。有新版本时，CI 会自动打包、发布 Release、更新 `update.json`，root 管理器随后就会提示模块更新。
- **快速更新**：在手机上直接替换 Tailscale 二进制并重启服务，不用重启手机。新版本启动失败会自动回滚。
- **图形界面（WebUI）**：显示状态、IP 和设备列表，支持登录（链接或 Auth Key）、出口节点、子网路由、本地代理、模块设置、查看日志、检查更新。日志按严重程度着色，可以只看错误或只看警告。
- **命令行**：`tsctl`，图形界面能做的事情都能用它完成。
- **从 magisk-tailscaled 迁移**：安装先暂存状态，旧模块继续运行。确认切换后，可以用迁移命令恢复旧模块的开机行为。
- **状态显示**：root 管理器的模块描述里会显示实时状态，例如「✅ 已连接 · 100.x.x.x · Tailscale 1.106.4」。
- **设备名**：Android 内核的主机名是 `localhost`。模块让 tailscaled 在独立的 UTS 命名空间里使用「厂商-型号」作为主机名，和旧模块的上报方式一致，所以迁移后机器名和 MagicDNS 名称保持不变。系统其他部分不受影响。

## 安装

1. 从 [Releases](../../releases/latest) 下载 `tailscale_xio-v*.zip`。
2. 在 Magisk / KernelSU / APatch 里安装 zip，然后重启手机。
3. 全新安装时，打开图形界面登录，或者运行 `su -c 'tsctl login'`。已有 magisk-tailscaled 的设备按下面的迁移步骤操作。

目前发布 arm64 和 32 位 arm 版本。需要 x64 或 x86 版本的话，可以在仓库变量 `BUILD_ARCHES` 里加上对应架构，例如 `arm64,arm,x64`。

### 从 magisk-tailscaled 迁移

1. 在独立位置保存旧模块的完整安装包、`/data/adb/tailscale/tailscaled.state`、`/data/adb/tailscale/settings.sh` 和旧开机脚本（如存在）。状态文件含私钥。记下原节点的地址、MagicDNS 名称和正在使用的私有子网。
2. 安装 XIO 并重启。旧模块继续提供服务，XIO 显示「等待迁移」。此时先为切换后的手机 App 准备所需的代理分流。
3. 准备切换时在手机终端执行下列命令，然后重启。XIO 会先核对状态副本，再停用旧模块的开机路径，同时保留旧模块。

```sh
su -c '/system/bin/sh /data/adb/modules/tailscale_xio/scripts/tsctl migrate prepare'
```

4. 检查 `tsctl status` 为 `Running`，核对节点地址、名称和实际服务端口，再验证手机 App 所需的每条子网。验收后可在 root 管理器中移除旧模块。
5. 如果需要回到旧模块，在旧模块仍保留时执行下列命令并重启。该命令恢复旧开机脚本，并让 XIO 回到等待迁移状态。旧模块已移除时，请用旧安装包和独立备份恢复。

```sh
su -c '/system/bin/sh /data/adb/modules/tailscale_xio/scripts/tsctl migrate restore'
```

旧模块的内核 TUN 路由不会随节点状态复制。迁移后访问接受的子网时，保持「接受子网路由」开启，并把对应的网段加入本地代理分流。

## 图形界面

- **KernelSU / APatch**：在模块列表里点本模块的 WebUI。
- **Magisk**：安装 WebUI 宿主后，从宿主的模块列表打开本模块，也可以点 Magisk 模块卡片的「操作」。 [WebUI X](https://github.com/MMRLApp/WebUI-X-Portable/releases) · [KsuWebUIStandalone](https://github.com/5ec1cff/KsuWebUIStandalone/releases)

## 命令行

```sh
su -c tsctl status          # 状态
su -c tsctl login           # 打印登录链接
su -c tsctl restart         # 重启 tailscaled（修改设置后使用）
su -c tsctl config set TS_SOCKS5 1
su -c tsctl update check    # 检查官方新版本
su -c tsctl update apply    # 快速更新（不重启手机）
su -c tsctl update status   # 查看后台快速更新的进度
su -c tsctl rollback        # 恢复更新前的二进制
su -c tsctl logs tailscaled 200
su -c tsctl doctor          # 诊断信息，报告问题时附上
su -c tailscale status      # 已指向本模块守护进程的官方 CLI
```

如果 `/system/bin` 没有被挂载（例如 KernelSU 没装 metamodule），把上面的 `tsctl` 换成 `/data/adb/modules/tailscale_xio/scripts/tsctl` 即可。

## 设置

设置文件在 `/data/adb/tailscale_xio/config/settings.conf`，也可以在图形界面里修改。以 `TS_` 开头的设置要在 `tsctl restart` 之后生效。

| 设置 | 默认值 | 说明 |
| --- | --- | --- |
| `TS_TUN` | `userspace-networking` | 填 `tailscale0` 是内核 TUN 模式。官方二进制在 Android 上通常用不了这个模式，只用于调试 |
| `TS_PORT` | `41641` | WireGuard 使用的 UDP 端口，`0` 表示随机 |
| `TS_SOCKS5` / `TS_SOCKS5_ADDR` | `0` / `127.0.0.1:1055` | 本地 SOCKS5 代理 |
| `TS_HTTP_PROXY` / `TS_HTTP_PROXY_ADDR` | `0` / `127.0.0.1:1056` | 本地 HTTP 代理 |
| `TS_NO_LOGS` | `1` | 不向 Tailscale 上传日志（`--no-logs-no-support`） |
| `TS_VERBOSE` | `0` | 日志详细程度 |
| `TS_EXTRA_ARGS` | 空 | 额外传给 tailscaled 的参数（高级用法） |
| `UPDATE_TRACK` | `stable` | 快速更新使用的渠道：`stable` 或 `unstable` |
| `STATUS_IN_DESCRIPTION` | `1` | 在模块描述里显示运行状态 |
| `KEEP_DATA_ON_UNINSTALL` | `1` | 卸载模块时保留登录状态 |
| `LOG_MAX_KB` | `1024` | 日志文件超过这个大小（KB）后轮转 |

### 让手机上的 App 访问 tailnet

在 userspace 模式下，其他设备可以访问这台手机，但手机上的 App 默认访问不到 tailnet。解决办法是打开本地 SOCKS5 代理，再让 sing-box 把 tailnet 的流量转发给它：

```json
{
  "outbounds": [
    { "type": "socks", "tag": "tailnet", "server": "127.0.0.1", "server_port": 1055, "version": "5" }
  ],
  "route": {
    "rules": [
      { "ip_cidr": ["100.64.0.0/10", "fd7a:115c:a1e0::/48"], "action": "route", "outbound": "tailnet" }
    ]
  }
}
```

MagicDNS 名称（`*.ts.net`）只有在 sing-box 能拿到域名时（开启嗅探或使用 FakeIP）才能按域名分流到这个出站；直接用 100.x 地址最省事。代理只监听本机，但手机上的任何 App 都能使用它，这也是它默认关闭的原因。

## 更新机制

- **正常路径**：CI 构建 → GitHub Release → `update.json` → root 管理器提示更新 → 安装后重启手机。CI 下载官方 tarball 时会校验 TLS 证书和 SHA-256，这是最可靠的更新渠道。
- **快速更新**：需要 Android 的 `/system/bin/curl` 和可验证的 HTTPS 连接。模块验证官方 tarball 的 SHA-256，保存当前二进制和状态，再更换版本。原本在线的节点必须恢复 `Running`。更新中断或恢复失败时，请运行 `tsctl rollback`。系统 curl 不可用时，通过 root 管理器安装 Release ZIP。
  WebUI 通过后台进程完成更新。重新打开页面可以继续查看进度。下载时显示已下载大小、用时和重试次数。服务器提供完整大小时还会显示百分比，续传时按整个文件计算。校验、备份和重启分别显示当前阶段。
  失败时可在弹窗查看原因，点「查看日志」直达 `tsctl` 日志。版本卡片会保留上次后台任务的失败信息。触感反馈取决于 WebUI 宿主是否支持振动，可在设置里关闭。系统开启减少动态效果时，页面会停用动效和触感反馈。
- 版本号格式是 `v<Tailscale 版本>-r<模块修订号>`。`versionCode` 用 `YYYYMMDDNN`，保证始终递增。

## 文件位置

| 路径 | 内容 |
| --- | --- |
| `/data/adb/modules/tailscale_xio/` | 模块本体：二进制、脚本、WebUI |
| `/data/adb/tailscale_xio/state/` | 节点登录状态（含私钥，权限 0700） |
| `/data/adb/tailscale_xio/config/settings.conf` | 设置 |
| `/data/adb/tailscale_xio/logs/` | `tailscaled.log`、`tsctl.log` |
| `/data/adb/tailscale_xio/backup/` | 快速更新前的二进制和状态快照 |
| `/data/adb/tailscale_xio/migration/` | 从旧模块迁移时留下的副本 |

数据目录和模块目录是分开的，所以更新或重装模块不会影响登录状态。

## 发布你自己的副本（Fork）

1. Fork 本仓库，或者把代码推送到你自己的仓库。
2. 打开 **Settings → Actions → General → Workflow permissions**，选择 **Read and write permissions**。
3. 在 **Actions → Release → Run workflow** 手动运行一次，得到第一个版本。之后定时任务会自动跟随官方版本发布。
4. 可选的仓库变量（**Settings → Secrets and variables → Actions → Variables**）：
   - `UPDATE_JSON_URL`：`update.json` 的地址，比如国内可访问的镜像。会写进 `module.prop` 的 `updateJson`。
   - `ZIP_URL_PREFIX`：zip 下载地址的前缀（镜像），会写进 `update.json` 的 `zipUrl`。
   - `BUILD_ARCHES`：要构建的架构，默认 `arm64`，可选 `arm64,arm,x64,x86`。

需要发布不涉及 Tailscale 版本变化的模块改动时，先在 `CHANGELOG.md` 的 `## Unreleased` 下面写更新说明，再勾选 **force** 运行 Release。

Release 失败时会自动开一个标题为 `Release workflow is failing` 的 issue，后续每次失败追加评论，恢复正常后自动关闭。定时任务失败不会有人盯着 Actions 页面，这条 issue 就是唯一能主动通知到你的信号——模块会静默地停止跟随上游版本。

## 开发

```sh
tools/test/run-tests.sh            # shellcheck，加上在 busybox ash 下对 tsctl、安装和卸载脚本的功能测试（使用 mock 二进制）
python3 tools/test/webui_e2e.py    # 用 Playwright 对 WebUI 做端到端测试，同时生成截图
tools/build.sh --arch arm64        # 用最新 stable 版本打包到 dist/
```

在桌面浏览器里直接打开 `module/webroot/index.html`，会以预览模式显示示例数据，方便调整界面。

## 已知限制

- 内核 TUN 模式（`TS_TUN="tailscale0"`）用官方 Linux 二进制在 Android 上通常无法工作：tailscaled 的数据包标记（fwmark）和策略路由规则会和 Android 的 netd 冲突。旧模块 magisk-tailscaled 的 v2 版本用的是打过 Android 补丁的自编译版本，所以能用 TUN 模式。本模块只使用未修改的官方二进制，因此固定使用 userspace 模式；手机上的 App 需要访问 tailnet 时，请使用本地代理。
- userspace 模式下，出口节点和子网路由只对经过本地代理的流量生效。
- MagicDNS 不会接管系统 DNS，原因同上。
- 官方 Linux 版 tailscaled 使用 Go 内置的 DNS 解析，而 Android 上没有 `/etc/resolv.conf`。连接控制服务器不受影响，因为 tailscaled 自带兜底解析；但通过本地代理访问 tailnet 以外的域名时，可能解析失败。

## 许可证

[BSD 3-Clause](LICENSE)。打包进模块的 Tailscale 二进制同样使用 BSD 3-Clause 许可，许可证文本位于 zip 内的 `licenses/tailscale-LICENSE`。
