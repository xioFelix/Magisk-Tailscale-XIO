# Changelog

## Unreleased

- First release: a from-scratch rewrite replacing magisk-tailscaled.
- Supervisor with crash restart and exponential backoff; follows module enable/disable live.
- Migrates the login state from magisk-tailscaled, so the node keeps its 100.x address.
- WebUI (KernelSU / APatch built in; WebUI X or KsuWebUIStandalone on Magisk).
- Optional local SOCKS5 / HTTP proxies for apps on the phone.
- On-device quick update with SHA-256 check and automatic rollback.
- Releases follow official Tailscale stable versions automatically.
- Reports "<manufacturer>-<model>" as hostname (private UTS namespace), matching magisk-tailscaled.
