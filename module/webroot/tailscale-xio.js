/*
 * Tailscale XIO WebUI.
 *
 * Runs inside the KernelSU / APatch manager, WebUI X or KsuWebUIStandalone.
 * Every action is a call to `tsctl` through the KernelSU JavaScript bridge
 * (window.ksu.exec), so anything done here can be repeated from a terminal.
 * Opened in an ordinary browser it falls back to a preview with sample data.
 *
 * Copyright (c) 2026 xioFelix. Licensed under the BSD 3-Clause License.
 */
'use strict';

const MODID = 'tailscale_xio';
const TSCTL = `/system/bin/sh /data/adb/modules/${MODID}/scripts/tsctl`;
const REPO_URL = 'https://github.com/xioFelix/Magisk-Tailscale-XIO';
const DEFAULT_MIRROR = 'https://dl.tailscale.com';
const POLL_MS = 5000;

/* ------------------------------------------------------------------ i18n */

const LANG = (navigator.language || 'en').toLowerCase().startsWith('zh') ? 'zh' : 'en';
const I18N = {
  zh: {
    refresh: '刷新当前页', stale: '上次读取的状态可能已过期。', invalid_state: '状态数据不完整，请重新读取。',
    st_unsupervised: '服务监控已退出', sub_unsupervised: 'tailscaled 仍在运行。重启服务可恢复崩溃后自动重启。',
    st_unreachable: '无法读取连接状态', sub_unreachable: 'tailscaled 进程仍在，请重试或查看日志。',
    stop_confirm: '停止后，本机将断开连接，直到手动启动服务或重启手机。',
    live_mode: '运行模式', live_proxies: '运行中的本地代理', mode_user: '用户空间', mode_kernel: '内核 TUN',
    pending_items: '待重启生效', saved_while_stopped: '已保存，下次启动时生效。', last_check: '上次检查',
    pending_settings: '部分输入尚未保存，切换标签页会保留草稿。', discard_drafts: '放弃草稿',
    discard_confirm: '将未保存的输入恢复为已保存的值？已保存的设置不受影响。',
    wipe_title: '卸载时删除数据', wipe_confirm: '关闭后，卸载模块将删除节点身份、登录状态、配置和本机备份。请先确认已有独立备份。',
    expose_title: '允许其他设备访问代理？', expose_confirm: '地址 {0} 不限本机访问。网络中的其他设备可能通过此代理使用你的 Tailscale 连接。仅供本机使用时请填 127.0.0.1。',
    bad_listen: '请检查监听地址，端口须为 1–65535。', bad_port: '请输入 0–65535 的整数。', bad_routes: '请填写有效的网络地址和前缀长度，例如 192.168.1.0/24。',
    minimize: '后台运行', view_progress: '查看进度', task_busy: '更新期间可查看设备和日志，完成后再修改设置。', failed_open: '无法打开链接，请复制后在浏览器中打开。',
    peer_all: '全部', peer_online: '在线', peer_offline: '离线', peer_exit: '出口节点', peer_system: '系统',
    peer_count: '{0} 台匹配', peer_overview: '其他设备', clear_filter: '清除筛选', copy_address: '复制 {0} 的地址',
    logs_search: '搜索日志内容或时间', logs_no_matches: '未找到匹配的日志。', logs_error: '读取日志失败，请刷新重试。',
    logs_copy: '复制当前筛选的原始日志', logs_notice: '原始日志可能含敏感信息。反馈问题可复制诊断摘要。', logs_clear_all: '清空两个来源的全部日志和登录输出？筛选不会限制清空范围。',
    summary: '诊断摘要', summary_copy: '复制摘要', summary_help: '仅列出版本、运行状态和待生效的设置名。不会附加日志、地址、账号或设备名。',
    proxy_blocked: '已保存的代理地址无效，更新下载已暂停。请在“更新下载”中重新填写代理，或留空并保存以使用直连。',
    proxy_clear: '清除无效代理并允许直连？', proxy_clear_body: '后续版本检查和快速更新将直接连接下载站点。',
    proxy_hint: '请在“更新下载”中测试代理，检查代理和上游连接。', probe_preview: '预览模式无法测试代理，请在设备的 WebUI 中运行。', probe: '测试代理', probing: '正在通过代理检查官方版本列表…', probe_ok: '代理可用 · {0} · {1} 毫秒',
    probe_alt: '主站未通过，已通过官方备用站。', probe_failed: '代理测试失败', save_anyway: '仍然保存',
    probe_unsaved: '下载设置尚未保存。', probe_invalid: '请输入包含协议、主机和端口的代理地址。',
    probe_unavailable: '系统 curl 不可用，请通过模块管理器更新。', probe_unsupported: '系统 curl 不支持此代理协议，请换用其他协议。',
    probe_proxy_dns: '无法解析代理主机名，请检查地址和 DNS。', probe_target_dns: '无法解析官方域名，请检查 DNS。如果代理支持远程解析，可改用 socks5h。',
    probe_connect: '无法连接代理，请检查地址、端口和代理服务是否已启动。', probe_timeout: '连接超时，请检查代理服务和上游网络。',
    probe_auth: '代理要求认证。这里只支持免认证代理，请勿在地址里填写密码。', probe_denied: '代理拒绝了请求，请检查其访问规则。',
    probe_tunnel: '代理无法建立 HTTPS 连接，请检查上游网络和代理规则。', probe_socks: 'SOCKS 握手失败，请核对协议、认证要求和上游连接。',
    probe_response: '响应中没有有效的版本号，请检查网络登录页和代理规则。', probe_transport: '通信中断，请核对代理协议和端口。',
    probe_http: '已收到服务器错误响应，请稍后重试。', probe_bridge: '无法读取测试结果，请检查 WebUI 宿主和模块版本。',
    sources: '更新下载', primary: '官方主站', alternate: '官方备用站', mirror: '备用源 {0}',
    sources_blurb: '先从 pkgs.tailscale.com 下载。版本和 SHA-256 只从 Tailscale 官方获取。',
    mirrors: '压缩包备用镜像', mirror_help: '每行一个 HTTPS 根地址，最多 3 个。失败后按顺序尝试，留空仅用主站下载压缩包。',
    proxy: '更新专用代理', update_proxy_help: '支持 HTTP、HTTPS、SOCKS5 和 SOCKS5h。留空直连，代理失败时不会切换直连。',
    no_secrets: '请勿填写账号、密码、令牌或查询参数。', restore_defaults: '恢复默认', save_sources: '保存下载设置',
    mirror_invalid: '请填写最多 3 个不同的 HTTPS 根地址，不含文件名、账号或参数。',
    proxy_invalid: '请使用协议、主机名和端口，例如 socks5h://127.0.0.1:1080。',
    source_saved: '已保存，下次检查或更新时生效。', no_matches: '没有匹配的设备',
    tab_overview: '概览', tab_devices: '设备', tab_settings: '设置', tab_logs: '日志',
    preview: '预览模式：没有检测到 KernelSU WebUI 接口，下面是示例数据。',
    load_failed: '读取状态失败', retry: '重试',
    st_stopped: '已停止', st_disabled: '模块已停用', st_conflict: '检测到其他 tailscaled',
    st_updating: '正在更新 Tailscale', sub_updating: '下载并替换二进制后会重启 tailscaled。',
    st_migration: '等待迁移', sub_migration: '旧模块继续运行。备份并按项目说明准备切换。',
    st_recovery: '更新需要恢复', sub_recovery: '恢复备份的版本后，再启动 Tailscale。',
    st_crashloop: 'tailscaled 反复崩溃', st_backoff: 'tailscaled 已退出，正在重试',
    st_starting: '正在启动', st_connected: '已连接', st_needs_login: '需要登录',
    st_machine_auth: '等待管理员批准', st_disconnected: '已断开', st_connecting: '正在连接',
    sub_disabled: '在 root 管理器里重新启用模块后会自动启动',
    sub_conflict: '请检查旧模块或其他服务。冲突进程退出后会自动重试。迁移前请先备份节点状态。',
    sub_crashloop: '请查看日志定位原因',
    sub_stopped: 'tailscaled 没有运行',
    sub_disconnected: '守护进程在运行，但已执行 tailscale down',
    start: '启动', stop: '停止', restart: '重启', connect: '连接', disconnect: '断开', view_logs: '查看日志',
    hostname: '主机名', ipv4: 'IPv4', ipv6: 'IPv6', dns_name: 'MagicDNS 名称', tailnet: 'Tailnet',
    uptime: '运行时长', restarts: '重启次数', account: '账号',
    login_title: '登录 Tailscale', login_desc: '登录后这台手机会加入你的 tailnet。',
    get_login_url: '获取登录链接', open_browser: '在浏览器打开', copy: '复制',
    or_authkey: '或者使用 Auth Key', authkey_ph: 'tskey-auth-…', login: '登录',
    login_waiting: '在浏览器完成登录后，这里会自动更新。',
    machine_auth_desc: '这台设备需要 tailnet 管理员在后台批准后才能连接。',
    health: '健康检查', proxies: '本地代理',
    routes_off: '子网路由已关闭', routes_help: '其他节点发布了子网路由。只访问 Tailscale 设备时可以保持关闭。开启前请确认远端网段与当前局域网不重叠。',
    system_dns: '使用系统 DNS', dns_missing: 'Tailscale 无法读取 /etc/resolv.conf。此设备可由 Android 管理 DNS。',
    dns_confirm: '仅在此设备关闭「接受管理后台的 DNS 设置」。依赖 MagicDNS 或私有 DNS 的名称可能无法解析。可在设置中重新开启。',
    dns_retry: '已关闭 Tailscale DNS。若刷新后仍有这条提示，可在方便时重启模块服务，连接会短暂中断。',
    dns_help: '若系统没有 /etc/resolv.conf，开启后可能出现 DNS 读取错误。',
    netlink_group: 'Android 路由规则解析失败（{0} 次）', netlink_note: 'tailscaled 无法解析部分规则删除通知。请用已知节点核对实际连通性。',
    versions: '版本', module: '模块', tailscale: 'Tailscale', latest_control: '控制面最新版本',
    latest_pkgs: '最新版本（{0}）', check_update: '检查更新', quick_update: '快速更新到 {0}',
    rollback_to: '回滚到 {0}', up_to_date: '已是最新版本', update_hint: '推荐通过 root 管理器更新模块。快更需要系统 curl 和可验证的 HTTPS 连接；开始在后台运行后可以离开本页。',
    update_confirm_title: '快速更新 Tailscale',
    update_confirm_body: '将下载官方 {0} 的静态二进制，校验 SHA-256 后替换并重启 tailscaled。新版本启动失败会自动回滚。',
    rollback_confirm: '恢复更新前的 Tailscale {0} 并重启 tailscaled？',
    phase_start: '准备中', phase_download: '正在下载', phase_verify: '正在校验 SHA-256',
    phase_unpack: '正在解压', phase_backup: '正在备份当前版本', phase_install: '正在替换二进制',
    phase_restart: '正在重启 tailscaled', phase_restore: '正在恢复备份',
    phase_checksum: '正在获取校验文件', attempt: '第 {0}/{1} 次尝试', elapsed: '已用 {0} 秒',
    update_failed: '更新操作失败', check_failed: '检查更新失败', previous_failure: '上次更新操作失败',
    update_background: '任务在后台运行，可以离开本页。', close: '关闭', haptics: '触感反馈',
    haptics_help: '仅在支持振动的 WebUI 中生效。开启减少动态效果时暂停。',
    err_network: '无法连接下载服务器，请检查网络和 DNS。', err_timeout: '连接超时，请换个网络后重试。',
    err_tls: '无法建立可信的 HTTPS 连接，请检查设备时间和网络证书。',
    err_http: '服务器拒绝了下载请求，请重新检查可用版本。', err_storage: '文件写入失败，请检查剩余存储空间。',
    err_hash: '安装包的 SHA-256 校验失败，已停止安装。请重新下载。',
    err_status: '暂时无法读取任务状态，后台任务可能仍在运行。',
    update_interrupted: '上次更新未正常结束。请核对版本和日志。若提示需要恢复，请先回滚。',
    update_not_started: '更新没有启动，请查看日志',
    devices_search: '搜索设备名、IP、系统或 MagicDNS', this_device: '本机', online_count: '在线 {0} / 共 {1}',
    exit_node: '出口节点', exit_node_option: '可作出口', direct: '直连', relay: '中继 {0}', idle: '在线',
    offline: '离线', last_seen: '最后在线 {0}', no_devices: '还没有其他设备',
    need_running: '启动 tailscaled 并登录后才能修改这些设置。',
    sec_tailscale: 'Tailscale', sec_module: '模块', sec_account: '账号', sec_about: '关于',
    save: '保存', saved: '已保存', applied: '已应用',
    exit_node_none: '不使用', exit_node_help: 'userspace 模式下，出口节点只对经过本地代理的流量生效。',
    allow_lan: '使用出口节点时允许访问局域网', accept_routes: '接受其他设备通告的子网路由',
    accept_dns: '接受管理后台的 DNS 设置', advertise_exit: '把这台手机作为出口节点',
    advertise_routes: '通告子网路由', advertise_routes_help: '用逗号分隔，例如 192.168.1.0/24。留空表示不通告。',
    shields_up: '拒绝所有入站连接（Shields up）', shields_up_help: '开启后其他设备无法访问这台手机上的服务。',
    webclient: 'Tailscale 自带网页管理', webclient_help: '允许 tailnet 内的设备通过 100.100.100.100:5252 管理本机。',
    socks5: '本地 SOCKS5 代理', http_proxy: '本地 HTTP 代理',
    proxy_help: '让手机上的 App（例如 sing-box 出站）访问 tailnet。手机上任何 App 都能使用它，所以默认关闭。',
    port: 'WireGuard UDP 端口', port_help: '0 表示随机端口。',
    no_logs: '不向 Tailscale 上传日志', no_logs_help: '对应 --no-logs-no-support，更注重隐私，但官方支持无法帮你排查问题。',
    verbose: '日志详细程度', track: '快速更新渠道', desc_status: '在模块列表描述里显示运行状态',
    log_limit: '单个日志轮转上限（KB）', log_limit_help: '64–102400 KB。服务运行时约每分钟检查一次，保留上一份日志。', bad_log_limit: '请输入 64–102400 之间的整数。',
    keep_data: '卸载模块时保留登录状态', keep_data_help: '保留后重新安装还是同一个节点、同一个 100.x 地址。',
    mode: '网络模式', mode_help: '官方二进制在 Android 上通常无法使用内核 TUN 模式（与 netd 冲突），只能在配置文件里修改，仅用于调试。',
    restart_needed: '部分设置需要重启 tailscaled 才会生效。', restart_now: '立即重启',
    logout: '退出登录', logout_confirm: '这台设备会退出 tailnet，之后需要重新登录。确定吗？',
    about_unofficial: '非官方模块，与 Tailscale Inc. 无关。Tailscale 是 Tailscale Inc. 的商标。',
    project: '项目主页', author: '作者', data_dir: '数据目录', root_impl: 'Root 方案', license: '许可证',
    logs_refresh: '刷新', logs_clear: '清空日志',
    logs_all: '全部', logs_warn: '≥警告', logs_err: '仅错误',
    logs_empty: '没有这一级别的日志行。',
    logs_tz: '页面显示本地时间，复制时保留原始 UTC 时间。',
    logs_legend: '错误', logs_legend_warn: '警告', logs_legend_rate: '被限流重复的提示',
    copied: '已复制', copy_failed: '复制失败', done: '完成', failed: '失败：{0}',
    confirm: '确定', cancel: '取消', invalid: '格式不正确',
    ago_s: '{0} 秒前', ago_m: '{0} 分钟前', ago_h: '{0} 小时前', ago_d: '{0} 天前', never: '从未',
  },
  en: {
    refresh: 'Refresh current page', stale: 'Showing the last known state.', invalid_state: 'Incomplete status data. Refresh to try again.',
    st_unsupervised: 'Supervisor stopped', sub_unsupervised: 'tailscaled is still running. Restart the service to restore automatic crash recovery.',
    st_unreachable: 'Connection status unavailable', sub_unreachable: 'The process is running. Refresh or check the logs.',
    stop_confirm: 'This disconnects the device until you start the service again or reboot the phone.',
    live_mode: 'Active mode', live_proxies: 'Active local proxies', mode_user: 'Userspace', mode_kernel: 'Kernel TUN',
    pending_items: 'Pending restart', saved_while_stopped: 'Saved for the next start.', last_check: 'Last checked',
    pending_settings: 'Unsaved edits stay here when you switch tabs.', discard_drafts: 'Discard edits',
    discard_confirm: 'Reset unsaved inputs to their saved values? Saved settings will stay unchanged.',
    wipe_title: 'Delete data on uninstall', wipe_confirm: 'Uninstalling the module will erase this node’s identity, login, settings and local backups. Make sure you have a separate backup first.',
    expose_title: 'Allow other devices to use this proxy?', expose_confirm: 'Other devices may be able to reach {0} and use your Tailscale connection. Use 127.0.0.1 for access from this phone only.',
    bad_listen: 'Check the listen address and use a port from 1 to 65535.', bad_port: 'Enter a whole number from 0 to 65535.', bad_routes: 'Enter a network address and a valid prefix, e.g. 192.168.1.0/24.',
    minimize: 'Run in background', view_progress: 'View progress', task_busy: 'You can browse devices and logs. Wait for the update to finish before changing settings.', failed_open: 'Could not open the link. Copy it into a browser.',
    peer_all: 'All', peer_online: 'Online', peer_offline: 'Offline', peer_exit: 'Exit nodes', peer_system: 'System',
    peer_count: '{0} matching', peer_overview: 'Other devices', clear_filter: 'Clear filters', copy_address: 'Copy address for {0}',
    logs_search: 'Search logs or timestamps', logs_no_matches: 'No matching records.', logs_error: 'Could not load logs. Refresh to try again.',
    logs_copy: 'Copy filtered raw logs', logs_notice: 'Logs may include private data. Use the diagnostic summary when reporting an issue.', logs_clear_all: 'Clear both logs and login output, including records hidden by filters?',
    summary: 'Diagnostic summary', summary_copy: 'Copy summary', summary_help: 'Includes versions, service status and pending setting names. Excludes logs, addresses, accounts and device names.',
    proxy_blocked: 'Downloads paused because the saved proxy is invalid. In Update downloads, enter a valid proxy or save an empty field to connect directly.',
    proxy_clear: 'Clear invalid proxy and connect directly?', proxy_clear_body: 'Future version checks and quick updates will use a direct connection.',
    proxy_hint: 'Use Test proxy in Update downloads to check the proxy and its upstream connection.', probe_preview: 'Open the on-device WebUI to run a real check.', probe: 'Test proxy', probing: 'Checking the official release list through the proxy…', probe_ok: 'Proxy works · {0} · {1} ms',
    probe_alt: 'Primary check failed. Official fallback succeeded.', probe_failed: 'Proxy test failed', save_anyway: 'Save anyway',
    probe_unsaved: 'Download settings have not been saved.', probe_invalid: 'Enter a proxy scheme, host and port.',
    probe_unavailable: 'System curl is unavailable. Update through your root manager.', probe_unsupported: 'System curl does not support this protocol. Try another one.',
    probe_proxy_dns: 'Cannot resolve the proxy host. Check its name and DNS.', probe_target_dns: 'Cannot resolve the official host. Check DNS or use socks5h for remote resolution.',
    probe_connect: 'Cannot reach the proxy. Check the host, port and whether the service is running.', probe_timeout: 'Timed out. Check the proxy and its upstream connection.',
    probe_auth: 'Authentication required. Use a proxy without credentials. Do not paste passwords here.', probe_denied: 'The proxy denied access. Check its rules.',
    probe_tunnel: 'HTTPS tunnelling failed. Check the upstream connection and proxy rules.', probe_socks: 'SOCKS handshake failed. Check protocol, authentication requirements and upstream access.',
    probe_response: 'Missing release version. Check for a network sign-in page or proxy rule.', probe_transport: 'Connection interrupted. Check the proxy scheme and port.',
    probe_http: 'The server returned an error. Try again later.', probe_bridge: 'No valid test result. Check the WebUI host and module version.',
    sources: 'Update downloads', primary: 'Official', alternate: 'Official fallback', mirror: 'Fallback {0}',
    sources_blurb: 'Downloads start at pkgs.tailscale.com. Only Tailscale supplies versions and SHA-256 checksums.',
    mirrors: 'Archive mirrors', mirror_help: 'One HTTPS base URL per line, up to three. Tried in order on failure. Leave empty to download archives from the primary only.',
    proxy: 'Update proxy', update_proxy_help: 'HTTP, HTTPS, SOCKS5 or SOCKS5h. Leave empty for direct access. Proxy errors stop the request.',
    no_secrets: 'Omit usernames, passwords, tokens and query parameters.', restore_defaults: 'Reset to defaults', save_sources: 'Save downloads',
    mirror_invalid: 'Use up to three distinct HTTPS roots without file names, credentials or parameters.',
    proxy_invalid: 'Use a scheme, host and port, such as socks5h://127.0.0.1:1080.',
    source_saved: 'Saved for the next check or update.', no_matches: 'No matching devices',
    tab_overview: 'Overview', tab_devices: 'Devices', tab_settings: 'Settings', tab_logs: 'Logs',
    preview: 'Preview mode: no KernelSU WebUI bridge found, showing sample data.',
    load_failed: 'Could not read the status', retry: 'Retry',
    st_stopped: 'Stopped', st_disabled: 'Module disabled', st_conflict: 'Another tailscaled is running',
    st_updating: 'Updating Tailscale', sub_updating: 'The binaries are swapped and tailscaled restarts when the download finishes.',
    st_migration: 'Migration pending', sub_migration: 'The legacy module stays active. Back up its state and follow the project migration instructions.',
    st_recovery: 'Update needs recovery', sub_recovery: 'Restore the saved version before starting Tailscale.',
    st_crashloop: 'tailscaled keeps crashing', st_backoff: 'tailscaled exited, retrying',
    st_starting: 'Starting', st_connected: 'Connected', st_needs_login: 'Login required',
    st_machine_auth: 'Waiting for approval', st_disconnected: 'Disconnected', st_connecting: 'Connecting',
    sub_disabled: 'It starts again once the module is enabled in the root manager',
    sub_conflict: 'Check for another service or legacy module. XIO retries when the other process exits. Back up the node before migrating.',
    sub_crashloop: 'Check the logs for the cause',
    sub_stopped: 'tailscaled is not running',
    sub_disconnected: 'The daemon runs, but `tailscale down` was used',
    start: 'Start', stop: 'Stop', restart: 'Restart', connect: 'Connect', disconnect: 'Disconnect', view_logs: 'View logs',
    hostname: 'Hostname', ipv4: 'IPv4', ipv6: 'IPv6', dns_name: 'MagicDNS name', tailnet: 'Tailnet',
    uptime: 'Uptime', restarts: 'Restarts', account: 'Account',
    login_title: 'Log in to Tailscale', login_desc: 'Logging in adds this phone to your tailnet.',
    get_login_url: 'Get login link', open_browser: 'Open in browser', copy: 'Copy',
    or_authkey: 'or use an auth key', authkey_ph: 'tskey-auth-…', login: 'Log in',
    login_waiting: 'This updates by itself once you finish in the browser.',
    machine_auth_desc: 'A tailnet admin has to approve this device before it can connect.',
    health: 'Health', proxies: 'Local proxies',
    routes_off: 'Subnet routes are off', routes_help: 'Peers advertise subnet routes. Leave this off for direct tailnet access. Check for overlap with your LAN before enabling it.',
    system_dns: 'Use system DNS', dns_missing: 'Tailscale cannot read /etc/resolv.conf. Android can manage DNS on this device.',
    dns_confirm: 'Turn off “Accept DNS settings from the admin console” on this device only? MagicDNS and private DNS names may stop resolving. You can turn it back on in Settings.',
    dns_retry: 'Tailscale DNS is off. If this persists after refreshing, restart the module when a brief interruption is convenient.',
    dns_help: 'Enabling this may cause DNS errors on devices without /etc/resolv.conf.',
    netlink_group: 'Android routing rule parse failures ({0})', netlink_note: 'tailscaled could not parse some rule deletion notifications. Check connectivity against a known peer.',
    versions: 'Versions', module: 'Module', tailscale: 'Tailscale', latest_control: 'Latest (from control)',
    latest_pkgs: 'Latest ({0})', check_update: 'Check for updates', quick_update: 'Quick update to {0}',
    rollback_to: 'Roll back to {0}', up_to_date: 'Up to date', update_hint: 'Update the module through your root manager. Quick update needs system curl and verified HTTPS; it runs in the background, so you can leave this page.',
    update_confirm_title: 'Quick update Tailscale',
    update_confirm_body: 'Downloads the official {0} static binaries, verifies the SHA-256, swaps them and restarts tailscaled. A failed start rolls back automatically.',
    rollback_confirm: 'Restore Tailscale {0} from before the update and restart tailscaled?',
    phase_start: 'Preparing', phase_download: 'Downloading', phase_verify: 'Verifying the SHA-256',
    phase_unpack: 'Unpacking', phase_backup: 'Backing up the current version', phase_install: 'Installing the binaries',
    phase_restart: 'Restarting tailscaled', phase_restore: 'Restoring the backup',
    phase_checksum: 'Fetching checksum', attempt: 'Attempt {0} of {1}', elapsed: '{0}s elapsed',
    update_failed: 'Update operation failed', check_failed: 'Update check failed', previous_failure: 'Last update operation failed',
    update_background: 'You can leave while this runs in the background.', close: 'Close', haptics: 'Haptic feedback',
    haptics_help: 'Requires vibration support in your WebUI. Paused with reduced motion.',
    err_network: 'Cannot connect to the download server. Check your connection and DNS.', err_timeout: 'Connection timed out. Try a different network.',
    err_tls: 'Could not establish trusted HTTPS. Check the device clock and network certificates.',
    err_http: 'The server rejected the download. Check for updates again.', err_storage: 'Could not write the file. Check free storage.',
    err_hash: 'SHA-256 verification failed. Installation stopped. Download the package again.',
    err_status: 'Cannot read the update status. The task may still be running.',
    update_interrupted: 'The last update was interrupted. Check versions and logs. Roll back first if recovery is required.',
    update_not_started: 'The update did not start; check the logs',
    devices_search: 'Search name, IP, OS or MagicDNS', this_device: 'This device', online_count: '{0} online / {1} total',
    exit_node: 'Exit node', exit_node_option: 'Exit node option', direct: 'Direct', relay: 'Relay {0}', idle: 'Online',
    offline: 'Offline', last_seen: 'Last seen {0}', no_devices: 'No other devices yet',
    need_running: 'Start tailscaled and log in to change these settings.',
    sec_tailscale: 'Tailscale', sec_module: 'Module', sec_account: 'Account', sec_about: 'About',
    save: 'Save', saved: 'Saved', applied: 'Applied',
    exit_node_none: 'None', exit_node_help: 'In userspace mode, the exit node applies to traffic sent through the local proxies.',
    allow_lan: 'Allow LAN access while using an exit node', accept_routes: 'Accept subnet routes from other devices',
    accept_dns: 'Accept DNS settings from the admin console', advertise_exit: 'Offer this phone as an exit node',
    advertise_routes: 'Advertise subnet routes', advertise_routes_help: 'Comma separated, e.g. 192.168.1.0/24. Empty advertises none.',
    shields_up: 'Block incoming connections (shields up)', shields_up_help: 'Other devices can no longer reach services on this phone.',
    webclient: 'Tailscale web interface', webclient_help: 'Lets tailnet devices manage this node at 100.100.100.100:5252.',
    socks5: 'Local SOCKS5 proxy', http_proxy: 'Local HTTP proxy',
    proxy_help: 'Lets apps on this phone (e.g. a sing-box outbound) reach the tailnet. Any app on the phone can use it, so it is off by default.',
    port: 'WireGuard UDP port', port_help: '0 picks a random port.',
    no_logs: 'Do not upload logs to Tailscale', no_logs_help: 'Same as --no-logs-no-support: more private, but Tailscale support cannot debug issues.',
    verbose: 'Log verbosity', track: 'Quick update track', desc_status: 'Show status in the module description',
    log_limit: 'Log rotation size (KB)', log_limit_help: '64–102400 KB per file. Checked about once a minute while running. Keeps one previous copy.', bad_log_limit: 'Enter a whole number from 64 to 102400.',
    keep_data: 'Keep the login when uninstalling', keep_data_help: 'Reinstalling then restores the same node and 100.x address.',
    mode: 'Networking mode', mode_help: 'Kernel TUN mode usually does not work with the official binaries on Android (netd conflicts); config file only, for debugging.',
    restart_needed: 'Some settings take effect after restarting tailscaled.', restart_now: 'Restart now',
    logout: 'Log out', logout_confirm: 'This device leaves the tailnet and has to log in again. Continue?',
    about_unofficial: 'Unofficial module, not affiliated with Tailscale Inc. Tailscale is a trademark of Tailscale Inc.',
    project: 'Project page', author: 'Author', data_dir: 'Data directory', root_impl: 'Root', license: 'License',
    logs_refresh: 'Refresh', logs_clear: 'Clear logs',
    logs_all: 'All', logs_warn: 'Warnings+', logs_err: 'Errors only',
    logs_empty: 'No log lines at this level.',
    logs_tz: 'Times shown are local. Copies retain the original UTC timestamps.',
    logs_legend: 'Error', logs_legend_warn: 'Warning', logs_legend_rate: 'Repeated line, throttled',
    copied: 'Copied', copy_failed: 'Copy failed', done: 'Done', failed: 'Failed: {0}',
    confirm: 'OK', cancel: 'Cancel', invalid: 'Invalid format',
    ago_s: '{0}s ago', ago_m: '{0}m ago', ago_h: '{0}h ago', ago_d: '{0}d ago', never: 'never',
  },
};
const T = (key, ...args) => {
  let s = I18N[LANG][key] ?? I18N.en[key] ?? key;
  args.forEach((a, i) => { s = s.replace(`{${i}}`, () => a); });
  return s;
};

/* --------------------------------------------------------------- helpers */

const $ = (sel, root = document) => root.querySelector(sel);
const esc = (v) => String(v ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const q = (s) => `'${String(s).replace(/'/g, `'\\''`)}'`; // POSIX shell quoting

const RE = {
  hostname: /^[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?$/,
  port: /^(?:0|[1-9]\d{0,4})$/,
  authkey: /^tskey-[A-Za-z0-9_-]{8,}$/,
};

const validIPv4 = (v) => v.split('.').length === 4 &&
  v.split('.').every((s) => /^(?:0|[1-9]\d{0,2})$/.test(s) && Number(s) <= 255);

function validListener(v) {
  const end = v.lastIndexOf(':');
  const host = v.slice(0, end), port = v.slice(end + 1);
  return end > 0 && (validIPv4(host) || ['localhost', '[::]', '[::1]'].includes(host)) &&
    RE.port.test(port) && +port > 0 && +port <= 65535;
}

// Validate prefix length and host bits before sending an advertised subnet.
function validRoute(route) {
  const parts = route.split('/');
  if (parts.length !== 2 || !/^(0|[1-9]\d{0,2})$/.test(parts[1])) return false;
  const [ip, prefix] = parts;
  let words, bits;
  if (validIPv4(ip)) {
    bits = 8;
    words = ip.split('.').map(Number);
  } else {
    const halves = ip.split('::');
    if (halves.length > 2) return false;
    const [left, right = []] = halves.map((h) => h ? h.split(':') : []);
    if (![...left, ...right].every((w) => /^[\da-f]{1,4}$/i.test(w))) return false;
    const missing = 8 - left.length - right.length;
    if (halves.length === 2 ? missing < 1 : missing !== 0) return false;
    words = [...left, ...Array(missing).fill('0'), ...right].map((v) => parseInt(v, 16));
    bits = 16;
  }
  return +prefix <= words.length * bits && words.every((w, i) => {
    const hostBits = Math.min(bits, Math.max(0, (i + 1) * bits - Number(prefix)));
    return w % (2 ** hostBits) === 0;
  });
}

function invalidField(input, message) {
  input.classList.add('invalid');
  input.setAttribute('aria-invalid', 'true');
  input.focus();
  toast(message);
}

function fmtDur(sec) {
  if (!(sec >= 0)) return '—';
  const d = Math.floor(sec / 86400), h = Math.floor(sec % 86400 / 3600), m = Math.floor(sec % 3600 / 60);
  if (d) return `${d}d ${h}h`;
  if (h) return `${h}h ${m}m`;
  if (m) return `${m}m`;
  return `${Math.floor(sec)}s`;
}

function ago(iso) {
  const t = Date.parse(iso);
  if (!t || t < 86400000) return T('never');
  const s = Math.max(0, (Date.now() - t) / 1000);
  if (s < 60) return T('ago_s', Math.floor(s));
  if (s < 3600) return T('ago_m', Math.floor(s / 60));
  if (s < 86400) return T('ago_h', Math.floor(s / 3600));
  return T('ago_d', Math.floor(s / 86400));
}

/** True when version a (x.y.z) is newer than b. */
function verGt(a, b) {
  const pa = String(a || '').split('.').map(Number);
  const pb = String(b || '').split('.').map(Number);
  for (let i = 0; i < 3; i++) {
    if ((pa[i] || 0) !== (pb[i] || 0)) return (pa[i] || 0) > (pb[i] || 0);
  }
  return false;
}

const shortName = (p) => (p?.DNSName ? p.DNSName.split('.')[0] : '') || p?.HostName || '?';

/* ----------------------------------------------------------------- bridge */

const HAS_KSU = typeof window.ksu === 'object' && window.ksu !== null && typeof window.ksu.exec === 'function';
let cbSeq = 0;

function exec(cmd, timeoutMs = 30000) {
  if (!HAS_KSU) return Mock.exec(cmd);
  return new Promise((resolve, reject) => {
    const name = `__tsx_exec_${Date.now()}_${cbSeq++}`;
    const timer = setTimeout(() => { delete window[name]; reject(new Error('timeout')); }, timeoutMs);
    window[name] = (errno, stdout, stderr) => {
      clearTimeout(timer);
      delete window[name];
      resolve({ errno, stdout: stdout ?? '', stderr: stderr ?? '' });
    };
    try {
      window.ksu.exec(cmd, '{}', name);
    } catch (e) {
      clearTimeout(timer);
      delete window[name];
      reject(e);
    }
  });
}

const tsctl = (args, timeoutMs) => exec(`${TSCTL} ${args}`, timeoutMs);

/** Runs tsctl, shows a snackbar for errors, returns the result. */
async function run(args, { timeout = 30000, ok = null, quiet = false } = {}) {
  try {
    const r = await tsctl(args, timeout);
    if (r.errno !== 0) {
      const msg = (r.stderr || r.stdout || `exit ${r.errno}`).trim().split('\n').slice(-2).join(' ');
      if (!quiet) toast(T('failed', msg));
    } else if (ok) {
      toast(ok);
    }
    return r;
  } catch (e) {
    if (!quiet) toast(T('failed', e.message || e));
    return { errno: -1, stdout: '', stderr: String(e) };
  }
}

function parseJSON(text) {
  try { return JSON.parse(text); } catch { return null; }
}

/* --------------------------------------------------------------------- UI */

const reducedMotion = window.matchMedia('(prefers-reduced-motion: reduce)');
let haptics = true;
try { haptics = localStorage.getItem('tsx.haptics') !== 'off'; } catch { /* storage optional */ }

function vibrate(pattern = 8) {
  if (!haptics || reducedMotion.matches || document.hidden) return;
  try { navigator.vibrate?.(pattern); } catch { /* unsupported by this host */ }
}

function setOverlay(el, open) {
  el.hidden = !open;
  const blocked = !$('#busy').hidden || !$('#dialog').hidden;
  document.querySelectorAll('header, #banners, #task-banner, main, nav').forEach((node) => { node.inert = blocked; });
  document.body.classList.toggle('blocked', blocked);
}

let toastTimer;
function toast(msg) {
  const el = $('#snackbar');
  el.textContent = msg;
  el.classList.add('show');
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => el.classList.remove('show'), 2600);
}

function confirmDialog(title, bodyHtml, { okText = T('confirm'), cancelText = T('cancel'), danger = false } = {}) {
  return new Promise((resolve) => {
    const scrim = $('#dialog');
    $('#dialog-title').textContent = title;
    $('#dialog-body').innerHTML = bodyHtml;
    const ok = $('#dialog-ok');
    const cancel = $('#dialog-cancel');
    ok.textContent = okText;
    ok.className = `btn ${danger ? 'danger' : 'primary'}`;
    cancel.textContent = cancelText;
    const previous = document.activeElement;
    const escape = (e) => { if (e.key === 'Escape') close(false); };
    const close = (v) => {
      document.removeEventListener('keydown', escape);
      setOverlay(scrim, false);
      previous?.focus({ preventScroll: true });
      ok.onclick = cancel.onclick = scrim.onclick = null;
      resolve(v);
    };
    ok.onclick = () => close(true);
    cancel.onclick = () => close(false);
    scrim.onclick = (e) => { if (e.target === scrim) close(false); };
    document.addEventListener('keydown', escape);
    setOverlay(scrim, true);
    cancel.focus({ preventScroll: true });
  });
}

function busy(text) {
  $('#busy-text').textContent = text || '';
  $('.busy-box').classList.remove('updating');
  $('#transfer').hidden = true;
  $('.spinner').hidden = false;
  setOverlay($('#busy'), !!text);
  if (text) $('.busy-box').focus({ preventScroll: true });
}

async function copyText(text) {
  try {
    await navigator.clipboard.writeText(text);
    toast(T('copied'));
    return;
  } catch { /* fall back below */ }
  const ta = document.createElement('textarea');
  ta.value = text;
  ta.setAttribute('readonly', '');
  ta.style.cssText = 'position:fixed;opacity:0;top:0;left:0';
  document.body.appendChild(ta);
  ta.select();
  let ok = false;
  try { ok = document.execCommand('copy'); } catch { ok = false; }
  ta.remove();
  toast(ok ? T('copied') : T('copy_failed'));
}

async function openUrl(url) {
  if (!/^https:\/\//.test(url)) return;
  if (!HAS_KSU) { window.open(url, '_blank', 'noopener'); return; }
  try {
    const r = await exec(`am start -a android.intent.action.VIEW -d ${q(url)}`);
    if (r.errno || /Error:|Exception/.test(r.stderr + r.stdout)) toast(T('failed_open'));
  } catch { toast(T('failed_open')); }
}

/* ------------------------------------------------------------------ state */

const S = {
  data: null,
  error: null,
  tab: 'overview',
  loading: false,
  loginUrl: '',
  needsRestart: false,
  logs: 'tailscaled',
  logLines: [],
  logShown: [],
  logFilter: 'all',
  logSearch: '',
  logRequest: 0,
  filter: '',
  peerFilter: 'all',
  expandedPeer: '',
  minimized: false,
  settingsKey: '',
  settingsOwner: '',
};

// A poll can be in flight while the user saves a setting. Coalesce reads, but
// always perform one new read *after* a write, even if a poll was underway.
let currentRefresh, refreshQueued = false;
function refresh({ silent = false, force = !silent } = {}) {
  if (!silent) $('#refresh-btn').classList.add('spinning');
  if (S.loading) {
    refreshQueued ||= force;
    return currentRefresh;
  }
  S.loading = true;
  currentRefresh = (async () => {
    do {
      refreshQueued = false;
      try {
        const r = await tsctl('webui-state', 26000);
        const data = parseJSON(r.stdout);
        if (r.errno || !data?.module || !data?.daemon?.state || !data?.config) {
          throw new Error((r.stderr || T('invalid_state')).trim().slice(0, 200));
        }
        if (!['NeedsLogin', 'NoState'].includes(backend(data)) ||
            data.daemon.pid !== S.data?.daemon.pid || data.status?.AuthURL) S.loginUrl = '';
        if (data.daemon.runtime) S.needsRestart = !!data.daemon.runtime.pending?.length;
        else if (!data.daemon.pid) S.needsRestart = false;
        S.data = data;
        S.error = null;
      } catch (e) {
        S.error = e.message || String(e);
      }
    } while (refreshQueued);
  })().finally(() => {
    S.loading = false;
    $('#refresh-btn').classList.remove('spinning');
    render();
  });
  return currentRefresh;
}

const refreshAfterWrite = () => refresh({ silent: true, force: true });

/* ------------------------------------------------------------- derivations */

function overall(d) {
  const ds = d.daemon?.state;
  const bs = d.status?.BackendState;
  const map = {
    stopped: ['muted', 'st_stopped', 'sub_stopped'],
    disabled: ['muted', 'st_disabled', 'sub_disabled'],
    conflict: ['bad', 'st_conflict', 'sub_conflict'],
    unsupervised: ['warn', 'st_unsupervised', 'sub_unsupervised'],
    updating: ['accent', 'st_updating', 'sub_updating'],
    'migration-pending': ['warn', 'st_migration', 'sub_migration'],
    'recovery-required': ['bad', 'st_recovery', 'sub_recovery'],
    crashloop: ['bad', 'st_crashloop', 'sub_crashloop'],
    backoff: ['warn', 'st_backoff', ''],
    starting: ['accent', 'st_starting', ''],
  };
  if (map[ds]) return { tone: map[ds][0], title: T(map[ds][1]), sub: map[ds][2] ? T(map[ds][2]) : '' };
  if (!d.status) return { tone: 'warn', title: T('st_unreachable'), sub: T('sub_unreachable') };
  const self = d.status.Self || {};
  const tailnet = d.status.CurrentTailnet?.Name || '';
  switch (bs) {
    case 'Running':
      return { tone: 'good', title: T('st_connected'), sub: [shortName(self), tailnet].filter(Boolean).join(' · ') };
    case 'NeedsLogin': return { tone: 'warn', title: T('st_needs_login'), sub: '' };
    case 'NeedsMachineAuth': return { tone: 'warn', title: T('st_machine_auth'), sub: '' };
    case 'Stopped': return { tone: 'muted', title: T('st_disconnected'), sub: T('sub_disconnected') };
    default: return { tone: 'accent', title: T('st_connecting'), sub: bs || '' };
  }
}

const daemonRunning = (d) => ['running', 'starting'].includes(d?.daemon?.state) && !!d?.daemon?.pid;
const backend = (d) => d?.status?.BackendState || '';
const peers = (d) => Object.values(d?.status?.Peer || {});
const prefs = (d) => d?.prefs || {};

function loginName(d) {
  const st = d?.status;
  const uid = st?.Self?.UserID;
  return (uid != null && st?.User?.[uid]?.LoginName) || '';
}

/* ----------------------------------------------------------------- render */

function editingIn(tabEl) {
  const a = document.activeElement;
  return !!(a && tabEl.contains(a) && /^(INPUT|SELECT|TEXTAREA)$/.test(a.tagName) && a.id !== 'peer-filter');
}

function render() {
  renderHeader();
  renderBanners();
  if (S.tab === 'overview' && (!editingIn($('#tab-overview')) || !['NeedsLogin', 'NoState'].includes(backend(S.data)))) {
    const key = $('#authkey')?.value || '';
    const active = document.activeElement;
    const action = $('#tab-overview').contains(active) && active.dataset?.action;
    renderOverview();
    if (key && $('#authkey')) $('#authkey').value = key;
    if (action) {
      const replacement = [...$('#tab-overview').querySelectorAll('[data-action]')]
        .find(b => b.dataset.action === action && b.dataset.value === active.dataset.value);
      replacement?.focus({ preventScroll: true });
    }
  }
  if (S.tab === 'devices') renderDevices();
  if (S.tab === 'settings') renderSettings();
  if (!S.error && S.data?.daemon?.state === 'updating' && !pollingUpdate && $('#dialog').hidden && $('#busy').hidden) runUpdate();
  restrictActions();
}

function restrictActions() {
  const blocked = pollingUpdate || !!S.error || S.data?.daemon?.state === 'updating';
  const summary = $('[data-action=summary]');
  const clear = $('[data-action=logs-clear]');
  if (summary) summary.disabled = pollingUpdate;
  if (clear) clear.disabled = blocked;
  const allow = ['copy', 'goto-logs', 'update-logs', 'goto-devices', 'open-repo', 'sources', 'discard-drafts'];
  for (const el of document.querySelectorAll('#tab-overview button, #tab-settings button, #tab-settings select, #tab-settings [role=switch], #banners [data-action=restart]')) {
    if (allow.includes(el.dataset.action) || el.id === 'haptics') continue;
    if (blocked && !el.disabled) {
      el.dataset.blocked = '1';
      el.disabled = true;
    } else if (!blocked && el.dataset.blocked) {
      delete el.dataset.blocked;
      el.disabled = false;
    }
  }
}

const rootName = root => ({ magisk: 'Magisk', kernelsu: 'KernelSU', apatch: 'APatch' })[root] || '';

function renderHeader() {
  const m = S.data?.module;
  // The module revision already includes the bundled version. A quick
  // update can change the binary independently, in which case show both.
  const bundled = m?.tsVersion && String(m.version).startsWith(`v${m.tsVersion}-`);
  $('#subtitle').textContent = m ? [m.version, bundled ? '' : `Tailscale ${m.tsVersion || '?'}`, rootName(m.root)]
    .filter(Boolean).join(' · ') : ' ';
}

function renderBanners() {
  const out = [];
  if (!HAS_KSU) out.push(`<div class="banner">${esc(T('preview'))}</div>`);
  if (S.error) {
    out.push(`<div class="banner bad"><div class="grow">${esc(T('load_failed'))} · ${esc(S.error)} ${S.data ? esc(T('stale')) : ''}</div>
      <button class="btn" data-action="refresh">${esc(T('retry'))}</button></div>`);
  }
  if (S.needsRestart && daemonRunning(S.data) && !pollingUpdate) {
    const keys = S.data.daemon.runtime?.pending || [];
    const fields = { TS_TUN: 'mode', TS_SOCKS5: 'socks5', TS_SOCKS5_ADDR: 'socks5', TS_HTTP_PROXY: 'http_proxy',
      TS_HTTP_PROXY_ADDR: 'http_proxy', TS_PORT: 'port', TS_VERBOSE: 'verbose', TS_NO_LOGS: 'no_logs' };
    const names = [...new Set(keys.map(k => fields[k] ? T(fields[k]) : k))];
    out.push(`<div class="banner warn"><div class="grow">${esc(names.length ? T('pending_items') + ' · ' + names.join(' / ') : T('restart_needed'))}</div>
      <button class="btn primary" data-action="restart">${esc(T('restart_now'))}</button></div>`);
  }
  $('#banners').innerHTML = out.join('');
}

function kvRow(label, value, { copy = false, mono = false } = {}) {
  if (value == null || value === '') return '';
  const cls = mono ? 'mono' : '';
  const v = copy
    ? `<button class="copy val ${cls}" data-action="copy" data-value="${esc(value)}">${esc(value)}</button>`
    : `<span class="val ${cls}">${esc(value)}</span>`;
  return `<div class="kv-row"><span>${esc(label)}</span>${v}</div>`;
}

const DNS_MISSING = /^(?:Tailscale failed to fetch the DNS configuration of your device: )?open \/etc\/resolv\.conf: no such file or directory$/;
const ROUTES_OFF = 'Some peers are advertising routes but --accept-routes is false';

function healthCards(d) {
  const messages = Array.isArray(d.status?.Health) ? d.status.Health.filter(Boolean) : [];
  const dns = messages.some(h => DNS_MISSING.test(h));
  const routesOff = d.prefs?.RouteAll === false && messages.includes(ROUTES_OFF);
  const other = messages.filter(h => !DNS_MISSING.test(h) && !(routesOff && h === ROUTES_OFF));
  const canFix = dns && d.prefs?.CorpDNS === true && daemonRunning(d) && backend(d) === 'Running';
  let html = '';
  if (dns || other.length) {
    html += `<section class="card"><h3>${esc(T('health'))}</h3>
      ${other.length ? `<ul class="list small">${other.map(h => `<li>${esc(h)}</li>`).join('')}</ul>` : ''}
      ${dns ? `<p class="small">${esc(T('dns_missing'))}</p>` : ''}
      ${dns && d.prefs?.CorpDNS === false ? `<p class="small muted">${esc(T('dns_retry'))}</p>` : ''}
      ${canFix ? `<div class="btn-row">${btn('system-dns', T('system_dns'), 'primary')}</div>` : ''}
    </section>`;
  }
  if (routesOff) {
    html += `<section class="card"><h3>${esc(T('routes_off'))}</h3><p class="small muted">${esc(T('routes_help'))}</p></section>`;
  }
  return html;
}

function renderOverview() {
  const el = $('#tab-overview');
  const d = S.data;
  if (!d) { el.innerHTML = ''; return; }
  const o = overall(d);
  const st = d.status;
  const self = st?.Self || {};
  const ips = st?.TailscaleIPs || self.TailscaleIPs || [];
  const ip4 = ips.find((ip) => ip.includes('.'));
  const ip6 = ips.find((ip) => ip.includes(':'));
  const bs = backend(d);
  const running = daemonRunning(d);
  const ds = d.daemon.state;
  const live = d.daemon.runtime;
  const mode = live?.mode || (running ? d.config?.TS_TUN : '');
  const group = peers(d);
  const uptime = d.daemon.startedAt ? fmtDur(d.daemon.now - d.daemon.startedAt) : '';

  const buttons = [];
  if (ds === 'stopped') buttons.push(btn('start', T('start'), 'primary grow'));
  if (running && bs === 'Running') buttons.push(btn('down', T('disconnect'), 'grow'));
  if (running && bs === 'Stopped') buttons.push(btn('up', T('connect'), 'primary grow'));
  if (['crashloop', 'backoff', 'conflict', 'unsupervised', 'recovery-required'].includes(ds) || (running && !st)) {
    buttons.push(btn('goto-logs', T('view_logs'), 'grow'));
  }
  if (!['stopped', 'disabled', 'migration-pending', 'recovery-required', 'updating'].includes(ds)) {
    buttons.push(btn('restart', T('restart'), 'ghost'));
    buttons.push(btn('stop', T('stop'), 'ghost danger'));
  }

  let html = `
    <section class="card connection tone-${o.tone}">
      <div class="status-row">
        <span class="status-dot"></span>
        <div><div class="status-title">${esc(o.title)}</div>${o.sub ? `<div class="status-sub">${esc(o.sub)}</div>` : ''}</div>
        ${mode ? `<span class="mode-badge" aria-label="${esc(T('live_mode'))}">${esc(T(mode === 'userspace-networking' ? 'mode_user' : 'mode_kernel'))}</span>` : ''}
      </div>
      ${bs === 'Running' ? `<div class="kv">
        ${kvRow(T('ipv4'), ip4, { copy: true, mono: true })}
        ${kvRow(T('ipv6'), ip6, { copy: true, mono: true })}
        ${kvRow(T('dns_name'), (self.DNSName || '').replace(/\.$/, ''), { copy: true, mono: true })}
        ${kvRow(T('uptime'), uptime)}
        ${d.daemon.restarts ? kvRow(T('restarts'), String(d.daemon.restarts)) : ''}
        ${group.length ? `<button class="peer-link" data-action="goto-devices"><span>${esc(T('peer_overview'))}</span>
          <span>${esc(T('online_count', group.filter(p => p.Online).length, group.length))} <span aria-hidden="true">›</span></span></button>` : ''}
      </div>` : ''}
      ${!running && d.daemon.lastExit ? `<p class="small muted mono">${esc(d.daemon.lastExit)}</p>` : ''}
      <div class="btn-row">${buttons.join('')}</div>
    </section>`;

  if (running && st && (bs === 'NeedsLogin' || bs === 'NoState')) html += loginCard(st);
  if (running && bs === 'NeedsMachineAuth') {
    html += `<section class="card"><h3>${esc(T('st_machine_auth'))}</h3><p class="muted">${esc(T('machine_auth_desc'))}</p></section>`;
  }

  html += healthCards(d);

  const cfg = d.config || {};
  const socks = live ? live.socks5 : (cfg.TS_SOCKS5 === '1' ? cfg.TS_SOCKS5_ADDR : '');
  const http = live ? live.httpProxy : (cfg.TS_HTTP_PROXY === '1' ? cfg.TS_HTTP_PROXY_ADDR : '');
  if ((socks || http) && (live || running)) {
    html += `<section class="card"><h3>${esc(T(live ? 'live_proxies' : 'proxies'))}</h3><div class="kv">
      ${kvRow('SOCKS5', socks, { copy: true, mono: true })}
      ${kvRow('HTTP', http, { copy: true, mono: true })}
    </div></section>`;
  }

  html += versionCard(d);
  el.innerHTML = html;
}

function btn(action, label, cls = '', extra = '') {
  return `<button class="btn ${cls}" data-action="${action}" ${extra}>${esc(label)}</button>`;
}

function loginCard(st) {
  const url = S.loginUrl || st.AuthURL || '';
  return `<section class="card">
    <h3>${esc(T('login_title'))}</h3>
    <p class="muted">${esc(T('login_desc'))}</p>
    ${url ? `<div class="linkbox">${esc(url)}</div>
      <div class="btn-row">${btn('open-login', T('open_browser'), 'primary grow')}${btn('copy-login', T('copy'))}</div>
      <p class="small muted">${esc(T('login_waiting'))}</p>`
    : `<div class="btn-row">${btn('login', T('get_login_url'), 'primary grow')}</div>`}
    <div class="divider">${esc(T('or_authkey'))}</div>
    <div class="inline">
      <input class="input mono" id="authkey" type="password" aria-label="Auth Key" autocomplete="off" spellcheck="false" placeholder="${esc(T('authkey_ph'))}">
      ${btn('login-key', T('login'))}
    </div>
  </section>`;
}

function versionCard(d) {
  const m = d.module;
  const cv = d.status?.ClientVersion;
  // The cached check may predate a module update, so compare with what runs now.
  const u = !d.updateProxyInvalid && d.update && d.update.track === d.config?.UPDATE_TRACK ? { ...d.update, available: verGt(d.update.latest, m.tsVersion) } : null;
  const rows = [
    kvRow(T('module'), m.version, { mono: true }),
    kvRow(T('tailscale'), m.tsVersion, { mono: true }),
  ];
  if (cv && !cv.RunningLatest && cv.LatestVersion) rows.push(kvRow(T('latest_control'), cv.LatestVersion, { mono: true }));
  if (u && u.latest) rows.push(kvRow(T('latest_pkgs', u.track), u.available ? u.latest : `${u.latest} · ${T('up_to_date')}`, { mono: true }));
  if (u?.checkedAt > 0) rows.push(kvRow(T('last_check'), ago(new Date(u.checkedAt * 1000))));
  const last = d.lastUpdate;
  if (d.updateProxyInvalid) {
    rows.push(`<div class="failure small">${esc(T('proxy_blocked'))}</div>`);
  }
  if (last?.interrupted && d.daemon.state !== 'recovery-required') {
    rows.push(`<div class="failure small">${esc(T('update_interrupted'))}
      ${btn('update-logs', T('view_logs'), 'ghost')}</div>`);
  } else if (last?.ok === false && last.version === m.tsVersion) {
    rows.push(`<div class="failure small"><strong>${esc(T('previous_failure'))}</strong>${failureDetails(last.message)}</div>`);
  }
  if (u?.error && u.error !== last?.message) rows.push(`<div class="failure small">${failureDetails(u.error)}</div>`);
  const buttons = d.updateProxyInvalid ? [] : [btn('check-update', T('check_update'))];
  if (u?.available && u.tlsVerified && !['disabled', 'migration-pending', 'recovery-required', 'updating'].includes(d.daemon.state)) {
    buttons.push(btn('apply-update', T('quick_update', u.latest), 'primary'));
  }
  if (m.backupVersion && !['disabled', 'migration-pending', 'updating'].includes(d.daemon.state)) {
    buttons.push(btn('rollback', T('rollback_to', m.backupVersion), d.daemon.state === 'recovery-required' ? 'primary' : 'ghost'));
  }
  return `<section class="card">
    <div class="version-head"><h3>${esc(T('versions'))}</h3>
      <button class="source-link" data-action="sources">${esc(T('sources'))}<span aria-hidden="true"> ›</span></button>
    </div>
    <div class="kv">${rows.join('')}</div>
    <div class="btn-row">${buttons.join('')}</div>
    <p class="small muted">${esc(T('update_hint'))}</p>
  </section>`;
}

function peerConn(p) {
  if (!p.Online) return p.LastSeen ? T('last_seen', ago(p.LastSeen)) : T('offline');
  if (p.CurAddr) return T('direct');
  if (p.Relay && p.Active) return T('relay', p.Relay);
  return T('idle');
}

function renderDevices() {
  const el = $('#tab-devices');
  const d = S.data;
  if (!d) { el.innerHTML = ''; return; }
  if (!$('#peer-filter')) {
    el.innerHTML = `
      <div class="search">
        <input class="input" id="peer-filter" type="search" autocomplete="off" spellcheck="false"
          aria-label="${esc(T('devices_search'))}" placeholder="${esc(T('devices_search'))}">
        <div class="peer-filters">${['all', 'online', 'offline', 'exit'].map(key =>
          btn('filter-peers', T('peer_' + key), 'chip', `data-filter="${key}"`)).join('')}</div>
      </div>
      <section class="card" id="peer-list"></section>`;
    $('#peer-filter').value = S.filter;
  }
  el.querySelectorAll('[data-filter]').forEach(b => b.setAttribute('aria-pressed', String(b.dataset.filter === S.peerFilter)));
  const st = d.status;
  const list = peers(d).sort((a, b) => Number(!!b.Online) - Number(!!a.Online) || shortName(a).localeCompare(shortName(b)));
  const f = S.filter.trim().toLowerCase();
  const match = (p) => !f || [p.DNSName, p.HostName, p.OS, ...(p.TailscaleIPs || [])]
    .some(v => String(v || '').toLowerCase().includes(f));
  const row = (p, isSelf, index) => {
    const ips = p.TailscaleIPs || [];
    const ip = ips.find(v => v.includes('.')) || ips[0] || '';
    const key = String(p.ID || p.DNSName || ip || p.HostName || index);
    const expanded = key === S.expandedPeer;
    const badges = [
      isSelf ? `<span class="badge good">${esc(T('this_device'))}</span>` : '',
      p.ExitNode ? `<span class="badge">${esc(T('exit_node'))}</span>` : '',
      !p.ExitNode && p.ExitNodeOption ? `<span class="badge">${esc(T('exit_node_option'))}</span>` : '',
    ].join('');
    const sub = [ip, p.OS, isSelf ? '' : peerConn(p)].filter(Boolean).join(' · ');
    return `<div class="peer-wrap${expanded ? ' expanded' : ''}" data-peer="${esc(key)}">
      <div class="peer">
        <button class="peer-main" data-action="toggle-peer" aria-expanded="${expanded}" aria-controls="peer-detail-${index}">
          <span class="dot ${(isSelf ? backend(d) === 'Running' : p.Online) ? 'on' : ''}"></span>
          <span class="peer-label"><span class="peer-name">${esc(shortName(p))}${badges}</span>
          <span class="peer-sub">${esc(sub)}</span></span>
          <svg class="chevron" aria-hidden="true" viewBox="0 0 24 24"><path d="m7 10 5 5 5-5"/></svg>
        </button>
        ${ip ? `<button class="icon-btn" data-action="copy" data-value="${esc(ip)}" aria-label="${esc(T('copy_address', shortName(p)))}">
          <svg viewBox="0 0 24 24"><rect x="8" y="8" width="12" height="12" rx="2"/><path d="M16 8V5a1 1 0 0 0-1-1H5a1 1 0 0 0-1 1v10a1 1 0 0 0 1 1h3"/></svg></button>` : ''}
      </div>
      <div id="peer-detail-${index}" class="peer-detail" ${expanded ? '' : 'hidden'}>
        ${expanded ? [
          kvRow(T('hostname'), p.HostName, { copy: true }),
          kvRow(T('dns_name'), p.DNSName?.replace(/\.$/, ''), { copy: true, mono: true }),
          ...ips.map(addr => kvRow(T(addr.includes(':') ? 'ipv6' : 'ipv4'), addr, { copy: true, mono: true })),
          kvRow(T('peer_system'), p.OS),
        ].join('') : ''}
      </div>
    </div>`;
  };
  const online = list.filter(p => p.Online).length;
  const matches = list.filter(p => match(p) && ({
    all: true, online: p.Online, offline: !p.Online, exit: p.ExitNode || p.ExitNodeOption,
  })[S.peerFilter]);
  const showSelf = S.peerFilter === 'all' && st?.Self && match(st.Self);
  const filtered = f || S.peerFilter !== 'all';
  const root = $('#peer-list');
  const active = document.activeElement;
  const focusedPeer = active.closest('.peer-wrap')?.dataset.peer;
  const html = `<div class="peer-stats small muted" role="status">
    <span>${esc(T('peer_overview'))} · ${esc(T('online_count', online, list.length))}</span>
    ${filtered ? `<span>${esc(T('peer_count', matches.length + Number(!!showSelf)))}</span>` : ''}</div>
    ${showSelf ? row(st.Self, true, 'self') : ''}
    ${matches.map((p, i) => row(p, false, i)).join('')}
    ${!matches.length && !showSelf ? `<div class="empty-state"><p class="muted">${esc(T(filtered ? 'no_matches' : 'no_devices'))}</p>
      ${filtered ? btn('clear-peers', T('clear_filter'), 'ghost') : ''}</div>` : ''}`;
  // Keep focus, selections and expanded rows stable across five-second polls.
  if (html === S.peerMarkup && root.childElementCount) return;
  S.peerMarkup = html;
  root.innerHTML = html;
  if (focusedPeer) {
    const item = [...root.querySelectorAll('.peer-wrap')].find(node => node.dataset.peer === focusedPeer);
    [...(item?.querySelectorAll('button') || [])].find(b =>
      b.dataset.action === active.dataset.action && b.dataset.value === active.dataset.value)?.focus({ preventScroll: true });
  }
}

function sw(id, checked, { disabled = false } = {}) {
  return `<label class="switch"><input type="checkbox" role="switch" id="${id}" ${checked ? 'checked' : ''} ${disabled ? 'disabled' : ''}><span></span></label>`;
}

function field(label, control, help = '', below = '') {
  return `<div class="field">
    <div class="field-head"><div><div class="field-label">${esc(label)}</div>${help ? `<div class="field-help">${esc(help)}</div>` : ''}</div>${control}</div>
    ${below}
  </div>`;
}

// Drafts live only in the current document. Never save proxy URLs, route
// names, account data or auth keys in WebView storage.
function draftInputs() {
  return [...document.querySelectorAll('#tab-settings input:not([type=checkbox]), #tab-settings textarea')]
    .filter(input => input.value !== input.defaultValue);
}

function updateDraftNotice() {
  const notice = $('#draft-notice');
  if (notice) notice.hidden = !draftInputs().length;
}

function renderSettings({ discard = false } = {}) {
  const el = $('#tab-settings');
  const d = S.data;
  if (!d) { el.innerHTML = ''; return; }
  const p = prefs(d);
  const c = d.config || {};
  const m = d.module;
  const tsReady = daemonRunning(d) && !!d.prefs && ['Running', 'Stopped'].includes(backend(d));
  const routes = (p.AdvertiseRoutes || []).filter((r) => r !== '0.0.0.0/0' && r !== '::/0');
  const advertisesExit = (p.AdvertiseRoutes || []).includes('0.0.0.0/0');
  const exitPeers = peers(d).filter(x => (x.ExitNodeOption || x.ExitNode) && x.TailscaleIPs?.length);
  const curExit = exitPeers.find((x) => x.ExitNode || (p.ExitNodeID && x.ID === p.ExitNodeID));
  const dis = !tsReady;
  const userspace = (d.daemon.runtime?.mode || c.TS_TUN) === 'userspace-networking';
  const owner = d.status?.Self?.ID || loginName(d);
  const key = JSON.stringify([tsReady, backend(d), owner, loginName(d), d.status?.CurrentTailnet?.Name,
    shortName(d.status?.Self), userspace, c, d.updateProxyInvalid, m.version, p.Hostname, p.RouteAll, p.CorpDNS, p.ExitNodeID,
    p.ExitNodeAllowLANAccess, p.AdvertiseRoutes, p.ShieldsUp, p.RunWebClient,
    exitPeers.map(x => [x.ID, x.Online, x.ExitNode, shortName(x), x.TailscaleIPs[0]])]);
  if (!discard && key === S.settingsKey) return;
  const drafts = discard ? [] : draftInputs().filter(input =>
    owner === S.settingsOwner || !['hostname', 'adv-routes'].includes(input.id));
  S.settingsKey = key;
  S.settingsOwner = owner;
  const focused = el.contains(document.activeElement) ? document.activeElement : null;

  const tsSection = `
    <div class="section-title">${esc(T('sec_tailscale'))}</div>
    <section class="card">
      ${!tsReady ? `<p class="small muted">${esc(T('need_running'))}</p>` : ''}
      ${field(T('hostname'), '', '', `<div class="inline"><input class="input" id="hostname" value="${esc(p.Hostname || '')}" placeholder="${esc(shortName(d.status?.Self))}" ${dis ? 'disabled' : ''}>${btn('save-hostname', T('save'), '', dis ? 'disabled' : '')}</div>`)}
      ${field(T('exit_node'), '', userspace ? T('exit_node_help') : '', `<div class="inline"><select class="input" id="exit-node" ${dis ? 'disabled' : ''}>
        <option value="">${esc(T('exit_node_none'))}</option>
        ${exitPeers.map((x) => `<option value="${esc((x.TailscaleIPs || [])[0] || '')}" ${x === curExit ? 'selected' : ''}>${esc(shortName(x))}${x.Online ? '' : ` (${esc(T('offline'))})`}</option>`).join('')}
      </select></div>`)}
      ${field(T('allow_lan'), sw('pref-allow-lan', p.ExitNodeAllowLANAccess, { disabled: dis }))}
      ${field(T('accept_routes'), sw('pref-accept-routes', p.RouteAll, { disabled: dis }))}
      ${field(T('accept_dns'), sw('pref-accept-dns', p.CorpDNS, { disabled: dis }), userspace ? '' : T('dns_help'))}
      ${field(T('advertise_exit'), sw('pref-advertise-exit', advertisesExit, { disabled: dis }))}
      ${field(T('advertise_routes'), '', T('advertise_routes_help'), `<div class="inline"><input class="input mono" id="adv-routes" value="${esc(routes.join(','))}" placeholder="192.168.1.0/24" ${dis ? 'disabled' : ''}>${btn('save-routes', T('save'), '', dis ? 'disabled' : '')}</div>`)}
      ${field(T('shields_up'), sw('pref-shields-up', p.ShieldsUp, { disabled: dis }), T('shields_up_help'))}
      ${field(T('webclient'), sw('pref-webclient', p.RunWebClient, { disabled: dis }), T('webclient_help'))}
    </section>`;

  const downloadSection = `
    <section class="card network" id="update-network" tabindex="-1" aria-label="${esc(T('sources'))}">
      <div class="network-intro">
        <svg viewBox="0 0 24 24" aria-hidden="true"><path d="M12 3v12m-5-5 5 5 5-5M4 16v2a3 3 0 0 0 3 3h10a3 3 0 0 0 3-3v-2"/></svg>
        <div><h3>${esc(T('sources'))}</h3><div class="small">${esc(T('sources_blurb'))}</div></div>
      </div>
      ${field(T('track'), `<select class="input" id="sel-UPDATE_TRACK" style="width:auto">${['stable', 'unstable'].map((v) => `<option ${v === c.UPDATE_TRACK ? 'selected' : ''}>${v}</option>`).join('')}</select>`)}
      <div class="field">
        <label class="field-label" for="mirrors">${esc(T('mirrors'))}</label>
        <div class="field-help" id="mirror-help">${esc(T('mirror_help'))}</div>
        <textarea class="input mono" id="mirrors" rows="3" spellcheck="false" autocomplete="off" autocapitalize="off"
          aria-describedby="mirror-help source-errors" placeholder="https://mirror.example.org/tailscale">${esc((c.UPDATE_MIRRORS ?? DEFAULT_MIRROR).split(',').join('\n'))}</textarea>
      </div>
      <div class="field">
        <label class="field-label" for="update-proxy">${esc(T('proxy'))}</label>
        ${d.updateProxyInvalid ? `<div class="failure small" role="alert">${esc(T('proxy_blocked'))}</div>` : ''}
        <div class="field-help" id="proxy-help">${esc(T('update_proxy_help'))}</div>
        <input class="input mono" id="update-proxy" type="url" spellcheck="false" autocomplete="off" autocapitalize="off"
          aria-describedby="proxy-help source-errors" placeholder="socks5h://127.0.0.1:1080" value="${esc(c.UPDATE_PROXY)}">
        <div class="field-help">${esc(T('no_secrets'))}</div>
        ${btn('test-proxy', T('probe'), 'test-proxy')}
        <div id="proxy-result" role="status" hidden></div>
      </div>
      <div id="source-errors" role="alert"></div>
      <div class="btn-row">${btn('reset-sources', T('restore_defaults'), 'ghost')}${btn('save-sources', T('save_sources'), 'primary grow')}</div>
    </section>`;

  const modSection = `
    <div class="section-title">${esc(T('sec_module'))}</div>
    <section class="card">
      ${field(T('socks5'), sw('cfg-TS_SOCKS5', c.TS_SOCKS5 === '1'), T('proxy_help'), `<div class="inline"><input class="input mono" id="addr-TS_SOCKS5_ADDR" value="${esc(c.TS_SOCKS5_ADDR)}">${btn('save-cfg', T('save'), '', 'data-key="TS_SOCKS5_ADDR" data-re="listen"')}</div>`)}
      ${field(T('http_proxy'), sw('cfg-TS_HTTP_PROXY', c.TS_HTTP_PROXY === '1'), '', `<div class="inline"><input class="input mono" id="addr-TS_HTTP_PROXY_ADDR" value="${esc(c.TS_HTTP_PROXY_ADDR)}">${btn('save-cfg', T('save'), '', 'data-key="TS_HTTP_PROXY_ADDR" data-re="listen"')}</div>`)}
      ${field(T('port'), '', T('port_help'), `<div class="inline"><input class="input mono" id="addr-TS_PORT" inputmode="numeric" value="${esc(c.TS_PORT)}">${btn('save-cfg', T('save'), '', 'data-key="TS_PORT" data-re="port"')}</div>`)}
      ${field(T('no_logs'), sw('cfg-TS_NO_LOGS', c.TS_NO_LOGS === '1'), T('no_logs_help'))}
      ${field(T('verbose'), `<select class="input" id="sel-TS_VERBOSE" style="width:auto">${Array.from({ length: 10 }, (_, v) => `<option ${String(v) === c.TS_VERBOSE ? 'selected' : ''}>${v}</option>`).join('')}</select>`)}
      ${field(T('log_limit'), '', T('log_limit_help'), `<div class="inline"><input class="input mono" id="addr-LOG_MAX_KB" inputmode="numeric" value="${esc(c.LOG_MAX_KB)}">${btn('save-cfg', T('save'), '', 'data-key="LOG_MAX_KB" data-re="log-limit"')}</div>`)}
      ${field(T('haptics'), sw('haptics', haptics), T('haptics_help'))}
      ${field(T('desc_status'), sw('cfg-STATUS_IN_DESCRIPTION', c.STATUS_IN_DESCRIPTION === '1'))}
      ${field(T('keep_data'), sw('cfg-KEEP_DATA_ON_UNINSTALL', c.KEEP_DATA_ON_UNINSTALL === '1'), T('keep_data_help'))}
      ${field(T('mode'), `<span class="mono small">${esc(c.TS_TUN)}</span>`, T('mode_help'))}
    </section>`;

  const login = loginName(d);
  const acctSection = login || backend(d) === 'Running' ? `
    <div class="section-title">${esc(T('sec_account'))}</div>
    <section class="card">
      <div class="kv" style="margin-top:0;border-top:0">
        ${kvRow(T('account'), login)}
        ${kvRow(T('tailnet'), d.status?.CurrentTailnet?.Name)}
      </div>
      <div class="btn-row">${btn('logout', T('logout'), 'danger')}</div>
    </section>` : '';

  const about = `
    <div class="section-title">${esc(T('sec_about'))}</div>
    <section class="card">
      <div class="kv" style="margin-top:0;border-top:0">
        ${kvRow('Tailscale XIO', m.version, { mono: true })}
        ${kvRow(T('author'), 'xioFelix')}
        ${kvRow(T('root_impl'), rootName(m.root) || m.root)}
        ${kvRow(T('data_dir'), m.dataDir, { copy: true, mono: true })}
        ${kvRow(T('license'), 'BSD-3-Clause')}
      </div>
      <p class="small muted">${esc(T('about_unofficial'))}</p>
      <div class="btn-row">${btn('open-repo', T('project'))}</div>
    </section>`;

  el.innerHTML = `<div class="banner draft" id="draft-notice" hidden>
    <span class="grow">${esc(T('pending_settings'))}</span>${btn('discard-drafts', T('discard_drafts'), 'ghost')}</div>` +
    tsSection + downloadSection + modSection + acctSection + about;
  el.querySelectorAll('.switch input, .field select, .inline input').forEach((input) => {
    input.setAttribute('aria-label', $('.field-label', input.closest('.field')).textContent);
  });
  for (const draft of drafts) {
    const input = document.getElementById(draft.id);
    if (input) input.value = draft.value;
  }
  updateDraftNotice();
  if (focused?.id) {
    const replacement = document.getElementById(focused.id);
    replacement?.focus({ preventScroll: true });
    if (replacement && focused.selectionStart != null) {
      replacement.setSelectionRange(focused.selectionStart, focused.selectionEnd);
    }
  }
  restrictActions();
}

/* ------------------------------------------------------------------ logs */

// tailscaled 是 Go 程序，而 Android 没有 /etc/localtime，Go 找不到 tzdata，
// 于是它写进日志的时间戳是 UTC；tsctl 自己写的是本地时间。不换算的话两个日志
// 差好几个小时、根本对不上。这里把 tailscaled 的行换成本地时间再显示。
const LOG_TS_RE = /^(\d{4})\/(\d{2})\/(\d{2}) (\d{2}):(\d{2}):(\d{2}) /;
const LOG_RANK = { blank: 0, debug: 0, rate: 1, mark: 2, info: 2, warn: 3, err: 4 };
const LOG_TAG = { err: 'ERR', warn: 'WARN', rate: 'RATE', debug: 'DBG' };
const LOG_ERR_RE = /\b(?:fatal|panic|error|failed|failure)\b|connection refused|permission denied|no such file|timed out|deadline exceeded|i\/o timeout/i;
const LOG_WARN_RE = /\b(?:warn|warning|deprecated|backoff|retrying)\b/i;
const LOG_DBG_RE = /\bdebug\b/i;
// tsctl 自己会写 [INFO] / [WARN] / [ERROR]，有显式级别时直接采信，别再猜。
const LOG_TAG_RE = /\[(TRACE|DEBUG|INFO|WARN|ERROR|FATAL)\]/;
const LOG_TAG_LEVEL = { TRACE: 'debug', DEBUG: 'debug', INFO: 'info', WARN: 'warn', ERROR: 'err', FATAL: 'err' };

function logLevel(line) {
  const s = line.trim();
  if (!s) return 'blank';
  if (s.startsWith('=====')) return 'mark';
  // tailscaled 用 [RATELIMIT] 表示"这条已经刷过太多次、先不重复写"。它只是噪音，
  // 里面往往带着原始错误文本，所以要在错误判断之前拦下来。
  if (s.includes('[RATELIMIT]')) return 'rate';
  const tag = LOG_TAG_RE.exec(s);
  if (tag) return LOG_TAG_LEVEL[tag[1]];
  if (LOG_ERR_RE.test(s)) return 'err';
  if (LOG_WARN_RE.test(s)) return 'warn';
  if (LOG_DBG_RE.test(s)) return 'debug';
  return 'info';
}

function logLocalTime(line) {
  const m = LOG_TS_RE.exec(line);
  if (!m) return line;
  const d = new Date(Date.UTC(+m[1], +m[2] - 1, +m[3], +m[4], +m[5], +m[6]));
  const p = (n) => String(n).padStart(2, '0');
  const stamp = `${p(d.getMonth() + 1)}/${p(d.getDate())} ${p(d.getHours())}:${p(d.getMinutes())}:${p(d.getSeconds())}`;
  return `${stamp} ${line.slice(m[0].length)}`;
}

// tsctl writes "YYYY-MM-DD HH:MM:SS [LEVEL] ..." in local time.
const TSCTL_TS_RE = /^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2} /;

/**
 * Splits the log into records. Go's log package writes one record as several
 * lines and only the first carries a timestamp, so the continuation lines are
 * folded back into their record: otherwise a single failed dial shows up as
 * three rows, is counted three times and gets filtered on its own.
 */
function logEntries() {
  const out = [];
  for (const raw of S.logLines) {
    const text = S.logs === 'tailscaled' ? logLocalTime(raw) : raw;
    const starts = LOG_TS_RE.test(raw) || TSCTL_TS_RE.test(raw) || raw.startsWith('=====');
    if (!starts && out.length) {
      out[out.length - 1].text += `\n${text}`;
      out[out.length - 1].raw += `\n${raw}`;
      continue;
    }
    out.push({ raw, text, lv: logLevel(text.split('\n')[0]) });
  }
  return out;
}

// Keep the original records, severity counts and clipboard order intact.
// Only group this exact Linux netmon diagnostic, never other netlink failures.
const RULE_PARSE_ERROR = 'monitor: ip rule deleted; failed to parse netlink message: invalid route message attributes: netlink: attribute 20 is not a uint8; length: 8';

function logRows(rows) {
  const line = r => `<div class="logline lv-${r.lv}"><span class="lvtag">${LOG_TAG[r.lv] || ''}</span><span class="lvtext">${esc(r.text) || '&nbsp;'}</span></div>`;
  const repeated = S.logs === 'tailscaled' ? rows.filter(r =>
    r.lv === 'err' && r.text.replace(/^\d\d\/\d\d \d\d:\d\d:\d\d /, '') === RULE_PARSE_ERROR) : [];
  if (repeated.length < 2) return rows.map(line).join('');
  const grouped = new Set(repeated);
  const details = `<details class="log-group"><summary>${esc(T('netlink_group', repeated.length))}</summary>
    <p class="small muted">${esc(T('netlink_note'))}</p>${repeated.map(line).join('')}</details>`;
  const last = repeated[repeated.length - 1];
  return rows.map(r => r === last ? details : grouped.has(r) ? '' : line(r)).join('');
}

function paintLogs() {
  const box = $('#logbox');
  const bar = $('#logbar');
  if (!box || !bar) return;

  const query = S.logSearch.trim().toLowerCase();
  const rows = logEntries().filter(r => !query || r.text.toLowerCase().includes(query) || r.raw.toLowerCase().includes(query));
  const atLeast = (min) => rows.filter((r) => LOG_RANK[r.lv] >= min).length;

  const chips = [
    { id: 'all', label: T('logs_all'), n: rows.length },
    { id: 'warn', label: T('logs_warn'), n: atLeast(3) },
    { id: 'err', label: T('logs_err'), n: atLeast(4) },
  ];
  const focus = document.activeElement.dataset.level;
  bar.innerHTML = chips.map((c) => `<button class="lchip${S.logFilter === c.id ? ' active' : ''}${c.id === 'err' && c.n ? ' alert' : ''}" aria-pressed="${S.logFilter === c.id}" data-action="logs-filter" data-level="${c.id}">${esc(c.label)}<b>${c.n}</b></button>`).join('');

  if (focus) $(`[data-level="${focus}"]`, bar)?.focus({ preventScroll: true });

  const min = S.logFilter === 'err' ? 4 : S.logFilter === 'warn' ? 3 : 0;
  const shown = rows.filter((r) => LOG_RANK[r.lv] >= min);
  S.logShown = shown.map((r) => r.raw);

  $('[data-action=logs-copy]').disabled = !shown.length;
  const scroll = box.scrollTop;
  const expanded = !!$('.log-group[open]', box);
  const message = S.logError || T(query ? 'logs_no_matches' : 'logs_empty');
  const atBottom = box.scrollHeight - box.scrollTop - box.clientHeight < 80;
  box.innerHTML = shown.length
    ? logRows(shown)
    : `<div class="empty-state muted">${esc(message)}</div>`;
  if (expanded && $('.log-group', box)) $('.log-group', box).open = true;
  box.scrollTop = atBottom ? box.scrollHeight : scroll;
}

async function renderLogs() {
  const el = $('#tab-logs');
  const source = S.logs;
  const request = ++S.logRequest;
  S.logError = '';
  S.logLines = [];
  S.logShown = [];
  const tzNote = S.logs === 'tailscaled' ? `<p class="lognote">${esc(T('logs_tz'))}</p>` : '';
  if (el.dataset.source !== source) {
    el.dataset.source = source;
    el.innerHTML = `
    <section class="card">
      <div class="field-head">
        <div class="segmented">
          <button data-action="logs-which" data-which="tailscaled" aria-pressed="${source === 'tailscaled'}" class="${S.logs === 'tailscaled' ? 'active' : ''}">tailscaled</button>
          <button data-action="logs-which" data-which="tsctl" aria-pressed="${source === 'tsctl'}" class="${S.logs === 'tsctl' ? 'active' : ''}">tsctl</button>
        </div>
        <div>
          <button class="icon-btn" data-action="logs-copy" aria-label="${esc(T('logs_copy'))}" disabled><svg viewBox="0 0 24 24"><rect x="8" y="8" width="12" height="12" rx="2"/><path d="M16 8V5a1 1 0 0 0-1-1H5a1 1 0 0 0-1 1v10a1 1 0 0 0 1 1h3"/></svg></button>
          <button class="icon-btn" data-action="logs-load" aria-label="${esc(T('logs_refresh'))}"><svg viewBox="0 0 24 24"><path d="M20 12a8 8 0 1 1-2.34-5.66M20 4v5h-5"/></svg></button>
        </div>
      </div>
      <input id="log-search" class="input" type="search" aria-label="${esc(T('logs_search'))}" placeholder="${esc(T('logs_search'))}" spellcheck="false" autocomplete="off">
      <div class="logbar" id="logbar"></div>
      <div class="logbox" id="logbox" tabindex="0" aria-label="${source}">…</div>
      ${tzNote}
      <p class="lognote">${esc(T('logs_notice'))}</p>
      <div class="btn-row">${btn('summary', T('summary'), 'grow')}${btn('logs-clear', T('logs_clear'), 'ghost danger')}</div>
    </section>`;
  }
  $('#log-search').value = S.logSearch;
  $('#logbox').setAttribute('aria-busy', 'true');
  $('[data-action=logs-copy]').disabled = true;
  $('[data-action=logs-load]').classList.add('spinning');
  restrictActions();
  const r = await run(`logs ${source} 600`, { quiet: true });
  if (request !== S.logRequest) return;
  $('#logbox').setAttribute('aria-busy', 'false');
  $('[data-action=logs-load]').classList.remove('spinning');
  if (r.errno) S.logError = T('logs_error');
  const text = r.errno ? '' : r.stdout.replace(/\r?\n$/, '');
  S.logLines = text && text !== '(empty)' ? text.split('\n') : [];
  paintLogs();
}

/* ---------------------------------------------------------------- actions */

const after = async (r, okMsg) => {
  if (r.errno === 0 && okMsg) toast(okMsg);
  await refreshAfterWrite();
};

const setPref = async (flag, value) => {
  const r = await run(`ts set ${q(`--${flag}=${value}`)}`, { timeout: 30000, ok: T('applied') });
  await refreshAfterWrite();
  return r;
};

const setConfig = async (key, value) => {
  const daemonSetting = key.startsWith('TS_');
  const ok = daemonSetting && S.data?.daemon.state === 'stopped' ? T('saved_while_stopped') : T('saved');
  const r = await run(`config set ${key} ${q(value)}`, { ok });
  if (r.errno === 0 && daemonSetting && daemonRunning(S.data)) S.needsRestart = true;
  await refreshAfterWrite();
  return r;
};

/* A quick update downloads ~40 MB and then restarts the daemon. That is far
 * longer than a WebUI shell call can be trusted to survive: the manager app may
 * be frozen or killed together with the child it spawned. So the work runs in a
 * detached worker (`--detach`) and this page only polls its progress. */
let pollingUpdate = false;

function formatBytes(bytes) {
  if (bytes < 1024) return `${bytes} B`;
  if (bytes < 1048576) return `${(bytes / 1024).toFixed(1)} KiB`;
  return `${(bytes / 1048576).toFixed(1)} MiB`;
}

function showProgress({ phase, elapsed, version, download }) {
  const label = T(I18N.en[`phase_${phase}`] ? `phase_${phase}` : 'phase_start');
  const title = $('#busy-text');
  if (title.textContent !== label) title.textContent = label;
  $('.spinner').hidden = true;
  $('.busy-box').classList.add('updating');
  $('#transfer').hidden = false;
  const bar = $('#progress');
  const known = download?.total > 0 && Number.isFinite(download.bytes) && download.bytes <= download.total;
  bar.classList.toggle('unknown', !known);
  if (known) {
    const ratio = download.bytes / download.total;
    const percent = Math.floor(100 * ratio);
    bar.setAttribute('aria-valuenow', percent);
    bar.style.setProperty('--fraction', ratio);
    $('#percent').textContent = `${percent}%`;
  } else {
    bar.removeAttribute('aria-valuenow');
    $('#percent').textContent = '';
  }
  const size = Number.isFinite(download?.bytes) ? formatBytes(download.bytes) + (known ? ` / ${formatBytes(download.total)}` : '') : '';
  const retry = download?.attempt > 1 ? T('attempt', download.attempt, download.tries) : '';
  const source = download?.source || '';
  const origin = /^mirror[1-3]$/.test(source) ? T('mirror', source.slice(-1)) :
    ['primary', 'alternate'].includes(source) ? T(source) : '';
  $('#transfer-title').textContent = [`Tailscale ${version || ''}`, origin].filter(Boolean).join(' · ');
  $('#transfer-retry').textContent = retry;
  $('#transfer-size').textContent = size;
  $('#transfer-elapsed').textContent = elapsed == null ? '' : T('elapsed', elapsed);
  $('#task-label').textContent = [label, known ? $('#percent').textContent : size].filter(Boolean).join(' · ');
  $('#task-banner').style.setProperty('--task-percent', known ? `${100 * download.bytes / download.total}%` : '0%');
}

function minimizeProgress(minimized) {
  if (!pollingUpdate) return;
  S.minimized = minimized;
  $('#task-banner').hidden = !minimized;
  setOverlay($('#busy'), !minimized);
  const control = minimized ? $('[data-action=expand-progress]') : $('[data-action=minimize-progress]');
  control.focus({ preventScroll: true });
  if (minimized) control.scrollIntoView({ block: 'nearest' });
}

function failureDetails(message) {
  const code = /curl (\d+):/.exec(message)?.[1];
  const hint = /via proxy/.test(message) ? 'proxy_hint' : message === 'checksum mismatch' ? 'err_hash' : ({
    6: 'err_network', 7: 'err_network', 22: 'err_http', 23: 'err_storage',
    28: 'err_timeout', 35: 'err_tls', 60: 'err_tls', 77: 'err_tls',
  })[code];
  return `${hint ? `<p>${esc(T(hint))}</p>` : ''}<p class="diagnostic">${esc(message)}</p>`;
}

async function showFailure(title, message) {
  vibrate([18, 45, 18]);
  const logs = await confirmDialog(title, failureDetails(message), {
    okText: T('view_logs'), cancelText: T('close'),
  });
  if (logs) openUpdateLogs();
}

function openUpdateLogs() {
  S.logs = 'tsctl';
  S.logFilter = 'all';
  S.logSearch = '';
  switchTab('logs');
}

function lastJson(r) {
  return parseJSON(r.stdout.trim().split('\n').pop());
}

// A healthy worker can spend 15 minutes on each download attempt. Only
// time out on missing or unreadable status, never on a live transfer.
async function awaitUpdate() {
  const startedAt = Date.now();
  let misses = 0;
  for (;;) {
    await new Promise((resolve) => setTimeout(resolve, 1000));
    if (document.hidden) {
      await new Promise(resolve => document.addEventListener('visibilitychange', resolve, { once: true }));
    }
    const r = await run('update status --json', { timeout: 10000, quiet: true });
    const j = lastJson(r);
    if (typeof j?.running !== 'boolean') {
      if (++misses < 3) continue;
      return { ok: false, message: [T('err_status'), r.stderr].filter(Boolean).join(' ') };
    }
    misses = 0;
    if (j.running) {
      showProgress(j);
      continue;
    }
    if (j.result) return j.result;
    if (['interrupted', 'failed'].includes(j.phase)) return { ok: false, message: T('update_interrupted') };
    if (Date.now() - startedAt >= 15000) return { ok: false, message: T('update_not_started') };
  }
}

// With no command, attach to a worker started before the page opened.
async function runUpdate(args, version) {
  if (pollingUpdate) return;
  pollingUpdate = true;
  S.minimized = false;
  restrictActions();
  busy(T('phase_start'));
  showProgress({ phase: 'start', version });
  $('[data-action=minimize-progress]').focus({ preventScroll: true });
  let result;
  try {
    if (args) {
      const r = await run(args, { timeout: 20000, quiet: true });
      const j = lastJson(r);
      if (!j?.started) result = { ok: false, message: j?.message || r.stderr || T('update_not_started') };
    }
    if (!result) result = await awaitUpdate();
    await refreshAfterWrite();
  } finally {
    $('#task-banner').hidden = true;
    S.minimized = false;
    busy();
    pollingUpdate = false;
    renderBanners();
    restrictActions();
  }
  if (result.ok) {
    vibrate(18);
    toast(`${T('done')} · ${result.message}`);
  } else {
    await showFailure(T('update_failed'), result.message || T('update_interrupted'));
  }
}

function validEndpoint(value, proxy) {
  const match = /^(https?|socks5h?):\/\/([a-z0-9.-]+)(?::([0-9]{1,5}))?([/a-z0-9._-]*)$/i.exec(value);
  if (!match || value.length > 256) return false;
  const [, scheme, host, port, path] = match;
  if (/^[.-]|[.-]$|\.\./.test(host) || (port && (port.startsWith('0') || +port > 65535))) return false;
  if (proxy) return !!port && !path && scheme === scheme.toLowerCase();
  return scheme === 'https' && (!path || path.startsWith('/')) && !/\/(\.{1,2}\/|\/)|\.tgz\/$/i.test(path + '/');
}

function sourceError(input, message) {
  input.classList.add('invalid');
  input.setAttribute('aria-invalid', 'true');
  $('#source-errors').textContent = message;
  input.focus();
}

async function testProxy() {
  const input = $('#update-proxy');
  const value = input.value.trim();
  if (!validEndpoint(value, true)) {
    sourceError(input, T('proxy_invalid'));
    return false;
  }
  const result = $('#proxy-result');
  result.hidden = true;
  delete result.dataset.verified;
  busy(T('probing'));
  const r = await run(`update test-proxy ${q(value)} --json`, { timeout: 25000, quiet: true });
  busy();
  const j = lastJson(r);
  const ok = r.errno === 0 && j?.ok === true;
  result.className = ok ? 'success' : 'failure';
  if (ok) {
    result.dataset.verified = String(Date.now());
    const alternate = j.source === 'alternate';
    result.textContent = [T('probe_ok', T(alternate ? 'alternate' : 'primary'), j.ms),
      alternate ? T('probe_alt') : ''].filter(Boolean).join(' ');
  } else {
    const reason = j?.reason;
    const key = ['storage', 'tls'].includes(reason) ? `err_${reason}` : `probe_${reason}`;
    const details = [j?.curl && `curl ${j.curl}`, j?.connect >= 400 && `CONNECT ${j.connect}`,
      j?.http >= 400 && `HTTP ${j.http}`].filter(Boolean).join(' · ');
    result.textContent = [T('probe_failed'), T(I18N.en[key] ? key : 'probe_bridge'), details].filter(Boolean).join(' · ');
    vibrate([18, 45, 18]);
  }
  result.hidden = false;
  const actions = $('#update-network .btn-row');
  const available = innerHeight - $('nav').offsetHeight - $('header').offsetHeight - 32;
  const bothFit = actions.getBoundingClientRect().bottom - result.getBoundingClientRect().top < available;
  (bothFit ? actions : result).scrollIntoView({ block: 'nearest' });
  return ok;
}

function confirmListener(address) {
  if (/^(?:localhost|127\.\d+\.\d+\.\d+|\[::1\]):/.test(address)) return true;
  return confirmDialog(T('expose_title'), `<p>${esc(T('expose_confirm', address))}</p>`, { danger: true });
}

async function saveInput(input, value, save) {
  const before = input.value;
  const id = input.id;
  const result = await save();
  const current = document.getElementById(id);
  if (!result.errno && current && current.value === before) {
    current.value = current.defaultValue = value;
  }
  updateDraftNotice();
}

const actions = {
  refresh() {
    if (S.tab === 'logs') renderLogs();
    return refresh();
  },
  'minimize-progress': () => minimizeProgress(true),
  'expand-progress': () => minimizeProgress(false),
  async start() { busy(T('start')); const r = await run('start', { timeout: 40000 }); busy(); await after(r); },
  async stop() {
    if (!(await confirmDialog(T('stop'), `<p>${esc(T('stop_confirm'))}</p>`, { danger: true, okText: T('stop') }))) return;
    busy(T('stop'));
    const r = await run('stop', { timeout: 60000 });
    busy();
    await after(r);
  },
  async restart() {
    busy(T('restart'));
    const r = await run('restart', { timeout: 60000 });
    busy();
    if (r.errno === 0) S.needsRestart = false;
    await after(r);
  },
  async up() { busy(T('connect')); const r = await run('up', { timeout: 70000 }); busy(); await after(r); },
  async down() { busy(T('disconnect')); const r = await run('down', { timeout: 70000 }); busy(); await after(r); },
  'goto-logs': () => switchTab('logs'),
  'update-logs': openUpdateLogs,
  'goto-devices'() {
    S.peerFilter = 'all';
    S.filter = '';
    if ($('#peer-filter')) $('#peer-filter').value = '';
    switchTab('devices');
  },
  'toggle-peer'(el) {
    const id = el.closest('.peer-wrap').dataset.peer;
    S.expandedPeer = id === S.expandedPeer ? '' : id;
    renderDevices();
  },
  'filter-peers'(el) { S.peerFilter = el.dataset.filter; renderDevices(); },
  'clear-peers'() {
    S.filter = '';
    S.peerFilter = 'all';
    S.expandedPeer = '';
    $('#peer-filter').value = '';
    renderDevices();
    $('#peer-filter').focus();
  },
  async 'discard-drafts'() {
    if (await confirmDialog(T('discard_drafts'), `<p>${esc(T('discard_confirm'))}</p>`, { danger: true })) {
      renderSettings({ discard: true });
    }
  },
  async 'system-dns'() {
    if (!(await confirmDialog(T('system_dns'), `<p>${esc(T('dns_confirm'))}</p>`))) return;
    busy(T('system_dns'));
    try { await setPref('accept-dns', 'false'); } finally { busy(); }
  },
  async login() {
    busy(T('get_login_url'));
    const r = await run('login --json', { timeout: 45000 });
    busy();
    const j = parseJSON(r.stdout);
    if (j?.authUrl) S.loginUrl = j.authUrl;
    else if (j?.message) toast(j.message);
    await refreshAfterWrite();
  },
  'open-login': () => openUrl(S.loginUrl || S.data?.status?.AuthURL || ''),
  'copy-login': () => copyText(S.loginUrl || S.data?.status?.AuthURL || ''),
  async 'login-key'() {
    const inp = $('#authkey');
    const key = (inp?.value || '').trim();
    if (!inp) return;
    if (!RE.authkey.test(key)) return invalidField(inp, T('invalid'));
    inp.value = '';
    busy(T('login'));
    const r = await exec(`printf '%s\\n' ${q(key)} | ${TSCTL} login --authkey-stdin --json`, 120000).catch((e) => ({ errno: -1, stdout: '', stderr: String(e) }));
    busy();
    const j = parseJSON(r.stdout);
    if (r.errno !== 0) toast(T('failed', j?.message || r.stderr || r.errno));
    await refreshAfterWrite();
  },
  async logout() {
    if (!(await confirmDialog(T('logout'), `<p>${esc(T('logout_confirm'))}</p>`, { danger: true, okText: T('logout') }))) return;
    const r = await run('logout', { timeout: 30000 });
    S.loginUrl = '';
    await after(r, T('done'));
  },
  copy: (el) => copyText(el.dataset.value || ''),
  'open-repo': () => openUrl(REPO_URL),
  sources() {
    switchTab('settings');
    const card = $('#update-network');
    card.focus({ preventScroll: true });
    card.scrollIntoView({ block: 'start', behavior: reducedMotion.matches ? 'instant' : 'smooth' });
  },
  'test-proxy': testProxy,
  'reset-sources'() {
    $('#mirrors').value = DEFAULT_MIRROR;
    $('#update-proxy').value = '';
    for (const input of [$('#mirrors'), $('#update-proxy')]) input.dispatchEvent(new Event('input', { bubbles: true }));
  },
  async 'save-sources'() {
    const box = $('#mirrors');
    const input = $('#update-proxy');
    const mirrors = box.value.split('\n').map((v) => v.trim().replace(/\/$/, '')).filter(Boolean);
    const proxy = input.value.trim();
    if (mirrors.length > 3 || new Set(mirrors).size !== mirrors.length ||
        mirrors.some((v) => !validEndpoint(v, false) || v === 'https://pkgs.tailscale.com')) {
      sourceError(box, T('mirror_invalid'));
      return;
    }
    if (proxy && !validEndpoint(proxy, true)) { sourceError(input, T('proxy_invalid')); return; }
    if (!proxy && S.data.updateProxyInvalid &&
        !(await confirmDialog(T('proxy_clear'), `<p>${esc(T('proxy_clear_body'))}</p>`))) return;
    const verified = Number($('#proxy-result').dataset.verified || 0);
    if (proxy && proxy !== S.data.config.UPDATE_PROXY && Date.now() - verified > 30000 && !(await testProxy())) {
      const detail = $('#proxy-result').textContent.replace(`${T('probe_failed')} · `, '');
      if (!(await confirmDialog(T('probe_failed'), `<p>${esc(detail)}</p><p>${esc(T('probe_unsaved'))}</p>`,
        { danger: true, okText: T('save_anyway') }))) return;
    }
    busy(T('save_sources'));
    const r = await run(`config set UPDATE_MIRRORS ${q(mirrors.join(','))} UPDATE_PROXY ${q(proxy)}`, { quiet: true });
    busy();
    if (r.errno !== 0) { $('#source-errors').textContent = T('failed', r.stderr || r.errno); return; }
    box.value = box.defaultValue = mirrors.join('\n');
    input.value = input.defaultValue = proxy;
    updateDraftNotice();
    toast(T('source_saved'));
    await refreshAfterWrite();
  },
  async 'check-update'() {
    busy(T('check_update'));
    const r = await run('update check --json', { timeout: 60000, quiet: true });
    const j = lastJson(r);
    await refreshAfterWrite();
    busy();
    if (j?.error || r.errno !== 0 || typeof j?.available !== 'boolean') {
      await showFailure(T('check_failed'), j?.error || r.stderr || T('load_failed'));
    } else if (!j.available) toast(T('up_to_date'));
  },
  async 'apply-update'() {
    const u = S.data?.update;
    if (!u?.tlsVerified || !u.latest || !verGt(u.latest, S.data.module.tsVersion)) return;
    const body = `<p>${esc(T('update_confirm_body', u.latest))}</p>`;
    if (!(await confirmDialog(T('update_confirm_title'), body))) return;
    await runUpdate(`update apply ${q(u.latest)} --detach --json`, u.latest);
  },
  async rollback() {
    const v = S.data?.module?.backupVersion;
    if (!v || !(await confirmDialog(T('rollback_to', v), `<p>${esc(T('rollback_confirm', v))}</p>`))) return;
    await runUpdate('rollback --detach --json', v);
  },
  async 'save-hostname'() {
    const inp = $('#hostname');
    const v = inp.value.trim();
    if (v && !RE.hostname.test(v)) return invalidField(inp, T('invalid'));
    await saveInput(inp, v, () => setPref('hostname', v));
  },
  async 'save-routes'() {
    const inp = $('#adv-routes');
    const v = inp.value.split(',').map(s => s.trim()).join(',');
    if (v && !v.split(',').every(validRoute)) return invalidField(inp, T('bad_routes'));
    await saveInput(inp, v, () => setPref('advertise-routes', v));
  },
  async 'save-cfg'(el) {
    const key = el.dataset.key;
    const inp = $(`#addr-${key}`);
    const v = inp.value.trim();
    const listen = el.dataset.re === 'listen';
    if (listen) {
      if (!validListener(v)) return invalidField(inp, T('bad_listen'));
    } else if (el.dataset.re === 'log-limit') {
      if (!/^[1-9]\d{1,5}$/.test(v) || +v < 64 || +v > 102400) return invalidField(inp, T('bad_log_limit'));
    } else if (!RE.port.test(v) || Number(v) > 65535) {
      return invalidField(inp, T('bad_port'));
    }
    if (listen && v !== S.data.config[key] && !(await confirmListener(v))) return;
    await saveInput(inp, v, () => setConfig(key, v));
  },
  async 'logs-which'(el) { S.logs = el.dataset.which; await renderLogs(); },
  'logs-load': () => renderLogs(),
  'logs-filter'(el) { S.logFilter = el.dataset.level; paintLogs(); },
  'logs-copy': () => copyText(S.logShown.join('\n')),
  async summary() {
    busy(T('summary'));
    const r = await run('doctor --summary', { quiet: true });
    busy();
    const summary = r.stdout.trim();
    // An older tsctl ignores --summary and prints full local diagnostics.
    if (r.errno || !summary.startsWith('Tailscale XIO · build ') || summary.split('\n').length !== 6) {
      toast(T('invalid_state'));
      return;
    }
    const body = `<p>${esc(T('summary_help'))}</p><pre class="summary-text">${esc(summary)}</pre>`;
    if (await confirmDialog(T('summary'), body, { okText: T('summary_copy'), cancelText: T('close') })) {
      await copyText(summary);
    }
  },
  async 'logs-clear'() {
    if (!(await confirmDialog(T('logs_clear'), `<p>${esc(T('logs_clear_all'))}</p>`, { danger: true }))) return;
    await run('logs clear', { ok: T('done') });
    await renderLogs();
  },
};

const PREF_SWITCHES = {
  'pref-allow-lan': 'exit-node-allow-lan-access',
  'pref-accept-routes': 'accept-routes',
  'pref-accept-dns': 'accept-dns',
  'pref-advertise-exit': 'advertise-exit-node',
  'pref-shields-up': 'shields-up',
  'pref-webclient': 'webclient',
};

async function onChange(e) {
  const t = e.target;
  if (!t.id) return;
  if (t.id === 'haptics') {
    haptics = t.checked;
    try { localStorage.setItem('tsx.haptics', haptics ? 'on' : 'off'); } catch { /* session only */ }
    vibrate();
    return;
  }
  if (!t.matches('select, [role=switch]')) return;
  vibrate();
  const isSwitch = t.type === 'checkbox';
  const previous = isSwitch ? !t.checked : [...t.options].find(o => o.defaultSelected)?.value || '';
  let saved = false;
  t.disabled = true;
  try {
    if (PREF_SWITCHES[t.id]) {
      saved = !(await setPref(PREF_SWITCHES[t.id], t.checked ? 'true' : 'false')).errno;
    } else if (t.id === 'exit-node') {
      saved = !(await setPref('exit-node', t.value)).errno;
    } else if (t.id.startsWith('cfg-')) {
      const key = t.id.slice(4);
      if (key === 'KEEP_DATA_ON_UNINSTALL' && !t.checked &&
          !(await confirmDialog(T('wipe_title'), `<p>${esc(T('wipe_confirm'))}</p>`, { danger: true }))) return;
      if (['TS_SOCKS5', 'TS_HTTP_PROXY'].includes(key) && t.checked &&
          !(await confirmListener(S.data.config[key + '_ADDR']))) return;
      saved = !(await setConfig(key, t.checked ? '1' : '0')).errno;
    } else if (t.id.startsWith('sel-')) {
      saved = !(await setConfig(t.id.slice(4), t.value)).errno;
    }
  } finally {
    if (!saved) {
      if (isSwitch) t.checked = previous;
      else t.value = previous;
    } else if (!isSwitch) {
      for (const option of t.options) option.defaultSelected = option.selected;
    }
    t.disabled = false;
    restrictActions();
  }
}

function switchTab(tab) {
  S.tab = tab;
  if (tab !== 'overview' && $('#authkey')) $('#authkey').value = '';
  document.querySelectorAll('[data-nav]').forEach((b, index) => {
    const selected = b.dataset.nav === tab;
    if (selected) b.parentElement.style.setProperty('--selected', index);
    b.classList.toggle('active', selected);
    b.tabIndex = selected ? 0 : -1;
    b.setAttribute('aria-selected', String(selected));
  });
  document.querySelectorAll('.tab').forEach((s) => { s.hidden = s.dataset.tab !== tab; });
  window.scrollTo(0, 0);
  if (tab === 'settings') renderSettings();
  else if (tab === 'logs') renderLogs();
  else render();
  if (tab !== 'logs' && !pollingUpdate) refresh({ silent: true });
}

/* ------------------------------------------------------------------- mock */
// Sample data for previewing the page in a desktop browser.

const Mock = {
  state: null,
  init() {
    const now = Math.floor(Date.now() / 1000);
    const iso = (s) => new Date(Date.now() - s * 1000).toISOString();
    const peer = (id, name, os, ip, extra = {}) => ({
      ID: id, HostName: name, DNSName: `${name}.tail1234.ts.net.`, OS: os, TailscaleIPs: [ip, `fd7a:115c:a1e0::${+id.slice(1) + 1}`],
      Online: true, Active: false, CurAddr: '', Relay: 'hkg', ExitNode: false, ExitNodeOption: false, LastSeen: '0001-01-01T00:00:00Z', ...extra,
    });
    this.state = {
      module: { id: MODID, version: 'v1.106.4-r1', versionCode: 2026120601, tsVersion: '1.106.4', backupVersion: '', root: 'magisk', modDir: `/data/adb/modules/${MODID}`, dataDir: `/data/adb/${MODID}`, socket: `/data/adb/${MODID}/run/tailscaled.sock` },
      daemon: { state: 'running', pid: 4242, supervisorPid: 4240, startedAt: now - 9240, restarts: 0, lastExit: '', now },
      config: { TS_TUN: 'userspace-networking', TS_PORT: '41641', TS_SOCKS5: '0', TS_SOCKS5_ADDR: '127.0.0.1:1055', TS_HTTP_PROXY: '0', TS_HTTP_PROXY_ADDR: '127.0.0.1:1056', TS_NO_LOGS: '1', TS_VERBOSE: '0', TS_EXTRA_ARGS: '', UPDATE_TRACK: 'stable', UPDATE_MIRRORS: DEFAULT_MIRROR, UPDATE_PROXY: '', STATUS_IN_DESCRIPTION: '1', KEEP_DATA_ON_UNINSTALL: '1', LOG_MAX_KB: '1024' },
      status: {
        Version: '1.106.4-t495fc46e0', BackendState: 'Running', AuthURL: '', TailscaleIPs: ['100.101.102.103', 'fd7a:115c:a1e0::1'],
        Self: { ID: 'n0', HostName: 'demo-phone', DNSName: 'demo-phone.tail1234.ts.net.', OS: 'linux', UserID: 1, TailscaleIPs: ['100.101.102.103', 'fd7a:115c:a1e0::1'], Online: true },
        Health: [], MagicDNSSuffix: 'tail1234.ts.net', CurrentTailnet: { Name: 'demo@example.org', MagicDNSSuffix: 'tail1234.ts.net' },
        User: { 1: { LoginName: 'demo@example.org' } },
        Peer: {
          a: peer('n1', 'iphone', 'iOS', '100.88.12.4', { CurAddr: '192.168.1.20:41641', Active: true }),
          b: peer('n2', 'macbook', 'macOS', '100.71.3.9'),
          c: peer('n3', 'home-nas', 'linux', '100.90.5.17', { ExitNodeOption: true }),
          d: peer('n4', 'vps-hk', 'linux', '100.66.20.1', { ExitNodeOption: true, Active: true }),
          e: peer('n5', 'old-ipad', 'iOS', '100.80.1.2', { Online: false, LastSeen: iso(3 * 86400) }),
        },
        ClientVersion: { RunningLatest: true },
      },
      prefs: { Hostname: '', RouteAll: false, CorpDNS: true, ExitNodeID: '', ExitNodeAllowLANAccess: false, ShieldsUp: false, RunWebClient: false, AdvertiseRoutes: [] },
      update: null,
    };
    this.activeConfig = { ...this.state.config };
    this.initialStatus = this.state.status;
  },
  async exec(cmd) {
    if (!this.state) this.init();
    await new Promise((r) => setTimeout(r, 250));
    const s = this.state;
    const ok = (stdout = '') => ({ errno: 0, stdout, stderr: '' });
    const arg = cmd.replace(TSCTL, '').trim();
    s.daemon.now = Math.floor(Date.now() / 1000);
    if (arg === 'webui-state') {
      const active = this.activeConfig;
      s.daemon.runtime = s.daemon.pid ? {
        mode: active.TS_TUN,
        socks5: active.TS_SOCKS5 === '1' ? active.TS_SOCKS5_ADDR : '',
        httpProxy: active.TS_HTTP_PROXY === '1' ? active.TS_HTTP_PROXY_ADDR : '',
        pending: Object.keys(active).filter(k => k.startsWith('TS_') && s.config[k] !== active[k]),
      } : null;
      return ok(JSON.stringify(s));
    }
    if (arg === 'stop') { s.daemon = { ...s.daemon, state: 'stopped', pid: null, startedAt: null }; s.status = null; return ok('stopped'); }
    if (arg === 'start' || arg === 'restart') {
      this.activeConfig = { ...s.config };
      s.daemon = { ...s.daemon, state: 'running', pid: 4242, startedAt: s.daemon.now };
      s.status = this.initialStatus;
      return ok('tailscaled is running');
    }
    if (arg === 'doctor --summary') {
      const r = s.daemon.runtime;
      return ok(`Tailscale XIO · build ${s.module.versionCode} · Tailscale ${s.module.tsVersion}
root=magisk arch=arm64 track=${s.config.UPDATE_TRACK}
daemon=${s.daemon.state} backend=${backend(s) || 'unknown'}
mode=${r?.mode === 'userspace-networking' ? 'userspace' : r ? 'kernel' : 'unknown'} socks5=${r?.socks5 ? 'on' : 'off'} http=${r?.httpProxy ? 'on' : 'off'}
pending=${r?.pending.join(' ') || 'none'}
backup=${s.module.backupVersion ? 'yes' : 'no'} recovery=no`);
    }
    if (arg === 'down') { s.status.BackendState = 'Stopped'; return ok(); }
    if (arg === 'up') { s.status.BackendState = 'Running'; return ok(); }
    if (arg === 'logs clear') { this.cleared = true; return ok(); }
    if (arg.startsWith('logs') && this.cleared) return ok();
    if (arg.startsWith('logs')) return ok(`2026-12-06 12:00:00 [INFO] supervisor started (pid 4240, root magisk)\n2026-12-06 12:00:00 [INFO] starting: tailscaled --statedir=/data/adb/${MODID}/state ...\n2026-12-06 12:00:01 [INFO] state: running`);
    if (arg.startsWith('update test-proxy')) return ok(JSON.stringify({ ok: false, reason: 'preview' }));
    if (arg.startsWith('update check')) { s.update = { current: s.module.tsVersion, latest: '1.108.0', track: s.config.UPDATE_TRACK, available: verGt('1.108.0', s.module.tsVersion), checkedAt: s.daemon.now, downloader: 'curl', tlsVerified: true, error: '' }; return ok(JSON.stringify(s.update)); }
    if (arg.startsWith('update status')) {
      if (!this.pending) return ok('{"running":false,"phase":"","version":"","since":null,"elapsed":null,"result":null}');
      const { rollback, version } = this.pending;
      const step = ++this.pending.step;
      const phase = rollback ? 'restore' : step < 4 ? 'download' : 'restart';
      if (step < (rollback ? 2 : 5)) {
        const download = phase === 'download' ? { bytes: step * 10485760, total: 41943040, attempt: 1, tries: 3, source: 'primary' } : null;
        return ok(JSON.stringify({ running: true, phase, version, elapsed: step, download }));
      }
      this.pending = null;
      this.activeConfig = { ...s.config };
      s.module.backupVersion = rollback ? '' : s.module.tsVersion;
      s.module.tsVersion = version;
      s.update = null;
      return ok(JSON.stringify({ running: false, phase: 'done', result: { ok: true, message: `Tailscale ${version}`, version } }));
    }
    if (arg.startsWith('update apply') || arg.startsWith('rollback')) {
      const rollback = arg.startsWith('rollback');
      this.pending = { step: 0, rollback, version: rollback ? s.module.backupVersion : s.update.latest };
      return ok('{"ok":true,"started":true}');
    }
    if (arg.startsWith('ts set')) {
      const m = arg.match(/--([a-z-]+)=([^']*)/);
      if (m) {
        const [, flag, val] = m;
        const b = val === 'true';
        const p = s.prefs;
        if (flag === 'accept-routes') p.RouteAll = b;
        if (flag === 'accept-dns') p.CorpDNS = b;
        if (flag === 'shields-up') p.ShieldsUp = b;
        if (flag === 'webclient') p.RunWebClient = b;
        if (flag === 'exit-node-allow-lan-access') p.ExitNodeAllowLANAccess = b;
        if (flag === 'hostname') p.Hostname = val;
        if (flag === 'advertise-exit-node') {
          p.AdvertiseRoutes = p.AdvertiseRoutes.filter(r => !r.endsWith('/0'));
          if (b) p.AdvertiseRoutes.push('0.0.0.0/0', '::/0');
        }
        if (flag === 'advertise-routes') p.AdvertiseRoutes = p.AdvertiseRoutes.filter(r => r.endsWith('/0')).concat(val ? val.split(',') : []);
        if (flag === 'exit-node') Object.values(s.status.Peer).forEach((x) => { x.ExitNode = !!val && x.TailscaleIPs[0] === val; });
      }
      return ok();
    }
    if (arg.startsWith('config set')) {
      for (const [, key, value] of arg.matchAll(/(\w+) '([^']*)'/g)) s.config[key] = value;
      return ok('saved');
    }
    return ok();
  },
};

/* ------------------------------------------------------------------- boot */

function init() {
  if (window.ResizeObserver) {
    const observer = new ResizeObserver((entries) => {
      for (const { target } of entries) {
        const key = target.matches('header') ? '--header-height' : '--nav-height';
        document.documentElement.style.setProperty(key, `${target.offsetHeight}px`);
      }
    });
    observer.observe($('header'));
    observer.observe($('nav'));
  }
  document.documentElement.lang = LANG === 'zh' ? 'zh-CN' : 'en';
  document.querySelectorAll('[data-i18n]').forEach((n) => { n.textContent = T(n.dataset.i18n); });
  $('#refresh-btn').setAttribute('aria-label', T('refresh'));
  document.addEventListener('keydown', (e) => {
    if (e.key === 'Escape' && pollingUpdate && !S.minimized) {
      minimizeProgress(true);
      return;
    }
    const tab = e.target.closest('[data-nav]');
    if (!tab || !['ArrowLeft', 'ArrowRight', 'Home', 'End'].includes(e.key)) return;
    e.preventDefault();
    const tabs = [...document.querySelectorAll('[data-nav]')];
    const i = tabs.indexOf(tab) + (e.key === 'ArrowRight' ? 1 : -1);
    const next = e.key === 'Home' ? tabs[0] : e.key === 'End' ? tabs[tabs.length - 1] : tabs[(i + tabs.length) % tabs.length];
    switchTab(next.dataset.nav);
    next.focus({ preventScroll: true });
  });
  document.addEventListener('click', (e) => {
    if (e.target.closest('button:enabled')) vibrate();
    const nav = e.target.closest('[data-nav]');
    if (nav) { switchTab(nav.dataset.nav); return; }
    const a = e.target.closest('button[data-action]:enabled');
    if (a && actions[a.dataset.action]) {
      e.preventDefault();
      if (a.dataset.saving) return;
      const lock = a.dataset.action.startsWith('save-');
      if (lock) a.dataset.saving = '1';
      Promise.resolve().then(() => actions[a.dataset.action](a)).catch(() => {
        if (!pollingUpdate) busy();
        toast(T('invalid_state'));
      }).finally(() => { if (lock) delete a.dataset.saving; });
    }
  });
  document.addEventListener('change', onChange);
  document.addEventListener('input', (e) => {
    if (e.target.id === 'peer-filter') { S.filter = e.target.value; renderDevices(); }
    if (e.target.id === 'log-search') { S.logSearch = e.target.value; paintLogs(); }
    if (e.target.closest('#tab-settings')) updateDraftNotice();
    e.target.classList?.remove('invalid');
    e.target.removeAttribute('aria-invalid');
    if (['update-proxy', 'sel-UPDATE_TRACK'].includes(e.target.id)) {
      $('#proxy-result').hidden = true;
      delete $('#proxy-result').dataset.verified;
    }
    if (e.target.closest('#update-network')) $('#source-errors').textContent = '';
  });
  document.addEventListener('visibilitychange', () => { if (!document.hidden) refresh({ silent: true }); });
  setInterval(() => {
    if (!document.hidden && !pollingUpdate && (S.tab === 'overview' || S.tab === 'devices') && $('#busy').hidden && $('#dialog').hidden) {
      refresh({ silent: true });
    }
  }, POLL_MS);
  refresh();
}

init();
