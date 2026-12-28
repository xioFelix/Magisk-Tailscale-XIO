# Tailscale XIO

[English](README.md) · **简体中文**

[界面预览](#界面预览) · [安装](#安装) · [更新下载与代理](#更新下载与代理) · [故障排查](#故障排查) · [隐私与诊断](#隐私与诊断) · [开发](#开发)

在已 root 的 Android 手机上运行 [Tailscale](https://tailscale.com)。这是一个 Magisk / KernelSU / APatch 模块，自动跟随 Tailscale 官方 stable 版本更新，并带一个图形界面。

**非官方模块，与 Tailscale Inc. 无关。** Tailscale 是 Tailscale Inc. 的商标。模块内的 `tailscale` / `tailscaled` 是官方发布的静态二进制，构建时会校验官方提供的 SHA-256。

## 界面预览

在[图形界面](#图形界面)的「概览」中查看连接状态和当前版本。动图演示了确认更新、查看下载进度、重启服务到更新完成的过程。下载失败时，打开[更新下载](#更新下载与代理)，点「测试代理」查看原因和排查建议。

<p align="center">
  <a href="docs/images/overview-zh.png"><img src="docs/images/overview-zh.png" width="264" alt="已连接设备的运行状态、当前版本和回滚入口"></a>
  <a href="docs/images/quick-update-zh.gif"><img src="docs/images/quick-update-zh.gif" width="264" alt="深色模式下的快速更新动图，展示确认、下载进度、服务重启和完成提示"></a>
  <a href="docs/images/proxy-zh.png"><img src="docs/images/proxy-zh.png" width="264" alt="官方备用镜像和代理连接失败提示，建议检查地址、端口及代理服务"></a>
</p>

<details>
<summary>查看测试版中的设备筛选、日志搜索和诊断摘要</summary>

<p align="center">
  <a href="docs/images/devices-zh.png"><img src="docs/images/devices-zh.png" width="252" alt="筛选可作出口节点的设备，展开查看 IPv4、IPv6 和 MagicDNS 名称"></a>
  <a href="docs/images/logs-zh.png"><img src="docs/images/logs-zh.png" width="252" alt="深色模式下按 DNS 关键词搜索日志并统计警告和错误"></a>
  <a href="docs/images/summary-zh.png"><img src="docs/images/summary-zh.png" width="252" alt="复制前预览不含原始日志、地址和账号的诊断摘要"></a>
</p>
</details>

截图和动图均使用演示数据，设备名、账号、IP 地址、MagicDNS 名称和代理地址均已打码。

## 功能

- **不占 VPN 位**：默认以 userspace 模式运行 `tailscaled`，不改路由表，可以和 sing-box 等 VPN App 同时使用。其他设备照常能通过 100.x 地址访问这台手机上的服务。
- **守护进程**：`tailscaled` 崩溃后自动重启（指数退避）。在 root 管理器里停用模块会立即停止服务，重新启用后自动恢复，不需要重启手机。
- **自动跟随官方版本** · GitHub Actions 以每 6 小时检查一次 Tailscale 稳定版为目标。有新版本时会自动打包、发布 Release 并更新 `update.json`，随后 root 管理器会提示模块更新。
- **快速更新**：在手机上直接替换 Tailscale 二进制并重启服务，不用重启手机。新版本启动失败会自动回滚。
- **图形界面（WebUI）**：显示状态、IP 和设备列表，支持登录（链接或 Auth Key）、出口节点、子网路由、本地代理、模块设置、查看日志、检查更新。日志按严重程度着色，可以只看错误或只看警告。
- **命令行**：`tsctl`，图形界面能做的事情都能用它完成。
- **从 magisk-tailscaled 迁移**：安装先暂存状态，旧模块继续运行。确认切换后，可以用迁移命令恢复旧模块的开机行为。
- **状态显示**：root 管理器的模块描述里会显示实时状态，例如「✅ 已连接 · 100.x.x.x · Tailscale 1.106.4」。
- **设备名**：Android 内核的主机名是 `localhost`。模块让 tailscaled 在独立的 UTS 命名空间里使用「厂商-型号」作为主机名，和旧模块的上报方式一致，所以迁移后机器名和 MagicDNS 名称保持不变。系统其他部分不受影响。

## 安装

需要已获取 root 权限的 Android 设备，以及 Magisk、KernelSU 或 APatch。安装前请核对 CPU 架构。已有旧模块时先阅读迁移说明。若需要核对安装包，下载同一 Release 下的 ZIP 和 `.sha256` 文件，在两者所在目录运行 `sha256sum -c 文件名.zip.sha256`。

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

| 页面 | 常用操作 |
| --- | --- |
| 概览 | 查看本次启动所用的模式、代理地址和运行时间。点「其他设备」进入列表。读取失败时会标记旧数据并暂停修改，可点「重试」重新读取 |
| 设备 | 按在线、离线或出口节点筛选其他设备，也可以搜索设备名、IP、系统或 MagicDNS。点设备名展开详情，点地址复制 IPv4、IPv6 或完整域名 |
| 设置 | 文本框需要单独保存，切换标签页会保留当前页面的草稿。点「放弃草稿」可还原未保存的输入。开关和下拉选项会直接提交。离开概览时会清空未提交的 Auth Key |
| 日志 | 每次读取所选来源最近 600 行。关键词和级别可以组合筛选。复制保留匹配记录的原始时间和多行内容。确认清空会同时删除两个来源、上一轮日志和登录输出，不受筛选限制 |

## 命令行

```sh
su -c 'tsctl status'                 # 状态
su -c 'tsctl login'                  # 打印登录链接
su -c 'tsctl restart'                # 重启 tailscaled（修改设置后使用）
su -c 'tsctl config set TS_SOCKS5 1'
su -c 'tsctl update check'           # 检查官方新版本
su -c 'tsctl update apply'           # 快速更新（不重启手机）
su -c 'tsctl update status'          # 查看后台快速更新的进度
su -c 'tsctl rollback'               # 恢复更新前的二进制
su -c 'tsctl logs tailscaled 200'
su -c 'tsctl doctor --summary'       # 预览适合反馈的诊断摘要
su -c 'tsctl doctor'                 # 仅在本机查看，分享前先脱敏
su -c 'tailscale status'             # 已指向本模块守护进程的官方 CLI
```

如果 `/system/bin` 没有被挂载（例如 KernelSU 没装 metamodule），把上面的 `tsctl` 换成 `/data/adb/modules/tailscale_xio/scripts/tsctl` 即可。

## 设置

设置文件在 `/data/adb/tailscale_xio/config/settings.conf`，也可以在图形界面里修改。以 `TS_` 开头的设置要在 `tsctl restart` 之后生效。

服务运行时，概览和 `tsctl status` 会列出与本次启动不同的设置。改回原值后，待重启提示会消失。服务停止时，保存的设置在下次启动时生效。端口请使用十进制整数，不加前导零。代理监听端口范围为 1–65535，只有 `TS_PORT` 支持 `0`。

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
| `UPDATE_MIRRORS` | `https://dl.tailscale.com` | 压缩包备用根地址，最多 3 个，用英文逗号分隔。留空关闭压缩包回退 |
| `UPDATE_PROXY` | 空 | 快更专用代理，留空直连。不会改变 Tailscale 流量或手机的系统代理 |
| `STATUS_IN_DESCRIPTION` | `1` | 在模块描述里显示运行状态 |
| `KEEP_DATA_ON_UNINSTALL` | `1` | 卸载模块时保留登录状态 |
| `LOG_MAX_KB` | `1024` | 每个日志文件的轮转阈值，范围 64–102400 KB。监控进程约每分钟检查一次，各保留上一份日志，无需重启 |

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

MagicDNS 名称（`*.ts.net`）只有在 sing-box 能拿到域名时（开启嗅探或使用 FakeIP）才能按域名分流到这个出站。直接用 100.x 地址最省事。代理默认关闭。使用 `127.0.0.1` 或 `[::1]` 时，同一台手机上的其他 App 也能使用它。改用非本机监听地址时，WebUI 会要求确认其他设备可能获得访问权限。

## 更新机制

- **正常路径**：CI 构建 → GitHub Release → `update.json` → root 管理器提示更新 → 安装后重启手机。CI 下载官方 tarball 时会校验 TLS 证书和 SHA-256，这是最可靠的更新渠道。
- **快速更新**：需要 Android 的 `/system/bin/curl` 和可验证的 HTTPS 连接。模块验证官方 tarball 的 SHA-256，保存当前二进制和状态，再更换版本。原本在线的节点必须恢复 `Running`。若提示需要恢复，请运行 `tsctl rollback`。系统 curl 不可用时，通过 root 管理器安装 Release ZIP。
  WebUI 通过后台进程完成更新。重新打开页面可以继续查看进度。下载时显示已下载大小、用时和重试次数。服务器提供完整大小时还会显示百分比，续传时按整个文件计算。校验、备份和重启分别显示当前阶段。
  失败时可在弹窗查看原因，点「查看日志」直达 `tsctl` 日志。重新打开页面时，版本卡片会提示上次后台任务的失败或中断。下载阶段中断时，可核对日志后重试。触感反馈取决于 WebUI 宿主是否支持振动，可在设置里关闭。系统开启减少动态效果时，页面会停用动效和触感反馈。
- 版本号格式是 `v<Tailscale 版本>-r<模块修订号>`。`versionCode` 用 `YYYYMMDDNN`，保证始终递增。

更新时可点「后台运行」查看设备和日志，点「查看进度」返回。收起弹窗不会取消任务。未指定版本的 `tsctl update apply` 遇到比当前版本更旧的版本列表时会保留现有版本。更新和回滚都会先在目标目录暂存并核对两个程序，再停止服务。普通回滚保留当前登录状态，中断恢复按备份标记处理。

## 更新下载与代理

打开 **概览 → 版本 → 更新下载**，也可以在设置页找到同名卡片。这里的设置只影响手机上的快速更新。模块 ZIP 和 `update.json` 由 root 管理器下载，不能通过此处设置加速。

### 选择下载来源

1. 先请求 [官方主站](https://pkgs.tailscale.com/stable/)。版本列表和 SHA-256 请求失败时会尝试 [官方备用站](https://dl.tailscale.com/stable/)。两个官方来源都不可用时，更新停止。
2. 压缩包默认依次使用主站和官方备用站。可将备用列表改为最多三个 HTTPS 根地址，每行一个。建议把官方备用站放在第一行。选择“恢复默认”后再保存，可恢复官方备用站并清空代理。
3. 根地址后会自动追加 `/<渠道>/tailscale_<版本>_<架构>.tgz`。例如 `https://mirror.example.org/ts` 需要提供 `/ts/stable/tailscale_1.106.5_arm64.tgz`。示例域名仅用来说明目录结构。
4. 同一来源支持断点续传。切换来源会从头下载，避免拼接不同文件。校验不符会尝试下一来源。所有来源都失败时保留原版本，不执行解压或替换。

备用域名不保证网络路径独立。进度条显示当前来源、实际接收量和尝试次数。若服务器未提供文件总大小，则只显示已下载字节。

### 测试并保存代理

使用手机可访问的 HTTP、HTTPS、SOCKS5 或 SOCKS5h 代理，格式为 `协议://主机:端口`。`127.0.0.1` 代表手机本身。`socks5h` 由代理解析目标域名。请使用免认证地址，禁止在配置中放入账号、密码、令牌或查询参数。

点击 **测试代理** 会通过当前输入的代理读取官方版本列表，并检查 HTTPS 和版本字段。每个官方站点最多等待 10 秒。成功会显示来源和该次请求耗时。测试不会下载完整压缩包，不修改设置或更新缓存，也不保证大文件传输一定成功。

保存新代理时会自动测试，30 秒内可复用本页最近一次成功结果。测试失败时可以取消并保留旧配置，或明确选择“仍然保存”。已配置代理时不会在连接失败后自动直连。修改后下次检查或快更即生效，无需重启服务。

在手机 root 终端也可以执行以下命令。示例端口需替换成你的代理端口。

```sh
tsctl update test-proxy socks5h://127.0.0.1:1080 --json
tsctl config set UPDATE_PROXY socks5h://127.0.0.1:1080
tsctl update test-proxy --json
tsctl config set UPDATE_MIRRORS https://dl.tailscale.com
tsctl config set UPDATE_PROXY ''
tsctl update check --json
```

## 故障排查

| 现象 | 建议 |
| --- | --- |
| curl 5 或 6 | 分别检查代理主机名和目标域名的 DNS。支持远端解析时可用 `socks5h` |
| curl 7 或 28 | 核实代理服务、地址和端口。超时也可能发生在上游网络 |
| CONNECT 407 或 403 | 分别表示代理要求认证或拒绝访问。检查代理规则和免认证端口 |
| curl 35 或 60 | 检查设备时间、证书链和 TLS 连接。保留证书校验 |
| curl 97 | 检查 SOCKS 协议、认证要求和代理上游 |
| 校验失败 | 检查镜像是否返回完整的原始压缩包，确认渠道和架构，尝试恢复默认 |
| 更新代理无效 | 检查和下载都会暂停。在「更新下载」里重新填写并测试代理。确需直连时，留空保存并确认 |
| 服务监控已退出 | 先确认能否短暂断开，再执行 `tsctl restart` 恢复监控。单独执行 `tsctl start` 不会启动第二个服务 |
| 更新被中断 | 先查看 `tsctl update status --json`。若提示需要恢复，可在版本卡片回滚或运行 `tsctl rollback`。旧模块迁移恢复使用 `tsctl migrate restore` |

## 隐私与诊断

- 登录状态、备份和迁移副本可能含节点私钥。不要上传数据目录、原始诊断输出、登录链接、Auth Key 或未经处理的截图。
- 优先用「日志 → 诊断摘要」或 `tsctl doctor --summary`。摘要只列出构建号、程序版本、架构、root 管理器类型、更新渠道、运行状态、代理开关、待生效设置名及备份与恢复标记。不会读取日志或执行网络检查。确认内容后再复制。
- `tsctl doctor` 会隐藏更新代理、镜像和额外启动参数的配置值。网络检查和日志仍可能包含主机名、IP、账号和内部域名。反馈时只提交必要的脱敏片段、模块版本、架构、更新阶段和错误码。
- 默认卸载保留登录信息。要清除数据，请先做好独立备份，再关闭「卸载模块时保留登录状态」并确认。卸载脚本只有读到唯一且明确的 `KEEP_DATA_ON_UNINSTALL=0` 时才会删除数据，设置重复或格式异常时保留。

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

Release 工作流按 UTC 00:00、06:00、12:00、18:00 划分 6 小时时段，对应北京时间 08:00、14:00、20:00、次日 02:00。[GitHub 可能延迟或跳过定时任务](https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows#schedule)，因此每小时第 13、43 分钟各安排一次触发。每个时段首次检查成功且所需发布完成后，工作流会在 Actions 缓存中记录结果，同一时段的后续运行会跳过上游请求。失败后可在下次触发时重试。缓存丢失时会多检查一次。手动运行始终执行。

**延时补查**。本仓库使用 GitHub 的[环境等待计时器](https://docs.github.com/en/actions/reference/workflows-and-actions/deployments-and-environments#wait-timer)。每个时段首次收到定时事件时，会为接下来三个时段各安排一次补查。首次补查按小时向上取整，目标是下个时段的第一个小时，其余两次再等 6 和 12 小时。补查沿用相同的去重和发布逻辑，不会继续安排新任务。若 GitHub 长时间没有投递新事件，仍可能漏查。

在 **Actions → Release** 中，`current` 立即检查，`next` 和 `later` 可能显示为等待中。等待期间不占用运行器或发布锁。查看各任务的 **Plan** 步骤及摘要，可核对实际检查时间、触发规则和结果。手机何时刷新模块更新清单由 root 管理器决定。

Fork 默认只使用定时触发。需要延时补查时，先在 **Settings → Environments** 创建 `xio-check-1h` 至 `xio-check-6h` 和 `xio-check-12h`，分别设置 60、120、180、240、300、360、720 分钟的等待时间。然后将仓库变量 `XIO_CHECK_TIMERS` 设为 `true`。可在默认分支手动运行 Release 并勾选 `prepare_followups`，立即安排首批补查。关闭该变量会停止安排新批次，已在等待的批次仍会执行。

Release 失败时工作流会创建或更新 `Release workflow is failing` 议题，恢复后自动关闭。

## 开发

在独立 Linux 测试环境中运行。Shell 测试依赖 Bash、BusyBox、ShellCheck、Python 3、curl、OpenSSL、zip 和 unzip。发布脚本测试需要 jq，调度测试需要 PyYAML，WebUI 测试需要 Playwright 与 Chromium。完整测试需要相应的系统权限。请依次运行，避免并发启动的测试进程触发其他 `tailscaled` 实例检测。

```sh
tools/test/run-tests.sh            # shellcheck，加上在 busybox ash 下对 tsctl、安装和卸载脚本的功能测试（使用 mock 二进制）
bash tools/test/release-tests.sh   # 在临时目录离线测试发布计划、版本号和更新说明
python3 tools/test/schedule-tests.py  # 离线测试 UTC 时段、补查时间与提前运行保护
python3 tools/test/webui_e2e.py    # 用 Playwright 对 WebUI 做端到端测试，同时生成截图
tools/build.sh --arch arm64        # 用最新 stable 版本打包到 dist/
```

在桌面浏览器里直接打开 `module/webroot/index.html`，会以预览模式显示示例数据，方便调整界面。

离线打包时指定 `--ts-version` 和 `--tarball-dir`，每种架构都要提供官方 `tailscale_<版本>_<架构>.tgz` 与同名 `.tgz.sha256`。若第一个压缩包不含 `LICENSE`，在同一目录放入对应版本的 `tailscale_<版本>.LICENSE`，否则脚本会尝试在线获取许可证。使用相同的 `SOURCE_DATE_EPOCH`、工具和输入可以复现安装包。

## 已知限制

- 默认使用 userspace 模式。出口节点和子网路由只影响本地代理流量，MagicDNS 不会接管 Android 系统 DNS。通过代理访问外部域名时，缺少 `/etc/resolv.conf` 可能导致解析失败。
- 内核 TUN 模式（`TS_TUN="tailscale0"`）兼容性取决于设备。官方 Linux 二进制的路由规则可能与 Android 的 netd 冲突。切换网络后请检查节点和本地网关的连通性。
- 出现 `open /etc/resolv.conf: no such file or directory` 时，可在概览确认「使用系统 DNS」，或运行 `tsctl ts set --accept-dns=false`。此操作只修改当前节点的 DNS 偏好，依赖 MagicDNS 或私有 DNS 的名称可能无法解析。如旧提示仍在，可在允许短暂断开时运行 `tsctl restart`。需要恢复时运行 `tsctl ts set --accept-dns=true`。
- 其他节点发布了子网路由时，`--accept-routes=false` 表示本机没有接收这些路由。按需启用，先检查远端网段与当前局域网是否重叠。
- 日志页会折叠重复的 Netlink 规则删除解析错误（属性 20、长度 8）。点击展开可查看原文与时间。计数、复制顺序和设备日志不变。模块保留官方二进制，无法修正其内部解析逻辑。

## 许可证

[BSD 3-Clause](LICENSE)。打包进模块的 Tailscale 二进制同样使用 BSD 3-Clause 许可，许可证文本位于 zip 内的 `licenses/tailscale-LICENSE`。
