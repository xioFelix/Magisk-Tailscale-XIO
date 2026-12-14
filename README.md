# Tailscale XIO

**English** · [简体中文](README.zh-CN.md)

Run [Tailscale](https://tailscale.com) on a rooted Android phone. This is a Magisk / KernelSU / APatch module that follows official Tailscale stable releases automatically and ships a WebUI.

**Unofficial module, not affiliated with Tailscale Inc.** Tailscale is a trademark of Tailscale Inc. The `tailscale` and `tailscaled` binaries bundled in the module are the official static builds, verified against the SHA-256 published by Tailscale at build time.

## Features

- **No VPN slot used**: `tailscaled` runs in userspace mode by default, so it leaves the routing table alone and coexists with VPN apps such as sing-box. Other devices can still reach services on this phone through its 100.x address.
- **Supervisor**: restarts `tailscaled` after a crash, with exponential backoff. Disabling the module in the root manager stops the service immediately; enabling it again brings it back without a reboot.
- **Follows official releases**: GitHub Actions checks the official stable version every 6 hours. When there is a new one, CI packages the module, publishes a Release and updates `update.json`, and the root manager then offers the update.
- **Quick update**: swap the Tailscale binaries on the phone and restart the service without rebooting. A version that fails to start is rolled back automatically.
- **WebUI**: shows status, IP and device list, and handles login (link or auth key), exit nodes, subnet routes, local proxies, module settings, logs and update checks. Logs are coloured by severity and can be filtered down to warnings or errors only.
- **Command line**: `tsctl`. Anything the WebUI can do, it can do.
- **Migration from magisk-tailscaled**: installation stages the state first and leaves the old module running. Once you confirm the switch, migration commands can restore the old module's boot behaviour.
- **Status in the module list**: the root manager shows live status, for example "✅ Connected · 100.x.x.x · Tailscale 1.106.4".
- **Device name**: the Android kernel hostname is `localhost`. The module makes tailscaled report "<manufacturer>-<model>" as its hostname from a private UTS namespace, matching how the old module reported it, so the machine name and MagicDNS name stay the same after migrating. Nothing else on the system is affected.

## Installation

1. Download `tailscale_xio-v*.zip` from [Releases](../../releases/latest).
2. Install the zip in Magisk / KernelSU / APatch, then reboot.
3. On a fresh install, open the WebUI and log in, or run `su -c 'tsctl login'`. If you already run magisk-tailscaled, follow the migration steps below instead.

Releases currently cover arm64 and 32-bit arm. For x64 or x86, add the architecture to the `BUILD_ARCHES` repository variable, for example `arm64,arm,x64`.

### Migrating from magisk-tailscaled

1. Save the old module's full installer zip, `/data/adb/tailscale/tailscaled.state`, `/data/adb/tailscale/settings.sh` and the old boot script (if present) somewhere independent. The state file contains the private key. Note the node's address, its MagicDNS name and any private subnets in use.
2. Install XIO and reboot. The old module keeps serving traffic and XIO reports "migration pending". This is the moment to prepare the proxy routing your apps will need after the switch.
3. When you are ready to switch, run the command below on the phone and reboot. XIO verifies its copy of the state, retires the old module's boot path and keeps the old module in place.

```sh
su -c '/system/bin/sh /data/adb/modules/tailscale_xio/scripts/tsctl migrate prepare'
```

4. Check that `tsctl status` reports `Running`, verify the node address, name and the service ports you actually use, then check every subnet your apps need. Once that passes you can remove the old module in the root manager.
5. To go back, run the command below while the old module is still installed, then reboot. It restores the old boot script and returns XIO to the migration-pending state. If the old module is already gone, restore it from the installer zip and your independent backup.

```sh
su -c '/system/bin/sh /data/adb/modules/tailscale_xio/scripts/tsctl migrate restore'
```

The old module's kernel TUN routes are not carried over with the node state. After migrating, keep "accept subnet routes" enabled to reach accepted subnets, and add those ranges to your local proxy routing.

## WebUI

- **KernelSU / APatch**: tap WebUI for this module in the module list.
- **Magisk**: install a WebUI host, then open this module from the host's module list, or tap "Action" on the module card. [WebUI X](https://github.com/MMRLApp/WebUI-X-Portable/releases) · [KsuWebUIStandalone](https://github.com/5ec1cff/KsuWebUIStandalone/releases)

## Command line

```sh
su -c tsctl status          # status
su -c tsctl login           # print the login link
su -c tsctl restart         # restart tailscaled (after changing settings)
su -c tsctl config set TS_SOCKS5 1
su -c tsctl update check    # check for a new official version
su -c tsctl update apply    # quick update (no reboot)
su -c tsctl update status   # progress of a quick update running in the background
su -c tsctl rollback        # restore the binaries from before the update
su -c tsctl logs tailscaled 200
su -c tsctl doctor          # diagnostics, attach this when reporting a problem
su -c tailscale status      # the official CLI, pointed at this module's daemon
```

If `/system/bin` is not mounted (for example KernelSU without the metamodule), replace `tsctl` above with `/data/adb/modules/tailscale_xio/scripts/tsctl`.

## Settings

Settings live in `/data/adb/tailscale_xio/config/settings.conf` and can also be edited in the WebUI. Settings starting with `TS_` take effect after `tsctl restart`.

| Setting | Default | Description |
| --- | --- | --- |
| `TS_TUN` | `userspace-networking` | Set to `tailscale0` for kernel TUN mode. The official binaries generally cannot use it on Android; debugging only |
| `TS_PORT` | `41641` | UDP port for WireGuard; `0` picks a random port |
| `TS_SOCKS5` / `TS_SOCKS5_ADDR` | `0` / `127.0.0.1:1055` | Local SOCKS5 proxy |
| `TS_HTTP_PROXY` / `TS_HTTP_PROXY_ADDR` | `0` / `127.0.0.1:1056` | Local HTTP proxy |
| `TS_NO_LOGS` | `1` | Do not upload logs to Tailscale (`--no-logs-no-support`) |
| `TS_VERBOSE` | `0` | tailscaled log verbosity |
| `TS_EXTRA_ARGS` | empty | Extra flags passed to tailscaled (advanced) |
| `UPDATE_TRACK` | `stable` | Release track for the quick update: `stable` or `unstable` |
| `STATUS_IN_DESCRIPTION` | `1` | Show live status in the module description |
| `KEEP_DATA_ON_UNINSTALL` | `1` | Keep the login state when the module is removed |
| `LOG_MAX_KB` | `1024` | Rotate a log file once it grows beyond this size (KB) |

### Letting apps on the phone reach the tailnet

In userspace mode other devices can reach this phone, but apps on the phone cannot reach the tailnet by default. Turn on the local SOCKS5 proxy and have sing-box route tailnet traffic to it:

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

MagicDNS names (`*.ts.net`) can only be routed by domain to this outbound when sing-box can see the domain, which means sniffing enabled or FakeIP in use. Using 100.x addresses directly is the simplest option. The proxy listens on localhost only, but any app on the phone can use it, which is why it is off by default.

## Updates

- **Normal path**: CI build → GitHub Release → `update.json` → the root manager offers the update → install and reboot. CI verifies the TLS certificate and SHA-256 when it downloads the official tarball; this is the most reliable channel.
- **Quick update**: needs Android's `/system/bin/curl` and a verifiable HTTPS connection. The module verifies the SHA-256 of the official tarball, saves the current binaries and state, then swaps versions. A node that was online must come back as `Running`. If the update is interrupted or recovery fails, run `tsctl rollback`. When the system curl is unavailable, install the Release ZIP through the root manager.
  The WebUI runs quick updates in the background. Reopen the page to follow a running update. The progress bar shows bytes, elapsed time and retry count. When the server supplies a total, the percentage uses the full archive size even after a resume. Verification, backup and restart have separate phase labels.
  If an operation fails, the dialog explains why and links to the `tsctl` log. The Versions card keeps the last worker failure visible. Haptic feedback requires a host with vibration support and can be turned off in Settings. Reduced motion disables both animation and haptics.
- Versions are `v<Tailscale version>-r<module revision>`. `versionCode` uses `YYYYMMDDNN` so that it always increases.

## File locations

| Path | Contents |
| --- | --- |
| `/data/adb/modules/tailscale_xio/` | The module itself: binaries, scripts, WebUI |
| `/data/adb/tailscale_xio/state/` | Node login state (contains the private key, mode 0700) |
| `/data/adb/tailscale_xio/config/settings.conf` | Settings |
| `/data/adb/tailscale_xio/logs/` | `tailscaled.log`, `tsctl.log` |
| `/data/adb/tailscale_xio/backup/` | Binaries and state snapshot from before a quick update |
| `/data/adb/tailscale_xio/migration/` | Copies left behind when migrating from the old module |

The data directory is separate from the module directory, so updating or reinstalling the module does not touch the login state.

## Publishing your own copy (fork)

1. Fork this repository, or push the code to your own.
2. Open **Settings → Actions → General → Workflow permissions** and choose **Read and write permissions**.
3. Run **Actions → Release → Run workflow** once by hand to get the first release. The scheduled job follows official releases from then on.
4. Optional repository variables (**Settings → Secrets and variables → Actions → Variables**):
   - `UPDATE_JSON_URL`: where `update.json` lives, for example a mirror reachable from your network. Written to `updateJson` in `module.prop`.
   - `ZIP_URL_PREFIX`: prefix for zip download URLs (a mirror). Written to `zipUrl` in `update.json`.
   - `BUILD_ARCHES`: architectures to build, `arm64` by default; any of `arm64,arm,x64,x86`.

To ship a module change that does not involve a Tailscale version bump, write the notes under `## Unreleased` in `CHANGELOG.md`, then run Release with **force** checked.

When a release fails, the workflow opens an issue titled `Release workflow is failing`, comments on it on each further failure, and closes it once things recover. Nobody watches the Actions page for a scheduled job, so that issue is the only signal you get; without it the module would quietly stop following upstream.

## Development

```sh
tools/test/run-tests.sh            # shellcheck, plus functional tests of tsctl, the installer and the uninstaller under busybox ash, against mock binaries
python3 tools/test/webui_e2e.py    # Playwright end-to-end test of the WebUI, which also writes screenshots
tools/build.sh --arch arm64        # package the latest stable version into dist/
```

Open `module/webroot/index.html` directly in a desktop browser to get a preview with sample data, which makes UI work easier.

## Known limitations

- Kernel TUN mode (`TS_TUN="tailscale0"`) generally does not work on Android with the official Linux binaries: tailscaled's fwmark and policy routing rules collide with Android's netd. magisk-tailscaled v2 used a self-built binary with Android patches, which is why it could use TUN. This module ships only the unmodified official binaries, so it is fixed to userspace mode; apps on the phone need the local proxy to reach the tailnet.
- In userspace mode, exit nodes and subnet routes only apply to traffic that goes through the local proxy.
- MagicDNS does not take over system DNS, for the same reason.
- The official Linux tailscaled uses Go's built-in DNS resolver, and Android has no `/etc/resolv.conf`. Reaching the control server is unaffected because tailscaled has its own fallback resolver, but resolving domains outside the tailnet through the local proxy may fail.

## License

[BSD 3-Clause](LICENSE). The Tailscale binaries bundled in the module are also BSD 3-Clause; the license text is at `licenses/tailscale-LICENSE` inside the zip.
