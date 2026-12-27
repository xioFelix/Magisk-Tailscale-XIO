# Changelog

## Unreleased

## v1.106.6-r3 (2026-12-27)

- Tailscale 1.106.6 ([release notes](https://tailscale.com/changelog))
- Show which daemon settings are active and which require a restart, including changes made from a terminal. Keep unsaved form edits across tab switches and warn before exposing a proxy or deleting node data on uninstall.
- Filter devices by availability or exit node capability. Search by OS, name or address and expand a device to copy its hostname, MagicDNS name or individual IP addresses.
- Search logs by message and timestamp, copy matching records with their original times, and preview a limited diagnostic report with `tsctl doctor --summary`. Adjust the log rotation threshold without restarting.
- Minimize quick update progress while browsing devices and logs. Preserve keyboard focus, label controls for assistive technology and flag stale data after a failed refresh.
- Verify both staged programs before interrupting the running daemon, keep backups available after failed recovery, and prevent automatic downgrades. Retry malformed metadata on the official fallback and pause downloads when a saved proxy is invalid.
- Preserve existing settings during interrupted writes. Detect missing supervision and clean up leftover temporary files at boot. Keep login data if the uninstall setting is ambiguous.
- Require checksums for local archives, support offline license files, and validate release numbering and package contents before publishing.

## v1.106.6-r2 (2026-12-21)

- Tailscale 1.106.6 ([release notes](https://tailscale.com/changelog))
- Fix blank pages, oversized icons and misplaced navigation when a WebUI host caches assets from another module or an earlier version. Packaged CSS and JavaScript filenames now include the module name and a content hash.
- Offer a confirmed switch to Android system DNS when Tailscale reports a missing `/etc/resolv.conf`. Merge duplicate messages and explain disabled subnet routes separately. Upgrades leave DNS and routing preferences unchanged.
- Show kernel TUN guidance in Settings. Group repeated Netlink attribute 20 parsing errors in Logs while preserving each record, error counts and copy order.

## v1.106.6-r1 (2026-12-15)

- Tailscale 1.106.6 ([release notes](https://tailscale.com/changelog))

## v1.106.5-r2 (2026-12-14)

- Tailscale 1.106.5 ([release notes](https://tailscale.com/changelog))
- Add redacted WebUI screenshots and quick update GIFs to the English and Simplified Chinese guides.
- Try the official fallback after download failures. Support ordered HTTPS archive mirrors and a dedicated update proxy. Check archives against official SHA-256 digests before unpacking.
- Test proxy connectivity before saving. Report connection, DNS, authentication, TLS and upstream errors without exposing proxy addresses in diagnostics.
- Improve large-text and small-screen layouts. Package only runtime files and use generic preview device names.
- Keep the module description in sync when status display is turned off or back on while the supervisor runs.
- Show real download progress and retry counts in the WebUI, including resumed transfers. If the server omits the total, show bytes received without guessing a percentage.
- Keep failure details visible with a shortcut to the `tsctl` log. Report release-list, checksum, installation and recovery failures separately.
- Allow another update or rollback in the same session, including recovery from interrupted installation. Prevent overlapping workers from overwriting progress.
- Add spring transitions, optional haptic feedback and reduced-motion support.
- Quick update from the WebUI no longer fails halfway through. The update runs in a detached worker and the page polls `tsctl update status`, so a 40 MB download is no longer tied to the WebUI shell call, which the manager app could freeze or kill together with its own cgroup. The page shows the current phase and how long it has been running, and picks the update back up if it is reopened while one is in progress.
- Retry and resume the Tailscale tarball download up to three times, and say what actually went wrong. A failed quick update used to leave only "download over verified HTTPS failed" in the UI and nothing at all in `tsctl.log`; it now reports the curl error and exit code, and logs it as an error.
- Log `tsctl update check` results, and every failed update or rollback, so a failure is never silent in the log again.
- Do not roll back when the node was already offline before the update. A node that could not reach the control server reported `NoState` after the swap and was treated as a broken binary; it is now accepted, because a network problem is not a binary problem. The failure message also names the backend state instead of only saying the update "did not become healthy".
- The WebUI log view folds a multi-line `tailscaled` record back into one row. Go writes a single record as several lines with the timestamp on the first one, so one failed dial used to appear as three rows and was counted three times by the severity filter.
- Show "updating" in the module description and in the WebUI while a quick update runs, instead of the module looking stopped.

## v1.106.5-r1 (2026-12-12)

- Tailscale 1.106.5 ([release notes](https://tailscale.com/changelog))

## v1.106.4-r4 (2026-12-06)

- Tailscale 1.106.4 ([release notes](https://tailscale.com/changelog))
- Colour the WebUI log view by severity (error / warning / throttled / debug), with a left stripe and a level badge per line, and filter chips that show how many lines are errors or warnings.
- Show `tailscaled` log timestamps in local time. `tailscaled` is a Go program and Android has no `/etc/localtime`, so it logs in UTC while `tsctl` logs in local time; the two used to be hours apart.
- Split the README into an English default (`README.md`) and a Chinese translation (`README.zh-CN.md`), with a language switcher on both.
- Fix two build assertions in the test suite that passed on empty output when `zip` was missing.

## v1.106.4-r3 (2026-12-06)

- Tailscale 1.106.4 ([release notes](https://tailscale.com/changelog))
- Stage migration from magisk-tailscaled without interrupting the existing node. Prepare the switch explicitly and restore the legacy boot path if needed.
- Require verified HTTPS and a trusted system curl for on-device updates. Serialize service changes and verify recovery before reporting success.
- Open current and legacy WebUI X activities from Magisk. Add native ARM64 and browser coverage to CI.

## v1.106.4-r2 (2026-12-06)

- Tailscale 1.106.4 ([release notes](https://tailscale.com/changelog))
- 32-bit ARM (`arm`) builds are now published alongside `arm64`.
- Build and release hardening, no change in module behaviour: actions pinned to commit SHAs, job timeouts, cached Tailscale tarballs, and an issue opened automatically when a scheduled release fails.

## v1.106.4-r1 (2026-12-06)

- Tailscale 1.106.4 ([release notes](https://tailscale.com/changelog))
- First release: a from-scratch rewrite replacing magisk-tailscaled.
- Supervisor with crash restart and exponential backoff; follows module enable/disable live.
- Migrates the login state from magisk-tailscaled, so the node keeps its 100.x address.
- WebUI (KernelSU / APatch built in; WebUI X or KsuWebUIStandalone on Magisk).
- Optional local SOCKS5 / HTTP proxies for apps on the phone.
- On-device quick update with SHA-256 check and automatic rollback.
- Releases follow official Tailscale stable versions automatically.
- Reports "<manufacturer>-<model>" as hostname (private UTS namespace), matching magisk-tailscaled.
