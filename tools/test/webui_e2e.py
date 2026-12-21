#!/usr/bin/env python3
"""End-to-end test of the WebUI against the real tsctl and mock binaries.

Loads webroot/index.html in headless Chromium with a fake `window.ksu` bridge
that runs each command through busybox, the same way the KernelSU manager
runs them on a phone. Saves screenshots to the directory given as argv[1].

Needs: playwright (python) with Chromium, busybox, bash.
Copyright (c) 2026 xioFelix. Licensed under the BSD 3-Clause License.
"""
import atexit
import json
import os
import pathlib
import shutil
import subprocess
import sys
import tempfile
import time

from playwright.sync_api import sync_playwright

ROOT = pathlib.Path(__file__).resolve().parents[2]
OUT = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else "webui-shots")
OUT.mkdir(parents=True, exist_ok=True)
BB = shutil.which("busybox")
TSCTL_ON_DEVICE = "/system/bin/sh /data/adb/modules/tailscale_xio/scripts/tsctl"

tmp = pathlib.Path(tempfile.mkdtemp())
moddir = tmp / "modules" / "tailscale_xio"
mock = tmp / "mock"
data = tmp / "data"
shutil.copytree(ROOT / "module", moddir, ignore=shutil.ignore_patterns("webroot"))
subprocess.run(["bash", str(ROOT / "tools/build-webui.sh"), str(moddir / "webroot")], check=True)
(moddir / "module.prop").write_text(
    (moddir / "module.prop.in").read_text()
    .replace("@VERSION@", "v1.106.4-r1").replace("@VERSION_CODE@", "2026120601")
    .replace("@DESCRIPTION@", "test").replace("@UPDATE_JSON@", "https://example.invalid/update.json"))
mock.mkdir()
script = (ROOT / "tools/test/run-tests.sh").read_text()
body = script.split("\nmake_mocks() {", 1)[1].split("\n}\n", 1)[0]
subprocess.run(["bash", "-c", 'make_mocks() {' + body + '\n}\nmake_mocks "$1" 1.106.4',
                "webui-test", str(moddir / "bin")], check=True)

env = dict(os.environ, MOCK_DIR=str(mock), TSX_DATA_DIR=str(data), TSX_POLL_INTERVAL="1",
           TSX_PKGS_BASE="https://127.0.0.1:1", TSX_DL_TRIES="1", NO_PROXY="127.0.0.1",
           LANG=os.environ.get("TEST_LANG", "zh_CN.UTF-8"))
TSCTL_HERE = f"{BB} sh {moddir}/scripts/tsctl"
calls = []


def run(cmd: str):
    calls.append(cmd)
    if cmd.startswith("am start"):
        return {"errno": 0, "stdout": "", "stderr": ""}
    p = subprocess.run([BB, "sh", "-c", cmd.replace(TSCTL_ON_DEVICE, TSCTL_HERE)],
                       capture_output=True, text=True, env=env, timeout=120)
    return {"errno": p.returncode, "stdout": p.stdout, "stderr": p.stderr}


def tsctl(*args):
    return subprocess.run([BB, "sh", f"{moddir}/scripts/tsctl", *args], capture_output=True, text=True, env=env)


@atexit.register
def cleanup():
    tsctl("stop")
    shutil.rmtree(tmp, ignore_errors=True)


tsctl("start").check_returncode()
time.sleep(2)

BRIDGE = """
window.ksu = {
  exec(cmd, opts, cb) { window.__tsxRun(cmd).then(r => window[cb](r.errno, r.stdout, r.stderr)); },
  toast(m) { console.log('toast', m); },
};
"""

failures = []


def expect(cond, name):
    print(("  ok   " if cond else "  FAIL ") + name)
    if not cond:
        failures.append(name)


with sync_playwright() as pw:
    browser = pw.chromium.launch()
    for scheme in ("light", "dark"):
        ctx = browser.new_context(viewport={"width": 390, "height": 844}, device_scale_factor=2,
                                  color_scheme=scheme, locale="zh-CN")
        page = ctx.new_page()
        errors = []
        page.on("pageerror", lambda e: errors.append(str(e)))
        page.on("console", lambda m: m.type == "error" and errors.append(m.text))
        page.expose_function("__tsxRun", run)
        page.add_init_script(BRIDGE)
        page.goto((moddir / "webroot" / "index.html").as_uri())
        page.wait_for_selector(".status-title")
        page.wait_for_timeout(500)
        title = page.inner_text(".status-title")
        expect(title == "已连接", f"[{scheme}] overview shows connected ({title})")
        expect("100.64.0.1" in page.inner_text("#tab-overview"), f"[{scheme}] overview shows the IPv4")
        page.screenshot(path=str(OUT / f"overview-{scheme}.png"), full_page=True)

        if scheme == "dark":
            # A real worker, a closed local port, and no external traffic.
            cache = data / "run" / "update.json"
            cache.write_text(json.dumps({"latest": "1.200.0", "track": "stable", "tlsVerified": True}))
            page.click("[data-action=refresh]")
            page.click("[data-action=apply-update]")
            page.click("#dialog-ok")
            page.wait_for_selector("#dialog .diagnostic")
            expect("curl 7" in page.inner_text("#dialog-body"), "worker failure includes curl error")
            expect("DNS" in page.inner_text("#dialog-body"), "network error gets a localized hint")
            page.wait_for_timeout(500)
            page.screenshot(path=str(OUT / "failure-dark.png"))
            page.click("#dialog-ok")
            page.wait_for_selector("[data-which=tsctl].active")
            page.wait_for_function("document.querySelector('#logbox').textContent.includes('curl 7')")
            expect("checksum download failed" in page.inner_text("#logbox"), "failure opens tsctl log")
            page.reload()
            page.wait_for_selector(".failure")
            expect("curl 7" in page.inner_text(".failure"), "failure stays visible after reopening")
            page.click("[data-action=check-update]")
            page.wait_for_selector("#dialog .diagnostic")
            expect("release list: curl 7" in page.inner_text("#dialog-body"), "check failure explains cause")
            page.keyboard.press("Escape")
            expect(not page.is_visible("#dialog"), "escape closes failure dialog")

        if scheme == "light":
            page.click("[data-action=sources]")
            page.wait_for_timeout(850)
            expect(page.input_value("#mirrors") == "https://dl.tailscale.com", "download defaults")
            page.screenshot(path=str(OUT / "sources.png"))
            page.fill("#mirrors", "https://mirror.example.org/ts\nhttps://dl.tailscale.com")
            page.fill("#update-proxy", "http://user@example.org:8080")
            page.click("[data-action=save-sources]")
            expect(page.get_attribute("#update-proxy", "aria-invalid") == "true", "reject proxy userinfo")
            page.fill("#update-proxy", "socks5h://127.0.0.1:1")
            page.click("[data-action=test-proxy]")
            page.wait_for_selector("#proxy-result.failure")
            expect("curl 7" in page.inner_text("#proxy-result") and "端口" in page.inner_text("#proxy-result"),
                   "failed proxy test identifies the connection issue")
            expect(tsctl("config", "get", "UPDATE_PROXY").stdout.strip() == "", "test does not save changes")
            page.screenshot(path=str(OUT / "proxy-failure.png"))
            page.click("[data-action=save-sources]")
            page.click("#dialog-cancel")
            expect(tsctl("config", "get", "UPDATE_PROXY").stdout.strip() == "", "cancel keeps last proxy")
            page.click("[data-action=save-sources]")
            page.click("#dialog-ok")
            page.wait_for_function("S.data.config.UPDATE_PROXY === 'socks5h://127.0.0.1:1'")
            expect(tsctl("config", "get", "UPDATE_MIRRORS").stdout.strip() ==
                   "https://mirror.example.org/ts,https://dl.tailscale.com", "save ordered mirrors")
            page.click("[data-action=reset-sources]")
            page.click("[data-action=save-sources]")
            page.wait_for_function("S.data.config.UPDATE_PROXY === ''")
            expect(tsctl("config", "get", "UPDATE_MIRRORS").stdout.strip() == "https://dl.tailscale.com",
                   "reset and save restores default mirror and clears proxy")
            page.click("[data-nav=devices]")
            page.wait_for_selector("#peer-list")
            page.screenshot(path=str(OUT / "devices-light.png"), full_page=True)

            page.click("[data-nav=settings]")
            page.wait_for_selector("#pref-accept-routes", state="attached")
            page.click("label.switch:has(#pref-accept-routes)")
            page.wait_for_timeout(1500)
            setlog = (mock / "set.log").read_text() if (mock / "set.log").exists() else ""
            expect("--accept-routes=true" in setlog, "settings: accept-routes switch calls tailscale set")
            page.click("label.switch:has(#cfg-TS_SOCKS5)")
            page.wait_for_selector(".banner.warn")
            conf = (data / "config" / "settings.conf").read_text()
            expect('TS_SOCKS5="1"' in conf, "settings: SOCKS5 switch writes settings.conf")
            page.fill("#hostname", "bad host!")
            page.click("[data-action=save-hostname]")
            expect("invalid" in page.get_attribute("#hostname", "class"), "settings: invalid hostname rejected")
            page.screenshot(path=str(OUT / "settings-light.png"), full_page=True)
            page.click(".banner.warn [data-action=restart]")
            page.wait_for_selector(".banner.warn", state="detached", timeout=30000)
            args = (mock / "tailscaled.args").read_text()
            expect("--socks5-server=127.0.0.1:1055" in args, "restart banner applies the SOCKS5 flag")

            page.click("[data-nav=logs]")
            page.wait_for_function("document.querySelector('#logbox') && document.querySelector('#logbox').textContent.includes('state')")
            page.screenshot(path=str(OUT / "logs-light.png"), full_page=True)

            (mock / "backend").write_text("NeedsLogin\n")
            page.click("[data-nav=overview]")
            page.wait_for_selector("[data-action=login]")
            page.click("[data-action=login]")
            page.wait_for_selector(".linkbox", timeout=40000)
            expect("login.example" in page.inner_text(".linkbox"), "login: link shown")
            page.screenshot(path=str(OUT / "login-light.png"), full_page=True)
            (mock / "backend").write_text("Running\n")

            tsctl("stop")
            page.click("[data-action=refresh]")
            page.wait_for_selector("[data-action=start]")
            expect(page.inner_text(".status-title") == "已停止", "stopped state shown")
            page.click("[data-action=start]")
            page.wait_for_selector("[data-action=down]", timeout=40000)
            expect(page.inner_text(".status-title") == "已连接", "start from the WebUI")

            tsctl("stop").check_returncode()
            migration = data / "migration"
            migration.mkdir()
            phase = migration / "phase"
            phase.write_text("pending\n")
            page.click("[data-action=refresh]")
            page.wait_for_function("document.querySelector('.status-title')?.textContent === '等待迁移'")
            expect(page.locator("[data-action=start]").count() == 0, "staged migration hides daemon start")
            phase.unlink()

            recovery = data / "backup" / "update-pending"
            recovery.write_text("online state\n")
            page.click("[data-action=refresh]")
            page.wait_for_function("document.querySelector('.status-title')?.textContent === '更新需要恢复'")
            expect(page.locator("[data-action=start]").count() == 0, "interrupted update hides daemon start")
            recovery.unlink()
            tsctl("start").check_returncode()
        expect(not errors, f"[{scheme}] no page errors {errors}")
        ctx.close()

    # Preview mode (no bridge), as in a desktop browser.
    ctx = browser.new_context(viewport={"width": 390, "height": 844}, device_scale_factor=2, locale="en-US")
    page = ctx.new_page()
    errors = []
    page.on("pageerror", lambda e: errors.append(str(e)))
    page.goto((moddir / "webroot" / "index.html").as_uri())
    page.wait_for_selector(".status-title")
    expect(page.inner_text(".status-title") == "Connected", "preview mode renders (en)")
    page.evaluate("""() => {
        Mock.state.config.TS_TUN = 'tailscale0';
        const missing = 'open /etc/resolv.conf: no such file or directory';
        Mock.state.status.Health = [missing, 'Tailscale failed to fetch the DNS configuration of your device: ' + missing,
            'Some peers are advertising routes but --accept-routes is false', 'other <issue>'];
        return refresh();
    }""")
    health = page.inner_text("#tab-overview")
    expect(health.count('/etc/resolv.conf') == 1 and 'other <issue>' in health, "DNS notices merge without hiding other issues")
    expect('Subnet routes are off' in health, "disabled subnet routes are explained separately")
    page.click("[data-action=system-dns]")
    page.click("#dialog-cancel")
    expect(page.evaluate("Mock.state.prefs.CorpDNS"), "cancelling DNS repair preserves preferences")
    page.click("[data-action=system-dns]")
    page.click("#dialog-ok")
    page.wait_for_selector("#busy", state="hidden")
    expect(page.evaluate("!S.data.prefs.CorpDNS && !S.data.prefs.RouteAll") and
           "Tailscale DNS is off" in page.inner_text("#tab-overview"), "DNS repair changes only DNS and explains a stale warning")
    page.click("[data-nav=settings]")
    expect("In userspace mode" not in page.inner_text("#tab-settings") and
           "/etc/resolv.conf" in page.inner_text("#tab-settings"), "kernel mode shows relevant DNS guidance")
    page.click("[data-nav=logs]")
    page.wait_for_selector("#logbar button")
    page.evaluate("""() => {
        const msg = 'monitor: ip rule deleted; failed to parse netlink message: invalid route message attributes: netlink: attribute 20 is not a uint8; length: 8';
        S.logLines = [msg, msg.replace('length: 8', 'length: 4'), msg].map((m, i) => '2026/12/21 08:00:0' + i + ' ' + m);
        paintLogs();
    }""")
    page.click("[data-level=err]")
    expect(page.inner_text("[data-level=err] b") == "3" and "length: 4" in page.inner_text("#logbox") and
           page.evaluate("S.logShown.length === 3 && S.logShown[1].endsWith('length: 4')"),
           "grouped netlink errors preserve counts, copy order and unrelated records")
    page.click(".log-group summary")
    expect(page.locator(".log-group .logline:visible").count() == 2, "individual netlink errors expand")
    page.evaluate("Mock.state.status.Health = []")
    page.click("[data-nav=overview]")
    page.wait_for_function("!S.loading")
    page.click("[data-action=check-update]")
    page.wait_for_selector("[data-action=apply-update]")
    # The quick update runs in a detached worker and the page polls its
    # progress, so the whole flow has to work without a long shell call.
    page.click("[data-action=apply-update]")
    page.wait_for_selector("#dialog-ok")
    page.click("#dialog-ok")
    page.wait_for_selector('#progress[aria-valuenow="50"]')
    page.wait_for_timeout(710)
    expect("20.0 MiB / 40.0 MiB" in page.inner_text("#transfer-size"), "preview: measured progress")
    page.screenshot(path=str(OUT / "download.png"))
    page.wait_for_function("document.querySelector('#snackbar').textContent.includes('1.108.0')", timeout=60000)
    snack = page.inner_text("#snackbar")
    expect("1.108.0" in snack, f"preview: quick update reports success ({snack})")
    page.wait_for_function("document.querySelector('#busy').hidden")
    expect("1.108.0" in page.inner_text("#tab-overview"), "preview: overview shows the new version")
    page.screenshot(path=str(OUT / "preview-en.png"), full_page=True)
    page.click("[data-action=rollback]")
    page.click("#dialog-ok")
    page.wait_for_function("document.querySelector('#snackbar').textContent.includes('1.106.4')")
    expect(not page.is_visible("[data-action=rollback]"), "rollback works without a page reload")
    page.set_viewport_size({"width": 320, "height": 640})
    page.evaluate("""() => {
        window.pulses = [];
        navigator.vibrate = p => window.pulses.push(p);
        busy('start');
        showProgress({phase:'download', version:'1.108.0', elapsed:8,
                      download:{bytes:4096, total:null, attempt:2, tries:3}});
    }""")
    expect(page.get_attribute("#progress", "aria-valuenow") is None and
           page.inner_text("#transfer-size") == "4.0 KiB", "unknown size has no fake percentage")
    expect("Attempt 2 of 3" in page.inner_text("#transfer-retry"), "retry count shown")
    expect(page.evaluate("document.documentElement.scrollWidth <= innerWidth"), "320px layout fits")
    page.evaluate("busy()")
    page.click("[data-nav=settings]")
    expect(page.evaluate("pulses.length") == 1, "navigation requests one haptic pulse")
    page.click("label.switch:has(#haptics)")
    page.click("[data-nav=overview]")
    expect(page.evaluate("pulses.length") == 1, "haptic feedback can be disabled")
    page.click("[data-nav=settings]")
    page.click("label.switch:has(#haptics)")
    page.emulate_media(reduced_motion="reduce")
    count = page.evaluate("pulses.length")
    page.click("[data-nav=overview]")
    expect(page.evaluate("pulses.length") == count and
           page.evaluate("getComputedStyle(document.querySelector('#tab-overview')).animationName") == "none",
           "reduced motion disables animations and haptics")
    expect(not errors, f"preview: no page errors {errors}")
    ctx.close()
    # A shared WebView may return another module's assets for these common URLs.
    ctx = browser.new_context(viewport={"width": 347, "height": 754}, device_scale_factor=3.5,
                              is_mobile=True, has_touch=True, locale="zh-CN")
    page = ctx.new_page()
    page.route("**/style.css", lambda route: route.fulfill(content_type="text/css", body="nav { position: static }"))
    page.route("**/app.js", lambda route: route.fulfill(content_type="text/javascript", body="/* another module */"))
    page.route("**/tailscale-xio.js", lambda route: route.fulfill(content_type="text/javascript", body="/* previous build */"))
    page.route("**/tailscale-xio.css", lambda route: route.fulfill(content_type="text/css", body="nav { position: static }"))
    page.goto((moddir / "webroot" / "index.html").as_uri())
    page.evaluate("""() => {
        document.documentElement.style.setProperty('--window-inset-top', '39px');
        document.documentElement.style.setProperty('--window-inset-bottom', '16px');
    }""")
    page.wait_for_selector(".status-title")
    for tab in ("overview", "devices", "settings", "logs"):
        page.tap(f"[data-nav={tab}]")
        page.wait_for_selector(f"#tab-{tab} .card")
        expect(page.evaluate("""() => {
            const rect = selector => document.querySelector(selector).getBoundingClientRect();
            return rect('.title').top >= 39 && rect('nav').bottom === innerHeight &&
                rect('nav .active').bottom <= innerHeight - 16 &&
                document.documentElement.scrollWidth <= innerWidth;
        }"""), f"shared WebView: {tab} fits between system bars")
    ctx.close()
    # Stress translations, enlarged text, long unbroken labels and short viewports.
    for locale, width, height, size in [("zh-CN", 320, 640, 24), ("en-US", 360, 740, 24),
                                        ("en-US", 640, 320, 20), ("zh-CN", 768, 900, 16)]:
        ctx = browser.new_context(viewport={"width": width, "height": height}, locale=locale,
                                  reduced_motion="reduce", color_scheme="dark" if size == 24 else "light")
        page = ctx.new_page()
        page.goto((moddir / "webroot" / "index.html").as_uri())
        page.wait_for_selector(".status-title")
        page.evaluate("""size => {
            document.documentElement.style.fontSize = size + 'px';
            S.data.status.CurrentTailnet.Name = 'demo'.repeat(35);
            S.data.status.Peer.a.DNSName = 'long'.repeat(24) + '.example.org';
            S.data.status.Health = ['long'.repeat(50)];
            render();
        }""", size)
        for tab in ("overview", "settings", "devices", "logs"):
            page.click(f"[data-nav={tab}]")
            page.wait_for_timeout(350)
            issues = page.evaluate("""() => {
                const bad = [];
                if (document.documentElement.scrollWidth > innerWidth) bad.push('viewport');
                for (const el of document.querySelectorAll(
                    '.card,.field-head,.kv-row,.peer,.tabbar,.appbar,.btn-row,.logbox,.btn,.network-intro')) {
                    if (!el.offsetWidth) continue;
                    if (el.scrollWidth > el.clientWidth + 1) bad.push(el.className);
                    const boxes = [...el.children].filter(c => c.offsetWidth).map(c => c.getBoundingClientRect());
                    for (let i=0; i<boxes.length; i++) for (const b of boxes.slice(i+1)) {
                        const a = boxes[i];
                        if (Math.min(a.right,b.right)-Math.max(a.left,b.left)>1 &&
                            Math.min(a.bottom,b.bottom)-Math.max(a.top,b.top)>1) bad.push('overlap ' + el.className);
                    }
                }
                return bad;
            }""")
            expect(not issues, f"{locale} {width}px/{size}px {tab} layout {issues}")
        ctx.close()
    browser.close()

print(f"\n{len(failures)} failure(s); screenshots in {OUT}")
sys.exit(1 if failures else 0)
