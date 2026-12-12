# Changelog

## Unreleased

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
