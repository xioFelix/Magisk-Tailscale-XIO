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
const POLL_MS = 5000;

/* ------------------------------------------------------------------ i18n */

const LANG = (navigator.language || 'en').toLowerCase().startsWith('zh') ? 'zh' : 'en';
const I18N = {
  zh: {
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
    sub_conflict: '可能是旧模块还在运行。重启手机让旧模块被移除后会自动恢复。',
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
    versions: '版本', module: '模块', tailscale: 'Tailscale', latest_control: '最新版本（控制面通知）',
    latest_pkgs: '最新版本（{0}）', check_update: '检查更新', quick_update: '快速更新到 {0}',
    rollback_to: '回滚到 {0}', up_to_date: '已是最新版本', update_hint: '推荐通过 root 管理器更新模块。快更需要系统 curl 和可验证的 HTTPS 连接；开始在后台运行后可以离开本页。',
    update_confirm_title: '快速更新 Tailscale',
    update_confirm_body: '将下载官方 {0} 的静态二进制，校验 SHA-256 后替换并重启 tailscaled。新版本启动失败会自动回滚。',
    updating: '正在下载并更新…',
    rollback_confirm: '恢复更新前的 Tailscale {0} 并重启 tailscaled？',
    phase_start: '准备中', phase_download: '正在下载', phase_verify: '正在校验 SHA-256',
    phase_unpack: '正在解压', phase_backup: '正在备份当前版本', phase_install: '正在替换二进制',
    phase_restart: '正在重启 tailscaled', phase_restore: '正在恢复备份',
    update_elapsed: '{0} · {1} 秒', update_interrupted: '更新被中断，可重试；如果二进制已替换，请回滚',
    update_timeout: '等待更新结果超时，请查看日志', update_not_started: '更新没有启动，请查看日志',
    devices_search: '搜索设备名、IP、系统', this_device: '本机', online_count: '在线 {0} / 共 {1}',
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
    keep_data: '卸载模块时保留登录状态', keep_data_help: '保留后重新安装还是同一个节点、同一个 100.x 地址。',
    mode: '网络模式', mode_help: '官方二进制在 Android 上通常无法使用内核 TUN 模式（与 netd 冲突），只能在配置文件里修改，仅用于调试。',
    restart_needed: '部分设置需要重启 tailscaled 才会生效。', restart_now: '立即重启',
    logout: '退出登录', logout_confirm: '这台设备会退出 tailnet，之后需要重新登录。确定吗？',
    about_unofficial: '非官方模块，与 Tailscale Inc. 无关。Tailscale 是 Tailscale Inc. 的商标。',
    project: '项目主页', author: '作者', data_dir: '数据目录', root_impl: 'Root 方案', license: '许可证',
    logs_refresh: '刷新', logs_clear: '清空', logs_clear_confirm: '清空 tailscaled 和 tsctl 的日志？',
    logs_all: '全部', logs_warn: '≥警告', logs_err: '仅错误',
    logs_empty: '没有这一级别的日志行。',
    logs_tz: 'tailscaled 的时间戳原本是 UTC，这里已换成本地时间。',
    logs_legend: '错误', logs_legend_warn: '警告', logs_legend_rate: '被限流重复的提示',
    copied: '已复制', copy_failed: '复制失败', done: '完成', failed: '失败：{0}',
    confirm: '确定', cancel: '取消', invalid: '格式不正确',
    ago_s: '{0} 秒前', ago_m: '{0} 分钟前', ago_h: '{0} 小时前', ago_d: '{0} 天前', never: '从未',
  },
  en: {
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
    sub_conflict: 'Probably the old module. Reboot so it gets removed and this recovers.',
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
    versions: 'Versions', module: 'Module', tailscale: 'Tailscale', latest_control: 'Latest (from control)',
    latest_pkgs: 'Latest ({0})', check_update: 'Check for updates', quick_update: 'Quick update to {0}',
    rollback_to: 'Roll back to {0}', up_to_date: 'Up to date', update_hint: 'Update the module through your root manager. Quick update needs system curl and verified HTTPS; it runs in the background, so you can leave this page.',
    update_confirm_title: 'Quick update Tailscale',
    update_confirm_body: 'Downloads the official {0} static binaries, verifies the SHA-256, swaps them and restarts tailscaled. A failed start rolls back automatically.',
    updating: 'Downloading and updating…',
    rollback_confirm: 'Restore Tailscale {0} from before the update and restart tailscaled?',
    phase_start: 'Preparing', phase_download: 'Downloading', phase_verify: 'Verifying the SHA-256',
    phase_unpack: 'Unpacking', phase_backup: 'Backing up the current version', phase_install: 'Installing the binaries',
    phase_restart: 'Restarting tailscaled', phase_restore: 'Restoring the backup',
    update_elapsed: '{0} · {1}s', update_interrupted: 'The update was interrupted; retry, or roll back if the binaries were already swapped',
    update_timeout: 'Timed out waiting for the update; check the logs', update_not_started: 'The update did not start; check the logs',
    devices_search: 'Search name, IP or OS', this_device: 'This device', online_count: '{0} online / {1} total',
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
    keep_data: 'Keep the login when uninstalling', keep_data_help: 'Reinstalling then restores the same node and 100.x address.',
    mode: 'Networking mode', mode_help: 'Kernel TUN mode usually does not work with the official binaries on Android (netd conflicts); config file only, for debugging.',
    restart_needed: 'Some settings take effect after restarting tailscaled.', restart_now: 'Restart now',
    logout: 'Log out', logout_confirm: 'This device leaves the tailnet and has to log in again. Continue?',
    about_unofficial: 'Unofficial module, not affiliated with Tailscale Inc. Tailscale is a trademark of Tailscale Inc.',
    project: 'Project page', author: 'Author', data_dir: 'Data directory', root_impl: 'Root', license: 'License',
    logs_refresh: 'Refresh', logs_clear: 'Clear', logs_clear_confirm: 'Clear the tailscaled and tsctl logs?',
    logs_all: 'All', logs_warn: 'Warnings+', logs_err: 'Errors only',
    logs_empty: 'No log lines at this level.',
    logs_tz: 'tailscaled logs in UTC; timestamps here are shown in local time.',
    logs_legend: 'Error', logs_legend_warn: 'Warning', logs_legend_rate: 'Repeated line, throttled',
    copied: 'Copied', copy_failed: 'Copy failed', done: 'Done', failed: 'Failed: {0}',
    confirm: 'OK', cancel: 'Cancel', invalid: 'Invalid format',
    ago_s: '{0}s ago', ago_m: '{0}m ago', ago_h: '{0}h ago', ago_d: '{0}d ago', never: 'never',
  },
};
const T = (key, ...args) => {
  let s = I18N[LANG][key] ?? I18N.en[key] ?? key;
  args.forEach((a, i) => { s = s.replace(`{${i}}`, a); });
  return s;
};

/* --------------------------------------------------------------- helpers */

const $ = (sel, root = document) => root.querySelector(sel);
const esc = (v) => String(v ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const q = (s) => `'${String(s).replace(/'/g, `'\\''`)}'`; // POSIX shell quoting

const RE = {
  hostname: /^[A-Za-z0-9][A-Za-z0-9-]{0,62}$/,
  routes: /^$|^((\d{1,3}\.){3}\d{1,3}\/\d{1,2}|[0-9A-Fa-f:]+\/\d{1,3})(,((\d{1,3}\.){3}\d{1,3}\/\d{1,2}|[0-9A-Fa-f:]+\/\d{1,3}))*$/,
  listen: /^(localhost|0\.0\.0\.0|\[::1\]|\[::\]|(\d{1,3}\.){3}\d{1,3}):\d{1,5}$/,
  port: /^\d{1,5}$/,
  authkey: /^tskey-[A-Za-z0-9_-]{8,}$/,
};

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

let toastTimer;
function toast(msg) {
  const el = $('#snackbar');
  el.textContent = msg;
  el.classList.add('show');
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => el.classList.remove('show'), 2600);
}

function confirmDialog(title, bodyHtml, { okText = T('confirm'), danger = false } = {}) {
  return new Promise((resolve) => {
    const scrim = $('#dialog');
    $('#dialog-title').textContent = title;
    $('#dialog-body').innerHTML = bodyHtml;
    const ok = $('#dialog-ok');
    const cancel = $('#dialog-cancel');
    ok.textContent = okText;
    ok.className = `btn ${danger ? 'danger' : 'primary'}`;
    cancel.textContent = T('cancel');
    const close = (v) => {
      scrim.hidden = true;
      ok.onclick = cancel.onclick = scrim.onclick = null;
      resolve(v);
    };
    ok.onclick = () => close(true);
    cancel.onclick = () => close(false);
    scrim.onclick = (e) => { if (e.target === scrim) close(false); };
    scrim.hidden = false;
  });
}

function busy(text) {
  $('#busy-text').textContent = text || '';
  $('#busy').hidden = !text;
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

function openUrl(url) {
  if (!/^https:\/\//.test(url)) return;
  if (HAS_KSU) exec(`am start -a android.intent.action.VIEW -d ${q(url)}`);
  else window.open(url, '_blank', 'noopener');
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
  filter: '',
};

async function refresh({ silent = false } = {}) {
  if (S.loading) return;
  S.loading = true;
  if (!silent) $('#refresh-btn').classList.add('spinning');
  try {
    const r = await tsctl('webui-state', 20000);
    const data = parseJSON(r.stdout);
    if (!data) throw new Error((r.stderr || r.stdout || `exit ${r.errno}`).trim().slice(0, 200));
    S.data = data;
    S.error = null;
  } catch (e) {
    S.error = e.message || String(e);
  } finally {
    S.loading = false;
    $('#refresh-btn').classList.remove('spinning');
  }
  render();
}

/* ------------------------------------------------------------- derivations */

function overall(d) {
  const ds = d.daemon?.state;
  const bs = d.status?.BackendState;
  const map = {
    stopped: ['muted', 'st_stopped', 'sub_stopped'],
    disabled: ['muted', 'st_disabled', 'sub_disabled'],
    conflict: ['bad', 'st_conflict', 'sub_conflict'],
    updating: ['accent', 'st_updating', 'sub_updating'],
    'migration-pending': ['warn', 'st_migration', 'sub_migration'],
    'recovery-required': ['bad', 'st_recovery', 'sub_recovery'],
    crashloop: ['bad', 'st_crashloop', 'sub_crashloop'],
    backoff: ['warn', 'st_backoff', ''],
    starting: ['accent', 'st_starting', ''],
  };
  if (map[ds]) return { tone: map[ds][0], title: T(map[ds][1]), sub: map[ds][2] ? T(map[ds][2]) : '' };
  if (!d.status) return { tone: 'accent', title: T('st_starting'), sub: '' };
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
  if (S.tab === 'overview' && !editingIn($('#tab-overview'))) {
    const key = $('#authkey')?.value || '';
    renderOverview();
    if (key && $('#authkey')) $('#authkey').value = key;
  }
  if (S.tab === 'devices') renderDevices();
  if (S.tab === 'settings' && !$('#tab-settings').dataset.rendered) renderSettings();
  if (S.data?.daemon?.state === 'updating' && !pollingUpdate) resumeUpdate();
}

function renderHeader() {
  const m = S.data?.module;
  $('#subtitle').textContent = m ? `${m.version || ''} · Tailscale ${m.tsVersion || '?'} · ${m.root}` : ' ';
}

function renderBanners() {
  const out = [];
  if (!HAS_KSU) out.push(`<div class="banner">${esc(T('preview'))}</div>`);
  if (S.error) {
    out.push(`<div class="banner bad"><div class="grow">${esc(T('load_failed'))}: <span class="mono">${esc(S.error)}</span></div>
      <button class="btn" data-action="refresh">${esc(T('retry'))}</button></div>`);
  }
  if (S.needsRestart) {
    out.push(`<div class="banner warn"><div class="grow">${esc(T('restart_needed'))}</div>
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
  const uptime = d.daemon.startedAt ? fmtDur(d.daemon.now - d.daemon.startedAt) : '';

  const buttons = [];
  if (ds === 'stopped') buttons.push(btn('start', T('start'), 'primary grow'));
  if (running && bs === 'Running') buttons.push(btn('down', T('disconnect'), 'grow'));
  if (running && bs === 'Stopped') buttons.push(btn('up', T('connect'), 'primary grow'));
  if (['crashloop', 'backoff', 'conflict'].includes(ds)) buttons.push(btn('goto-logs', T('view_logs'), 'grow'));
  if (!['stopped', 'disabled', 'migration-pending', 'recovery-required', 'updating'].includes(ds)) {
    buttons.push(btn('restart', T('restart'), 'ghost'));
    buttons.push(btn('stop', T('stop'), 'ghost danger'));
  }

  let html = `
    <section class="card tone-${o.tone}">
      <div class="status-row">
        <span class="status-dot"></span>
        <div><div class="status-title">${esc(o.title)}</div>${o.sub ? `<div class="status-sub">${esc(o.sub)}</div>` : ''}</div>
      </div>
      ${bs === 'Running' ? `<div class="kv">
        ${kvRow(T('ipv4'), ip4, { copy: true, mono: true })}
        ${kvRow(T('ipv6'), ip6, { copy: true, mono: true })}
        ${kvRow(T('dns_name'), (self.DNSName || '').replace(/\.$/, ''), { copy: true, mono: true })}
        ${kvRow(T('uptime'), uptime)}
        ${d.daemon.restarts ? kvRow(T('restarts'), String(d.daemon.restarts)) : ''}
      </div>` : ''}
      ${!running && d.daemon.lastExit ? `<p class="small muted mono">${esc(d.daemon.lastExit)}</p>` : ''}
      <div class="btn-row">${buttons.join('')}</div>
    </section>`;

  if (running && st && (bs === 'NeedsLogin' || bs === 'NoState')) html += loginCard(st);
  if (running && bs === 'NeedsMachineAuth') {
    html += `<section class="card"><h3>${esc(T('st_machine_auth'))}</h3><p class="muted">${esc(T('machine_auth_desc'))}</p></section>`;
  }

  const health = (st?.Health || []).filter(Boolean);
  if (health.length) {
    html += `<section class="card"><h3>${esc(T('health'))}</h3><ul class="list small">${health.map((h) => `<li>${esc(h)}</li>`).join('')}</ul></section>`;
  }

  const cfg = d.config || {};
  if (cfg.TS_SOCKS5 === '1' || cfg.TS_HTTP_PROXY === '1') {
    html += `<section class="card"><h3>${esc(T('proxies'))}</h3><div class="kv">
      ${cfg.TS_SOCKS5 === '1' ? kvRow('SOCKS5', cfg.TS_SOCKS5_ADDR, { copy: true, mono: true }) : ''}
      ${cfg.TS_HTTP_PROXY === '1' ? kvRow('HTTP', cfg.TS_HTTP_PROXY_ADDR, { copy: true, mono: true }) : ''}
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
      <input class="input mono" id="authkey" type="password" autocomplete="off" spellcheck="false" placeholder="${esc(T('authkey_ph'))}">
      ${btn('login-key', T('login'))}
    </div>
  </section>`;
}

function versionCard(d) {
  const m = d.module;
  const cv = d.status?.ClientVersion;
  // The cached check may predate a module update, so compare with what runs now.
  const u = d.update ? { ...d.update, available: verGt(d.update.latest, m.tsVersion) } : null;
  const rows = [
    kvRow(T('module'), m.version, { mono: true }),
    kvRow(T('tailscale'), m.tsVersion, { mono: true }),
  ];
  if (cv && !cv.RunningLatest && cv.LatestVersion) rows.push(kvRow(T('latest_control'), cv.LatestVersion, { mono: true }));
  if (u && u.latest) rows.push(kvRow(T('latest_pkgs', u.track), u.available ? u.latest : `${u.latest} · ${T('up_to_date')}`, { mono: true }));
  if (u && u.error) rows.push(`<p class="small" style="color:var(--bad)">${esc(u.error)}</p>`);
  const buttons = [btn('check-update', T('check_update'))];
  if (u?.available && u.tlsVerified && !['disabled', 'migration-pending', 'recovery-required', 'updating'].includes(d.daemon.state)) {
    buttons.push(btn('apply-update', T('quick_update', u.latest), 'primary'));
  }
  if (m.backupVersion) buttons.push(btn('rollback', T('rollback_to', m.backupVersion), 'ghost'));
  return `<section class="card">
    <h3>${esc(T('versions'))}</h3>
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
      <div class="search"><input class="input" id="peer-filter" type="search" placeholder="${esc(T('devices_search'))}"></div>
      <section class="card" id="peer-list"></section>`;
    $('#peer-filter').value = S.filter;
  }
  const st = d.status;
  const list = peers(d).sort((a, b) => (b.Online - a.Online) || shortName(a).localeCompare(shortName(b)));
  const f = S.filter.trim().toLowerCase();
  const match = (p) => !f || [shortName(p), p.HostName, p.OS, ...(p.TailscaleIPs || [])].some((v) => String(v || '').toLowerCase().includes(f));
  const row = (p, isSelf) => {
    const ip = (p.TailscaleIPs || [])[0] || '';
    const badges = [
      isSelf ? `<span class="badge good">${esc(T('this_device'))}</span>` : '',
      p.ExitNode ? `<span class="badge">${esc(T('exit_node'))}</span>` : '',
      !p.ExitNode && p.ExitNodeOption ? `<span class="badge">${esc(T('exit_node_option'))}</span>` : '',
    ].join('');
    const sub = [ip, p.OS, isSelf ? '' : peerConn(p)].filter(Boolean).join(' · ');
    return `<div class="peer">
      <span class="dot ${isSelf || p.Online ? 'on' : ''}"></span>
      <div class="peer-main"><div class="peer-name">${esc(shortName(p))}${badges}</div><div class="peer-sub">${esc(sub)}</div></div>
      ${ip ? `<button class="icon-btn" data-action="copy" data-value="${esc(ip)}" aria-label="${esc(T('copy'))}">
        <svg viewBox="0 0 24 24"><rect x="8" y="8" width="12" height="12" rx="2"/><path d="M16 8V5a1 1 0 0 0-1-1H5a1 1 0 0 0-1 1v10a1 1 0 0 0 1 1h3"/></svg></button>` : ''}
    </div>`;
  };
  const online = list.filter((p) => p.Online).length;
  $('#peer-list').innerHTML = `
    <p class="small muted" style="margin-top:0">${esc(T('online_count', online, list.length))}</p>
    ${st?.Self && match(st.Self) ? row(st.Self, true) : ''}
    ${list.filter(match).map((p) => row(p, false)).join('')}
    ${!list.length ? `<p class="muted">${esc(T('no_devices'))}</p>` : ''}`;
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

function renderSettings() {
  const el = $('#tab-settings');
  const d = S.data;
  if (!d) { el.innerHTML = ''; return; }
  el.dataset.rendered = '1';
  const p = prefs(d);
  const c = d.config || {};
  const m = d.module;
  const tsReady = daemonRunning(d) && d.prefs && backend(d) !== 'NoState';
  const routes = (p.AdvertiseRoutes || []).filter((r) => r !== '0.0.0.0/0' && r !== '::/0');
  const advertisesExit = (p.AdvertiseRoutes || []).includes('0.0.0.0/0');
  const exitPeers = peers(d).filter((x) => x.ExitNodeOption);
  const curExit = exitPeers.find((x) => x.ExitNode || (p.ExitNodeID && x.ID === p.ExitNodeID));
  const dis = !tsReady;

  const tsSection = `
    <div class="section-title">${esc(T('sec_tailscale'))}</div>
    <section class="card">
      ${!tsReady ? `<p class="small muted">${esc(T('need_running'))}</p>` : ''}
      ${field(T('hostname'), '', '', `<div class="inline"><input class="input" id="hostname" value="${esc(p.Hostname || '')}" placeholder="${esc(shortName(d.status?.Self))}" ${dis ? 'disabled' : ''}>${btn('save-hostname', T('save'), '', dis ? 'disabled' : '')}</div>`)}
      ${field(T('exit_node'), '', T('exit_node_help'), `<div class="inline"><select class="input" id="exit-node" ${dis ? 'disabled' : ''}>
        <option value="">${esc(T('exit_node_none'))}</option>
        ${exitPeers.map((x) => `<option value="${esc((x.TailscaleIPs || [])[0] || '')}" ${x === curExit ? 'selected' : ''}>${esc(shortName(x))}${x.Online ? '' : ` (${esc(T('offline'))})`}</option>`).join('')}
      </select></div>`)}
      ${field(T('allow_lan'), sw('pref-allow-lan', p.ExitNodeAllowLANAccess, { disabled: dis }))}
      ${field(T('accept_routes'), sw('pref-accept-routes', p.RouteAll, { disabled: dis }))}
      ${field(T('accept_dns'), sw('pref-accept-dns', p.CorpDNS, { disabled: dis }))}
      ${field(T('advertise_exit'), sw('pref-advertise-exit', advertisesExit, { disabled: dis }))}
      ${field(T('advertise_routes'), '', T('advertise_routes_help'), `<div class="inline"><input class="input mono" id="adv-routes" value="${esc(routes.join(','))}" placeholder="192.168.1.0/24" ${dis ? 'disabled' : ''}>${btn('save-routes', T('save'), '', dis ? 'disabled' : '')}</div>`)}
      ${field(T('shields_up'), sw('pref-shields-up', p.ShieldsUp, { disabled: dis }), T('shields_up_help'))}
      ${field(T('webclient'), sw('pref-webclient', p.RunWebClient, { disabled: dis }), T('webclient_help'))}
    </section>`;

  const modSection = `
    <div class="section-title">${esc(T('sec_module'))}</div>
    <section class="card">
      ${field(T('socks5'), sw('cfg-TS_SOCKS5', c.TS_SOCKS5 === '1'), T('proxy_help'), `<div class="inline"><input class="input mono" id="addr-TS_SOCKS5_ADDR" value="${esc(c.TS_SOCKS5_ADDR)}">${btn('save-cfg', T('save'), '', 'data-key="TS_SOCKS5_ADDR" data-re="listen"')}</div>`)}
      ${field(T('http_proxy'), sw('cfg-TS_HTTP_PROXY', c.TS_HTTP_PROXY === '1'), '', `<div class="inline"><input class="input mono" id="addr-TS_HTTP_PROXY_ADDR" value="${esc(c.TS_HTTP_PROXY_ADDR)}">${btn('save-cfg', T('save'), '', 'data-key="TS_HTTP_PROXY_ADDR" data-re="listen"')}</div>`)}
      ${field(T('port'), '', T('port_help'), `<div class="inline"><input class="input mono" id="addr-TS_PORT" inputmode="numeric" value="${esc(c.TS_PORT)}">${btn('save-cfg', T('save'), '', 'data-key="TS_PORT" data-re="port"')}</div>`)}
      ${field(T('no_logs'), sw('cfg-TS_NO_LOGS', c.TS_NO_LOGS === '1'), T('no_logs_help'))}
      ${field(T('verbose'), `<select class="input" id="sel-TS_VERBOSE" style="width:auto">${[0, 1, 2].map((v) => `<option ${String(v) === c.TS_VERBOSE ? 'selected' : ''}>${v}</option>`).join('')}</select>`)}
      ${field(T('track'), `<select class="input" id="sel-UPDATE_TRACK" style="width:auto">${['stable', 'unstable'].map((v) => `<option ${v === c.UPDATE_TRACK ? 'selected' : ''}>${v}</option>`).join('')}</select>`)}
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
        ${kvRow(T('root_impl'), m.root)}
        ${kvRow(T('data_dir'), m.dataDir, { copy: true, mono: true })}
        ${kvRow(T('license'), 'BSD-3-Clause')}
      </div>
      <p class="small muted">${esc(T('about_unofficial'))}</p>
      <div class="btn-row">${btn('open-repo', T('project'))}</div>
    </section>`;

  el.innerHTML = tsSection + modSection + acctSection + about;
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
      continue;
    }
    out.push({ text, lv: logLevel(text.split('\n')[0]) });
  }
  return out;
}

function paintLogs() {
  const box = $('#logbox');
  const bar = $('#logbar');
  if (!box || !bar) return;

  const rows = logEntries();
  const atLeast = (min) => rows.filter((r) => LOG_RANK[r.lv] >= min).length;

  const chips = [
    { id: 'all', label: T('logs_all'), n: rows.length },
    { id: 'warn', label: T('logs_warn'), n: atLeast(3) },
    { id: 'err', label: T('logs_err'), n: atLeast(4) },
  ];
  bar.innerHTML = chips.map((c) => `<button class="lchip${S.logFilter === c.id ? ' active' : ''}${c.id === 'err' && c.n ? ' alert' : ''}" data-action="logs-filter" data-level="${c.id}">${esc(c.label)}<b>${c.n}</b></button>`).join('');

  const min = S.logFilter === 'err' ? 4 : S.logFilter === 'warn' ? 3 : 0;
  const shown = rows.filter((r) => LOG_RANK[r.lv] >= min);
  S.logShown = shown.map((r) => r.text);

  const atBottom = box.scrollHeight - box.scrollTop - box.clientHeight < 80;
  box.innerHTML = shown.length
    ? shown.map((r) => `<div class="logline lv-${r.lv}"><span class="lvtag">${LOG_TAG[r.lv] || ''}</span><span class="lvtext">${esc(r.text) || '&nbsp;'}</span></div>`).join('')
    : `<div class="logline lv-info"><span class="lvtag"></span><span class="lvtext muted">${esc(T('logs_empty'))}</span></div>`;
  box.scrollTop = atBottom ? box.scrollHeight : 0;
}

async function renderLogs() {
  const el = $('#tab-logs');
  const tzNote = S.logs === 'tailscaled' ? `<p class="lognote">${esc(T('logs_tz'))}</p>` : '';
  el.innerHTML = `
    <section class="card">
      <div class="field-head">
        <div class="segmented">
          <button data-action="logs-which" data-which="tailscaled" class="${S.logs === 'tailscaled' ? 'active' : ''}">tailscaled</button>
          <button data-action="logs-which" data-which="tsctl" class="${S.logs === 'tsctl' ? 'active' : ''}">tsctl</button>
        </div>
        <div>
          <button class="icon-btn" data-action="logs-copy" aria-label="${esc(T('copy'))}"><svg viewBox="0 0 24 24"><rect x="8" y="8" width="12" height="12" rx="2"/><path d="M16 8V5a1 1 0 0 0-1-1H5a1 1 0 0 0-1 1v10a1 1 0 0 0 1 1h3"/></svg></button>
          <button class="icon-btn" data-action="logs-load" aria-label="${esc(T('logs_refresh'))}"><svg viewBox="0 0 24 24"><path d="M20 12a8 8 0 1 1-2.34-5.66M20 4v5h-5"/></svg></button>
        </div>
      </div>
      <div class="logbar" id="logbar"></div>
      <div class="logbox" id="logbox">…</div>
      ${tzNote}
      <div class="btn-row">${btn('logs-clear', T('logs_clear'), 'ghost danger')}</div>
    </section>`;
  const r = await run(`logs ${S.logs} 600`, { quiet: true });
  const text = (r.stdout || r.stderr || '').replace(/\s+$/, '');
  S.logLines = text ? text.split('\n') : [];
  paintLogs();
}

/* ---------------------------------------------------------------- actions */

const after = async (r, okMsg) => {
  if (r.errno === 0 && okMsg) toast(okMsg);
  await refresh({ silent: true });
};

const setPref = async (flag, value) => {
  const r = await run(`ts set ${q(`--${flag}=${value}`)}`, { timeout: 30000, ok: T('applied') });
  await refresh({ silent: true });
  return r;
};

const setConfig = async (key, value) => {
  const r = await run(`config set ${key} ${q(value)}`, { ok: T('saved') });
  if (r.errno === 0 && key.startsWith('TS_')) S.needsRestart = true;
  await refresh({ silent: true });
  return r;
};

/* A quick update downloads ~40 MB and then restarts the daemon. That is far
 * longer than a WebUI shell call can be trusted to survive: the manager app may
 * be frozen or killed together with the child it spawned. So the work runs in a
 * detached worker (`--detach`) and this page only polls its progress. */
const PHASE_LABEL = {
  start: 'phase_start', download: 'phase_download', verify: 'phase_verify',
  unpack: 'phase_unpack', backup: 'phase_backup', install: 'phase_install',
  restart: 'phase_restart', restore: 'phase_restore',
};
let pollingUpdate = false;

function phaseText(j) {
  const label = T(PHASE_LABEL[j?.phase] || 'updating');
  return typeof j?.elapsed === 'number' ? T('update_elapsed', label, j.elapsed) : label;
}

async function updateStatus() {
  const r = await run('update status --json', { timeout: 20000, quiet: true });
  return parseJSON((r.stdout || '').trim().split('\n').pop());
}

/** Waits for the detached worker to finish and returns its JSON result. */
async function awaitUpdate(startedAt) {
  const deadline = Date.now() + 20 * 60 * 1000;
  while (Date.now() < deadline) {
    await new Promise((r) => setTimeout(r, 1500));
    const j = await updateStatus();
    if (j?.running) { busy(phaseText(j)); continue; }
    if (j?.result) return j.result;
    // The worker writes its first state file right after it is spawned; give it
    // a moment before calling the start a failure.
    if (Date.now() - startedAt < 15000) continue;
    return { ok: false, message: T(j?.phase === 'interrupted' ? 'update_interrupted' : 'update_not_started') };
  }
  return { ok: false, message: T('update_timeout') };
}

async function startUpdate(args, failText) {
  if (pollingUpdate) return null;
  pollingUpdate = true;
  busy(T('updating'));
  const startedAt = Date.now();
  const r = await run(args, { timeout: 20000, quiet: true });
  const j = parseJSON((r.stdout || '').trim().split('\n').pop());
  if (!j?.started) {
    pollingUpdate = false;
    busy();
    toast(T('failed', j?.message || r.stderr || failText));
    return null;
  }
  return startedAt;
}

/* Picks up an update that was started before this page was opened. */
async function resumeUpdate() {
  if (pollingUpdate) return;
  pollingUpdate = true;
  busy(T('updating'));
  const res = await awaitUpdate(Date.now());
  pollingUpdate = false;
  busy();
  toast(res?.ok ? `${T('done')}: ${res.message}` : T('failed', res?.message || T('update_interrupted')));
  await refresh({ silent: true });
}

const actions = {
  refresh: () => refresh(),
  async start() { busy(T('start')); const r = await run('start', { timeout: 40000 }); busy(); await after(r); },
  async stop() { busy(T('stop')); const r = await run('stop', { timeout: 40000 }); busy(); await after(r); },
  async restart() {
    busy(T('restart'));
    const r = await run('restart', { timeout: 60000 });
    busy();
    if (r.errno === 0) S.needsRestart = false;
    await after(r);
  },
  async up() { const r = await run('up', { timeout: 60000 }); await after(r); },
  async down() { const r = await run('down', { timeout: 30000 }); await after(r); },
  'goto-logs': () => switchTab('logs'),
  async login() {
    busy(T('get_login_url'));
    const r = await run('login --json', { timeout: 45000 });
    busy();
    const j = parseJSON(r.stdout);
    if (j?.authUrl) S.loginUrl = j.authUrl;
    else if (j?.message) toast(j.message);
    await refresh({ silent: true });
  },
  'open-login': () => openUrl(S.loginUrl || S.data?.status?.AuthURL || ''),
  'copy-login': () => copyText(S.loginUrl || S.data?.status?.AuthURL || ''),
  async 'login-key'() {
    const inp = $('#authkey');
    const key = (inp?.value || '').trim();
    if (!RE.authkey.test(key)) { inp?.classList.add('invalid'); toast(T('invalid')); return; }
    busy(T('login'));
    const r = await exec(`printf '%s\\n' ${q(key)} | ${TSCTL} login --authkey-stdin --json`, 120000).catch((e) => ({ errno: -1, stdout: '', stderr: String(e) }));
    busy();
    const j = parseJSON(r.stdout);
    if (r.errno !== 0) toast(T('failed', j?.message || r.stderr || r.errno));
    await refresh({ silent: true });
  },
  async logout() {
    if (!(await confirmDialog(T('logout'), `<p>${esc(T('logout_confirm'))}</p>`, { danger: true, okText: T('logout') }))) return;
    const r = await run('logout', { timeout: 30000 });
    S.loginUrl = '';
    $('#tab-settings').dataset.rendered = '';
    await after(r, T('done'));
    if (S.tab === 'settings') renderSettings();
  },
  copy: (el) => copyText(el.dataset.value || ''),
  'open-repo': () => openUrl(REPO_URL),
  async 'check-update'() {
    busy(T('check_update'));
    const r = await run('update check --json', { timeout: 60000, quiet: true });
    busy();
    const j = parseJSON(r.stdout);
    if (j?.error) toast(T('failed', j.error));
    else if (j && !j.available) toast(T('up_to_date'));
    await refresh({ silent: true });
  },
  async 'apply-update'() {
    const u = S.data?.update;
    if (!u?.tlsVerified || !u.latest || !verGt(u.latest, S.data.module.tsVersion)) return;
    const body = `<p>${esc(T('update_confirm_body', u.latest))}</p>`;
    if (!(await confirmDialog(T('update_confirm_title'), body))) return;
    const startedAt = await startUpdate(`update apply ${q(u.latest)} --detach --json`, T('update_not_started'));
    if (startedAt == null) return;
    const res = await awaitUpdate(startedAt);
    busy();
    toast(res?.ok ? `${T('done')}: ${res.message}` : T('failed', res?.message || T('update_interrupted')));
    await refresh({ silent: true });
  },
  async rollback() {
    const v = S.data?.module?.backupVersion;
    if (!v || !(await confirmDialog(T('rollback_to', v), `<p>${esc(T('rollback_confirm', v))}</p>`))) return;
    const startedAt = await startUpdate('rollback --detach --json', T('update_not_started'));
    if (startedAt == null) return;
    const res = await awaitUpdate(startedAt);
    busy();
    toast(res?.ok ? res.message : T('failed', res?.message || T('update_interrupted')));
    await refresh({ silent: true });
  },
  async 'save-hostname'() {
    const inp = $('#hostname');
    const v = inp.value.trim();
    if (v && !RE.hostname.test(v)) { inp.classList.add('invalid'); toast(T('invalid')); return; }
    inp.classList.remove('invalid');
    await setPref('hostname', v);
  },
  async 'save-routes'() {
    const inp = $('#adv-routes');
    const v = inp.value.replace(/\s+/g, '');
    if (!RE.routes.test(v)) { inp.classList.add('invalid'); toast(T('invalid')); return; }
    inp.classList.remove('invalid');
    await setPref('advertise-routes', v);
  },
  async 'save-cfg'(el) {
    const key = el.dataset.key;
    const inp = $(`#addr-${key}`);
    const v = inp.value.trim();
    const okFormat = RE[el.dataset.re].test(v) && (el.dataset.re !== 'port' || Number(v) <= 65535);
    if (!okFormat) { inp.classList.add('invalid'); toast(T('invalid')); return; }
    inp.classList.remove('invalid');
    await setConfig(key, v);
  },
  async 'logs-which'(el) { S.logs = el.dataset.which; await renderLogs(); },
  'logs-load': () => renderLogs(),
  'logs-filter'(el) { S.logFilter = el.dataset.level; paintLogs(); },
  'logs-copy': () => copyText(S.logShown.join('\n')),
  async 'logs-clear'() {
    if (!(await confirmDialog(T('logs_clear'), `<p>${esc(T('logs_clear_confirm'))}</p>`, { danger: true }))) return;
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
  if (PREF_SWITCHES[t.id]) {
    t.disabled = true;
    const r = await setPref(PREF_SWITCHES[t.id], t.checked ? 'true' : 'false');
    if (r.errno !== 0) t.checked = !t.checked;
    t.disabled = false;
  } else if (t.id === 'exit-node') {
    t.disabled = true;
    await setPref('exit-node', t.value);
    t.disabled = false;
  } else if (t.id.startsWith('cfg-')) {
    t.disabled = true;
    const r = await setConfig(t.id.slice(4), t.checked ? '1' : '0');
    if (r.errno !== 0) t.checked = !t.checked;
    t.disabled = false;
  } else if (t.id.startsWith('sel-')) {
    await setConfig(t.id.slice(4), t.value);
  }
}

function switchTab(tab) {
  S.tab = tab;
  document.querySelectorAll('[data-nav]').forEach((b) => b.classList.toggle('active', b.dataset.nav === tab));
  document.querySelectorAll('.tab').forEach((s) => { s.hidden = s.dataset.tab !== tab; });
  window.scrollTo(0, 0);
  if (tab === 'settings') renderSettings();
  else if (tab === 'logs') renderLogs();
  else render();
  if (tab === 'overview' || tab === 'devices') refresh({ silent: true });
}

/* ------------------------------------------------------------------- mock */
// Sample data for previewing the page in a desktop browser.

const Mock = {
  state: null,
  init() {
    const now = Math.floor(Date.now() / 1000);
    const iso = (s) => new Date(Date.now() - s * 1000).toISOString();
    const peer = (id, name, os, ip, extra = {}) => ({
      ID: id, HostName: name, DNSName: `${name}.tail1234.ts.net.`, OS: os, TailscaleIPs: [ip, `fd7a:115c:a1e0::${id}`],
      Online: true, Active: false, CurAddr: '', Relay: 'hkg', ExitNode: false, ExitNodeOption: false, LastSeen: '0001-01-01T00:00:00Z', ...extra,
    });
    this.state = {
      module: { id: MODID, version: 'v1.106.4-r1', versionCode: 2026120601, tsVersion: '1.106.4', backupVersion: '', root: 'magisk', modDir: `/data/adb/modules/${MODID}`, dataDir: `/data/adb/${MODID}`, socket: `/data/adb/${MODID}/run/tailscaled.sock` },
      daemon: { state: 'running', pid: 4242, supervisorPid: 4240, startedAt: now - 9240, restarts: 0, lastExit: '', now },
      config: { TS_TUN: 'userspace-networking', TS_PORT: '41641', TS_SOCKS5: '0', TS_SOCKS5_ADDR: '127.0.0.1:1055', TS_HTTP_PROXY: '0', TS_HTTP_PROXY_ADDR: '127.0.0.1:1056', TS_NO_LOGS: '1', TS_VERBOSE: '0', TS_EXTRA_ARGS: '', UPDATE_TRACK: 'stable', STATUS_IN_DESCRIPTION: '1', KEEP_DATA_ON_UNINSTALL: '1', LOG_MAX_KB: '1024' },
      status: {
        Version: '1.106.4-t495fc46e0', BackendState: 'Running', AuthURL: '', TailscaleIPs: ['100.101.102.103', 'fd7a:115c:a1e0::1'],
        Self: { ID: 'n0', HostName: 'oneplus-15t', DNSName: 'oneplus-15t.tail1234.ts.net.', OS: 'linux', UserID: 1, TailscaleIPs: ['100.101.102.103', 'fd7a:115c:a1e0::1'], Online: true },
        Health: [], MagicDNSSuffix: 'tail1234.ts.net', CurrentTailnet: { Name: 'example@github', MagicDNSSuffix: 'tail1234.ts.net' },
        User: { 1: { LoginName: 'example@github' } },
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
  },
  async exec(cmd) {
    if (!this.state) this.init();
    await new Promise((r) => setTimeout(r, 250));
    const s = this.state;
    const ok = (stdout = '') => ({ errno: 0, stdout, stderr: '' });
    const arg = cmd.replace(TSCTL, '').trim();
    s.daemon.now = Math.floor(Date.now() / 1000);
    if (arg === 'webui-state') return ok(JSON.stringify(s));
    if (arg === 'stop') { s.daemon = { ...s.daemon, state: 'stopped', pid: null, startedAt: null }; s.status = null; return ok('stopped'); }
    if (arg === 'start' || arg === 'restart') { this.init(); return ok('tailscaled is running'); }
    if (arg === 'down') { s.status.BackendState = 'Stopped'; return ok(); }
    if (arg === 'up') { s.status.BackendState = 'Running'; return ok(); }
    if (arg.startsWith('logs')) return ok(`2026-12-06 12:00:00 [INFO] supervisor started (pid 4240, root magisk)\n2026-12-06 12:00:00 [INFO] starting: tailscaled --statedir=/data/adb/${MODID}/state ...\n2026-12-06 12:00:01 [INFO] state: running`);
    if (arg.startsWith('update check')) { s.update = { current: '1.106.4', latest: '1.108.0', track: 'stable', available: true, checkedAt: s.daemon.now, downloader: 'curl', tlsVerified: true, error: '' }; return ok(JSON.stringify(s.update)); }
    if (arg.startsWith('update status')) {
      if (!this.pending) return ok('{"running":false,"phase":"","version":"","since":null,"elapsed":null,"result":null}');
      this.pending.step += 1;
      if (this.pending.step < 3) {
        return ok(JSON.stringify({ running: true, phase: this.pending.step === 1 ? 'download' : 'restart', version: '1.108.0', since: s.daemon.now - this.pending.step, elapsed: this.pending.step, result: null }));
      }
      this.pending = null;
      s.module.backupVersion = s.module.tsVersion;
      s.module.tsVersion = '1.108.0';
      s.update = null;
      return ok(JSON.stringify({ running: false, phase: 'done', version: '1.108.0', since: null, elapsed: 3, result: { ok: true, message: 'updated 1.106.4 -> 1.108.0', version: '1.108.0' } }));
    }
    if (arg.startsWith('update apply')) {
      if (arg.includes('--detach')) { this.pending = { step: 0 }; return ok('{"ok":true,"started":true,"message":"started apply 1.108.0"}'); }
      s.module.backupVersion = s.module.tsVersion; s.module.tsVersion = '1.108.0'; s.update = null; return ok('{"ok":true,"message":"updated 1.106.4 -> 1.108.0","version":"1.108.0"}');
    }
    if (arg.startsWith('rollback')) {
      if (arg.includes('--detach')) { this.pending = { step: 0 }; return ok('{"ok":true,"started":true,"message":"started rollback"}'); }
      s.module.tsVersion = s.module.backupVersion; s.module.backupVersion = ''; return ok('{"ok":true,"message":"rolled back"}');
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
        if (flag === 'exit-node') Object.values(s.status.Peer).forEach((x) => { x.ExitNode = !!val && x.TailscaleIPs[0] === val; });
      }
      return ok();
    }
    if (arg.startsWith('config set')) {
      const m = arg.match(/^config set (\w+) '([^']*)'/);
      if (m) s.config[m[1]] = m[2];
      return ok('saved');
    }
    return ok();
  },
};

/* ------------------------------------------------------------------- boot */

function init() {
  document.documentElement.lang = LANG === 'zh' ? 'zh-CN' : 'en';
  document.querySelectorAll('[data-i18n]').forEach((n) => { n.textContent = T(n.dataset.i18n); });
  document.addEventListener('click', (e) => {
    const nav = e.target.closest('[data-nav]');
    if (nav) { switchTab(nav.dataset.nav); return; }
    const a = e.target.closest('[data-action]');
    if (a && actions[a.dataset.action]) {
      e.preventDefault();
      actions[a.dataset.action](a);
    }
  });
  document.addEventListener('change', onChange);
  document.addEventListener('input', (e) => {
    if (e.target.id === 'peer-filter') { S.filter = e.target.value; renderDevices(); }
    e.target.classList?.remove('invalid');
  });
  document.addEventListener('visibilitychange', () => { if (!document.hidden) refresh({ silent: true }); });
  setInterval(() => {
    if (!document.hidden && (S.tab === 'overview' || S.tab === 'devices') && $('#busy').hidden && $('#dialog').hidden) {
      refresh({ silent: true });
    }
  }, POLL_MS);
  refresh();
}

init();
