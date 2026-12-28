# Tailscale XIO

**English** · [简体中文](README.zh-CN.md)

[Screenshots](#screenshots) · [Installation](#installation) · [Downloads and proxies](#downloads-and-proxies) · [Troubleshooting](#troubleshooting) · [Privacy](#privacy-and-diagnostics) · [Development](#development)

Run [Tailscale](https://tailscale.com) on a rooted Android phone. This is a Magisk / KernelSU / APatch module that follows official Tailscale stable releases automatically and ships a WebUI.

**Unofficial module, not affiliated with Tailscale Inc.** Tailscale is a trademark of Tailscale Inc. The `tailscale` and `tailscaled` binaries bundled in the module are the official static builds, verified against the SHA-256 published by Tailscale at build time.

## Screenshots

Open [Overview](#webui) to check the connection and installed versions. The GIF shows a quick update from confirmation to restart. If a download fails, open [Update downloads](#testing-a-proxy) to test the proxy and see what to check next.

<p align="center">
  <a href="docs/images/overview-en.png"><img src="docs/images/overview-en.png" width="264" alt="Connected device, installed versions and rollback option"></a>
  <a href="docs/images/quick-update-en.gif"><img src="docs/images/quick-update-en.gif" width="264" alt="Quick update in dark mode showing confirmation, download progress, restart and completion"></a>
  <a href="docs/images/proxy-en.png"><img src="docs/images/proxy-en.png" width="264" alt="Official fallback mirror and a failed proxy test suggesting checks for the address, port and service"></a>
</p>

<details>
<summary>Preview device filters, log search and the diagnostic summary in the test build</summary>

<p align="center">
  <a href="docs/images/devices-en.png"><img src="docs/images/devices-en.png" width="252" alt="Exit node filter with a device expanded to show IPv4, IPv6 and MagicDNS details"></a>
  <a href="docs/images/logs-en.png"><img src="docs/images/logs-en.png" width="252" alt="Dark mode log search for DNS with warning and error counts"></a>
  <a href="docs/images/summary-en.png"><img src="docs/images/summary-en.png" width="252" alt="Diagnostic preview without raw logs, addresses or accounts"></a>
</p>
</details>

The WebUI uses sample data in these previews. Device and account names, IP addresses, MagicDNS names and the proxy endpoint are masked.

## Features

- **No VPN slot used**: `tailscaled` runs in userspace mode by default, so it leaves the routing table alone and coexists with VPN apps such as sing-box. Other devices can still reach services on this phone through its 100.x address.
- **Supervisor**: restarts `tailscaled` after a crash, with exponential backoff. Disabling the module in the root manager stops the service immediately; enabling it again brings it back without a reboot.
- **Follows official releases** · GitHub Actions aims to check Tailscale stable once in each six-hour window. For a new version it builds and publishes the module and updates `update.json` so the root manager can offer the update.
- **Quick update**: swap the Tailscale binaries on the phone and restart the service without rebooting. A version that fails to start is rolled back automatically.
- **WebUI**: shows status, IP and device list, and handles login (link or auth key), exit nodes, subnet routes, local proxies, module settings, logs and update checks. Logs are coloured by severity and can be filtered down to warnings or errors only.
- **Command line**: `tsctl`. Anything the WebUI can do, it can do.
- **Migration from magisk-tailscaled**: installation stages the state first and leaves the old module running. Once you confirm the switch, migration commands can restore the old module's boot behaviour.
- **Status in the module list**: the root manager shows live status, for example "✅ Connected · 100.x.x.x · Tailscale 1.106.4".
- **Device name**: the Android kernel hostname is `localhost`. The module makes tailscaled report "<manufacturer>-<model>" as its hostname from a private UTS namespace, matching how the old module reported it, so the machine name and MagicDNS name stay the same after migrating. Nothing else on the system is affected.

## Installation

Use a rooted Android device with Magisk, KernelSU or APatch. Check the CPU architecture and read the migration steps first if another module is installed. To verify the ZIP, download its matching `.sha256` file from the same release and run `sha256sum -c filename.zip.sha256` in the download directory.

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

| Tab | What you can do |
| --- | --- |
| Overview | Check the mode and proxies used at startup, uptime and peer count. Tap **Other devices** to open the list. If a refresh fails, the page marks the last known state as stale and pauses changes until a read succeeds |
| Devices | Filter peers by availability or exit node capability. Search by name, IP, OS or MagicDNS. Expand a device and tap its IPv4, IPv6 or full DNS name to copy it |
| Settings | Save text fields individually. Switching tabs keeps drafts in the current page. **Discard edits** restores saved values. Switches and drop-downs submit immediately. Leaving Overview clears any unsubmitted auth key |
| Logs | Search the last 600 lines from either source and combine the search with severity filters. Copies preserve original timestamps and complete multi-line records. Confirming **Clear logs** clears both sources, their rotated copies and login output, including hidden records |

## Command line

```sh
su -c 'tsctl status'                 # status
su -c 'tsctl login'                  # print the login link
su -c 'tsctl restart'                # restart tailscaled (after changing settings)
su -c 'tsctl config set TS_SOCKS5 1'
su -c 'tsctl update check'           # check for a new official version
su -c 'tsctl update apply'           # quick update (no reboot)
su -c 'tsctl update status'          # progress of a quick update running in the background
su -c 'tsctl rollback'               # restore the binaries from before the update
su -c 'tsctl logs tailscaled 200'
su -c 'tsctl doctor --summary'       # preview a concise diagnostic report
su -c 'tsctl doctor'                 # local diagnostics, redact before sharing
su -c 'tailscale status'             # the official CLI, pointed at this module's daemon
```

If `/system/bin` is not mounted (for example KernelSU without the metamodule), replace `tsctl` above with `/data/adb/modules/tailscale_xio/scripts/tsctl`.

## Settings

Settings live in `/data/adb/tailscale_xio/config/settings.conf` and can also be edited in the WebUI. Settings starting with `TS_` take effect after `tsctl restart`.

Overview and `tsctl status` list settings that differ from those used to start the current daemon. Restoring a value clears its restart reminder. While stopped, settings apply on the next start. Use decimal ports without leading zeros. Proxy ports must be in the range 1–65535. Only `TS_PORT` accepts `0`.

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
| `UPDATE_MIRRORS` | `https://dl.tailscale.com` | Up to three comma-separated HTTPS archive fallback roots. Empty disables archive fallback |
| `UPDATE_PROXY` | empty | Proxy for quick updates only. Empty uses direct access. Does not change device or tailnet routing |
| `STATUS_IN_DESCRIPTION` | `1` | Show live status in the module description |
| `KEEP_DATA_ON_UNINSTALL` | `1` | Keep the login state when the module is removed |
| `LOG_MAX_KB` | `1024` | Rotation threshold of 64–102400 KB per log file. The supervisor checks about once a minute and retains one previous copy. No restart needed |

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

MagicDNS names (`*.ts.net`) can only be routed by domain to this outbound when sing-box can see the domain, which means sniffing enabled or FakeIP in use. Using 100.x addresses directly is the simplest option. Proxies are off by default. Any app on the phone can use a listener on `127.0.0.1` or `[::1]`. The WebUI asks for confirmation before you expose a listener to other devices.

## Updates

- **Normal path**: CI build → GitHub Release → `update.json` → the root manager offers the update → install and reboot. CI verifies the TLS certificate and SHA-256 when it downloads the official tarball; this is the most reliable channel.
- **Quick update**: needs Android's `/system/bin/curl` and a verifiable HTTPS connection. The module verifies the SHA-256 of the official tarball, saves the current binaries and state, then swaps versions. A node that was online must come back as `Running`. If the module requires recovery, run `tsctl rollback`. When the system curl is unavailable, install the Release ZIP through the root manager.
  The WebUI runs quick updates in the background. Reopen the page to follow a running update. The progress bar shows bytes, elapsed time and retry count. When the server supplies a total, the percentage uses the full archive size even after a resume. Verification, backup and restart have separate phase labels.
  If an operation fails, the dialog explains why and links to the `tsctl` log. Reopen the page to see a failed or interrupted background task in the Versions card. If only the download was interrupted, check the logs and retry. Haptic feedback requires a host with vibration support and can be turned off in Settings. Reduced motion disables both animation and haptics.
- Versions are `v<Tailscale version>-r<module revision>`. `versionCode` uses `YYYYMMDDNN` so that it always increases.

Tap **Run in background** to browse devices and logs during an update, then **View progress** to return. Minimizing the dialog keeps the task running. With no version argument, `tsctl update apply` keeps the installed version when metadata lists an older one. Updates and rollbacks stage and verify both programs in the destination directory before stopping the daemon. A regular rollback preserves the current login. Recovery after an interrupted swap follows the saved recovery marker.

## Downloads and proxies

Open **Overview → Versions → Update downloads**, or find the same card in Settings. These settings apply to on-device quick updates. The root manager downloads the module ZIP and `update.json` separately.

### Download order

1. The [primary server](https://pkgs.tailscale.com/stable/) supplies the version list and SHA-256 digest. Failed requests use the [official fallback](https://dl.tailscale.com/stable/). If both are unavailable, the update stops.
2. Archives use the primary first, then the configured list. By default the list contains the official fallback. Enter up to three HTTPS roots, one per line. Keep the official fallback first if possible. Choose **Reset to defaults**, then save to restore it and clear the proxy.
3. Each root must serve `/<track>/tailscale_<version>_<arch>.tgz`. For example, `https://mirror.example.org/ts` would serve `/ts/stable/tailscale_1.106.5_arm64.tgz`. This example domain is a placeholder.
4. Retries on the same server can resume. Switching servers discards partial data. A checksum mismatch moves to the next source. If no archive matches the official digest, nothing is unpacked or installed.

The two official domains may share a network path. Progress shows the source, received bytes and retry count. Without a total size the UI omits the percentage.

### Testing a proxy

Use a reachable HTTP, HTTPS, SOCKS5 or SOCKS5h endpoint in `scheme://host:port` format. On the phone, `127.0.0.1` refers to the phone itself. SOCKS5h resolves the destination through the proxy. Use a proxy without authentication. Keep usernames, passwords, tokens and query parameters out of the settings.

**Test proxy** requests the official version list through the entered proxy and checks HTTPS and the version field. Each official server has a 10-second timeout. A successful result shows the source and request duration. This test leaves saved settings and the update cache unchanged. It does not verify large transfers.

Saving a new proxy runs this check automatically, reusing a successful result on the same form for up to 30 seconds. A failure lets you cancel or explicitly choose **Save anyway**. A failed proxy never triggers a direct connection. Changes take effect on the next check or quick update without a daemon restart.

In a root shell on the phone, replace the sample port with the port of your own proxy.

```sh
tsctl update test-proxy socks5h://127.0.0.1:1080 --json
tsctl config set UPDATE_PROXY socks5h://127.0.0.1:1080
tsctl update test-proxy --json
tsctl config set UPDATE_MIRRORS https://dl.tailscale.com
tsctl config set UPDATE_PROXY ''
tsctl update check --json
```

## Troubleshooting

| Symptom | What to check |
| --- | --- |
| curl 5 or 6 | Proxy or destination DNS respectively. Try `socks5h` if remote resolution is supported |
| curl 7 or 28 | Proxy service, address and port. A timeout can also indicate an upstream issue |
| CONNECT 407 or 403 | Proxy authentication required or access denied. Check the rules and use a port without authentication |
| curl 35 or 60 | Device clock, TLS connection and certificate chain. Keep verification enabled |
| curl 97 | SOCKS protocol, authentication requirements and upstream connectivity |
| Checksum mismatch | Confirm the mirror serves the original archive for your track and architecture, or restore defaults |
| Interrupted update | Check `tsctl update status --json`. If recovery is required, use the Versions card or `tsctl rollback`. Legacy migration recovery uses `tsctl migrate restore` |
| Invalid saved proxy | Checks and downloads pause. Enter and test a replacement in **Update downloads**. To connect directly, save an empty field and confirm |
| Supervisor stopped | When a short interruption is acceptable, run `tsctl restart` to restore supervision. `tsctl start` will refuse to run a second daemon |

## Privacy and diagnostics

- State, backup and migration files can contain private node keys. Never upload the data directory, raw diagnostics, login links, auth keys or unredacted screenshots.
- Start with **Logs → Diagnostic summary** or `tsctl doctor --summary`. Review before copying. This includes build and version numbers, architecture, root manager, update track, service and proxy status, pending setting names and backup and recovery indicators. It skips logs and network tests.
- `tsctl doctor` masks update proxy, mirror and extra argument settings. Network checks and logs can still expose hostnames, IP addresses, account names and private domains. Include only the relevant redacted lines, module version, architecture, phase and error code in reports.
- Uninstall keeps login data by default. Back up separately before disabling **Keep login state on uninstall** and confirming. The uninstaller requires a single unambiguous `KEEP_DATA_ON_UNINSTALL=0` entry to remove data. Duplicate or malformed entries keep the data.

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

The Release workflow uses six-hour windows starting at 00:00, 06:00, 12:00 and 18:00 UTC. [GitHub can delay or drop scheduled events](https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows#schedule), so it requests a run at minutes 13 and 43 of each hour. The first successful check in a window, including any required release, records a small Actions cache entry. Later runs in that window skip the upstream request. A failed check can retry at the next trigger. A missing cache entry allows an extra check. Manual runs always proceed.

**Follow-up checks** use GitHub [environment wait timers](https://docs.github.com/en/actions/reference/workflows-and-actions/deployments-and-environments#wait-timer). The first scheduled event in each window also prepares checks for the next three windows. The first delay rounds up to whole hours to target the first hour of the next window. The other two checks wait another 6 and 12 hours. They share the normal release lock and success markers. Follow-ups never start another batch, so a long interruption in cron delivery can still leave gaps.

In **Actions → Release**, `current` runs immediately. The `next` and `later` jobs can show as waiting without occupying a runner or the release lock. Inspect each job's **Plan** step and summary to verify the actual check time, trigger and result. The root manager controls when the phone refreshes its update manifest.

Forks use cron alone by default. To enable follow-ups, create `xio-check-1h` through `xio-check-6h` and `xio-check-12h` in **Settings → Environments**. Set their wait timers to 60, 120, 180, 240, 300, 360 and 720 minutes respectively. Then set the repository variable `XIO_CHECK_TIMERS` to `true`. To prepare the first batch immediately, run Release on the default branch with `prepare_followups` checked. Turning the variable off stops new batches. Pending jobs still run.

A failed release opens or updates the `Release workflow is failing` issue. Recovery closes it automatically.

## Development

Use an isolated Linux environment with Bash, BusyBox, ShellCheck, Python 3, curl, OpenSSL, zip and unzip. The release tests require jq and the schedule tests require PyYAML. Browser tests require Playwright and Chromium. Run the suites in sequence with the required system privileges. Concurrent test daemons can trigger the check for another `tailscaled` instance.

```sh
tools/test/run-tests.sh            # shellcheck, plus functional tests of tsctl, the installer and the uninstaller under busybox ash, against mock binaries
bash tools/test/release-tests.sh   # offline release planning, version and changelog checks in a temporary directory
python3 tools/test/schedule-tests.py  # offline checks of UTC windows, delays and early starts
python3 tools/test/webui_e2e.py    # Playwright end-to-end test of the WebUI, which also writes screenshots
tools/build.sh --arch arm64        # package the latest stable version into dist/
```

For offline builds, pass `--ts-version` and `--tarball-dir`. Supply an official `tailscale_<version>_<arch>.tgz` and matching `.tgz.sha256` for each architecture. If the first archive lacks `LICENSE`, place the corresponding `tailscale_<version>.LICENSE` alongside it or the build will try to fetch the license. To reproduce a package, use the same `SOURCE_DATE_EPOCH`, tools and inputs.

Open `module/webroot/index.html` directly in a desktop browser to get a preview with sample data, which makes UI work easier.

## Known limitations

- Userspace mode is the default. Exit nodes and subnet routes apply to local proxy traffic, and MagicDNS does not take over Android system DNS. External names may fail to resolve through the proxy if `/etc/resolv.conf` is missing.
- Kernel TUN mode (`TS_TUN="tailscale0"`) depends on the device. The official Linux binaries can install routing rules that conflict with Android's netd. Check peer and LAN gateway connectivity after changing networks.
- For `open /etc/resolv.conf: no such file or directory`, confirm **Use system DNS** in Overview or run `tsctl ts set --accept-dns=false`. This changes the DNS preference on this node only. MagicDNS and private names may stop resolving. If a stale warning remains, run `tsctl restart` when a short interruption is acceptable. Restore the preference with `tsctl ts set --accept-dns=true`.
- When peers offer subnets, `--accept-routes=false` means this device is ignoring those routes. Check for LAN overlap before enabling routes you need.
- Logs group repeated Netlink rule deletion parse errors for attribute 20 of length 8. Expand to see individual records and times. Counts, copy order and on-device logs are preserved. The module ships the official binary with its original parser.

## License

[BSD 3-Clause](LICENSE). The Tailscale binaries bundled in the module are also BSD 3-Clause; the license text is at `licenses/tailscale-LICENSE` inside the zip.
