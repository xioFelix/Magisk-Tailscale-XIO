#!/usr/bin/env python3
"""End-to-end test of the WebUI against the real tsctl and mock binaries.

Loads webroot/index.html in headless Chromium with a fake `window.ksu` bridge
that runs each command through busybox, the same way the KernelSU manager
runs them on a phone. Saves screenshots to the directory given as argv[1].

Needs: playwright (python) with Chromium, busybox, bash.
Copyright (c) 2026 xioFelix. Licensed under the BSD 3-Clause License.
"""
import atexit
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
shutil.copytree(ROOT / "module", moddir)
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

        if scheme == "light":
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
    page.click("[data-action=check-update]")
    page.wait_for_selector("[data-action=apply-update]")
    # The quick update runs in a detached worker and the page polls its
    # progress, so the whole flow has to work without a long shell call.
    page.click("[data-action=apply-update]")
    page.wait_for_selector("#dialog-ok")
    page.click("#dialog-ok")
    page.wait_for_function("document.querySelector('#snackbar').textContent.includes('1.108.0')", timeout=60000)
    snack = page.inner_text("#snackbar")
    expect("1.108.0" in snack, f"preview: quick update reports success ({snack})")
    page.wait_for_function("document.querySelector('#busy').hidden")
    expect("1.108.0" in page.inner_text("#tab-overview"), "preview: overview shows the new version")
    page.screenshot(path=str(OUT / "preview-en.png"), full_page=True)
    expect(not errors, f"preview: no page errors {errors}")
    ctx.close()
    browser.close()

print(f"\n{len(failures)} failure(s); screenshots in {OUT}")
sys.exit(1 if failures else 0)
