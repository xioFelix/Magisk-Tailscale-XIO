#!/usr/bin/env bash
# Offline test suite: shellcheck plus functional tests of tsctl, the
# installer and the uninstaller against mock tailscale binaries, all under
# busybox ash like on a device. Needs: bash, busybox, python3, openssl, shellcheck.
#
# Copyright (c) 2026 xioFelix. Licensed under the BSD 3-Clause License.
set -uo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
BB=$(command -v busybox) || { echo "busybox is required" >&2; exit 1; }
case $(uname -m) in
  aarch64 | arm64) INSTALL_ARCH=arm64 TARBALL_ARCH=arm64 ;;
  armv[5-8]*) INSTALL_ARCH=arm TARBALL_ARCH=arm ;;
  x86_64 | amd64) INSTALL_ARCH=x64 TARBALL_ARCH=amd64 ;;
  i?86 | x86) INSTALL_ARCH=x86 TARBALL_ARCH=386 ;;
  *) echo "unsupported test architecture: $(uname -m)" >&2; exit 1 ;;
esac
PASS=0 FAIL=0
T=$(mktemp -d)
HTTP_PID=
cleanup() {
  [ -n "${MODDIR:-}" ] && TSX_DATA_DIR=$DATA "$BB" sh "$MODDIR/scripts/tsctl" stop > /dev/null 2>&1
  [ -n "$HTTP_PID" ] && kill "$HTTP_PID" 2> /dev/null
  pkill -f "$T/" 2> /dev/null
  rm -rf "$T"
}
trap cleanup EXIT

ok() { PASS=$((PASS + 1)); printf '  \033[32mok\033[0m   %s\n' "$1"; }
bad() { FAIL=$((FAIL + 1)); printf '  \033[31mFAIL\033[0m %s\n' "$1"; [ -n "${2:-}" ] && printf '       %s\n' "$2"; }
check() { # check "name" command...
  local name=$1
  shift
  if "$@" > /dev/null 2>&1; then ok "$name"; else bad "$name"; fi
}
rejects() { ! "$@"; }
wait_until() { # wait_until SECONDS command...
  local n=$1 i=0
  shift
  while [ $i -lt $((n * 4)) ]; do
    "$@" > /dev/null 2>&1 && return 0
    sleep 0.25
    i=$((i + 1))
  done
  return 1
}

# A stand-in for a "foreign" tailscaled: a real executable at that path that
# just stays alive, so /proc/<pid>/{comm,exe} look right. Copying `sleep` is not
# enough on distros where coreutils is a single multicall binary: it dispatches
# on argv[0] and dies with "coreutils: unknown program 'tailscaled'", leaving
# the test with a process that already exited. Compile a tiny sleeper instead,
# and fall back to the copy where there is no compiler.
foreign_binary() { # foreign_binary PATH
  if command -v cc > /dev/null 2>&1; then
    printf '#include <unistd.h>\nint main(void) { for (;;) sleep(3600); }\n' > "$T/sleeper.c" &&
      cc -o "$1" "$T/sleeper.c" 2> /dev/null && return 0
  fi
  cp "$(command -v sleep)" "$1"
}

echo "== shellcheck"
SC_FILES=(module/scripts/tsctl module/scripts/common.sh module/scripts/update.sh module/scripts/migration.sh module/customize.sh
  module/service.sh module/action.sh module/uninstall.sh module/system/bin/tailscale module/system/bin/tsctl)
if command -v shellcheck > /dev/null; then
  if out=$(cd "$ROOT" && shellcheck -s sh -x "${SC_FILES[@]}" 2>&1) &&
    out2=$(cd "$ROOT" && shellcheck tools/build.sh tools/build-webui.sh tools/release.sh tools/test/*.sh 2>&1); then
    ok "shellcheck clean"
  else
    bad "shellcheck" "$out ${out2:-}"
  fi
else
  echo "  (shellcheck not installed, skipped)"
fi

echo "== syntax under busybox ash"
for f in module/scripts/tsctl module/scripts/common.sh module/scripts/update.sh module/scripts/migration.sh module/customize.sh \
  module/service.sh module/action.sh module/uninstall.sh; do
  check "ash -n $f" "$BB" sh -n "$ROOT/$f"
done

# ---------------------------------------------------------------------------
# Fixture: an installed module with mock binaries
# ---------------------------------------------------------------------------

MOCK=$T/mock
DATA=$T/data
MODDIR=$T/adb/modules/tailscale_xio
mkdir -p "$MOCK" "$T/adb/modules"

# make_mocks DIR VERSION [crash]
make_mocks() {
  local dir=$1 v=$2 crash=${3:-}
  mkdir -p "$dir"
  cat > "$dir/tailscaled" << EOF
#!/bin/sh
# mock tailscaled $v
sock=
state=
for a in "\$@"; do
  case \$a in
    --socket=*) sock=\${a#--socket=} ;;
    --state=*) state=\${a#--state=} ;;
    --version) echo "$v"; exit 0 ;;
  esac
done
echo "\$\$" > "\$MOCK_DIR/tailscaled.pid"
echo "\$*" > "\$MOCK_DIR/tailscaled.args"
echo "$v" > "\$MOCK_DIR/daemon_version"
cat /proc/sys/kernel/hostname > "\$MOCK_DIR/hostname"
echo "mock tailscaled $v starting (HOME=\$HOME)"
[ ! -f "\$MOCK_DIR/state.$v" ] || cp "\$MOCK_DIR/state.$v" "\$state"
if [ -n "$crash" ] || [ -f "\$MOCK_DIR/crash" ]; then echo "mock: crash"; exit 3; fi
: > "\$sock"
trap 'echo "mock tailscaled: TERM"; rm -f "\$sock"; exit 0' TERM INT
while :; do sleep 1; done
EOF
  cat > "$dir/tailscale" << EOF
#!/bin/sh
# mock tailscale CLI $v
sock=
while [ \$# -gt 0 ]; do case \$1 in --socket=*) sock=\${1#--socket=}; shift ;; *) break ;; esac; done
cmd=\${1:-}; [ \$# -gt 0 ] && shift
[ "\$cmd" = version ] && { echo "$v"; echo "  tailscale commit: mock"; exit 0; }
p=\$(cat "\$MOCK_DIR/tailscaled.pid" 2>/dev/null)
if [ ! -e "\$sock" ] || ! kill -0 "\$p" 2>/dev/null; then echo "failed to connect to local tailscaled" >&2; exit 1; fi
bs=\$(cat "\$MOCK_DIR/backend" 2>/dev/null || echo Running)
url=\$(cat "\$MOCK_DIR/authurl" 2>/dev/null)
dv=\$(cat "\$MOCK_DIR/daemon_version")
[ ! -f "\$MOCK_DIR/backend.\$dv" ] || bs=\$(cat "\$MOCK_DIR/backend.\$dv")
case \$cmd in
  status)
    printf '{\n\t"Version": "%s-tmock",\n\t"BackendState": "%s",\n\t"AuthURL": "%s",\n\t"TailscaleIPs": [\n\t\t"100.64.0.1",\n\t\t"fd7a:115c:a1e0::1"\n\t],\n\t"Self": {\n\t\t"ID": "n0",\n\t\t"HostName": "mock",\n\t\t"DNSName": "mock.tail0.ts.net.",\n\t\t"TailscaleIPs": [\n\t\t\t"100.64.0.1"\n\t\t]\n\t},\n\t"Health": [],\n\t"Peer": {},\n\t"ClientVersion": {\n\t\t"LatestVersion": "9.9.9"\n\t}\n}\n' "\$dv" "\$bs" "\$url" ;;
  ip) if [ "\${1:-}" = -6 ]; then echo fd7a:115c:a1e0::1; else echo 100.64.0.1; fi ;;
  debug)
    case \${1:-} in
      prefs) printf '{\n\t"Hostname": "",\n\t"RouteAll": false\n}\n' ;;
      localapi)
        echo "\$*" >> "\$MOCK_DIR/localapi.log"
        [ "\${4:-}" = - ] && cat >> "\$MOCK_DIR/localapi.body"
        case "\$*" in *login-interactive*) echo "https://login.example/a/fallback" > "\$MOCK_DIR/authurl" ;; esac
        case "\$*" in *"start -"*) grep -q tskey-auth-good "\$MOCK_DIR/localapi.body" && echo Running > "\$MOCK_DIR/backend" ;; esac ;;
    esac ;;
  set) echo "\$*" >> "\$MOCK_DIR/set.log" ;;
  login)
    echo "\$*" >> "\$MOCK_DIR/login.log"
    if [ -f "\$MOCK_DIR/nondefault" ]; then
      echo "Error: changing settings via 'tailscale up' requires mentioning all non-default flags" >&2; exit 1
    fi
    case "\$*" in
      *--auth-key=file:*)
        f=\${*##*--auth-key=file:}; f=\${f%% *}
        cp "\$f" "\$MOCK_DIR/authkey.seen"
        grep -q tskey-auth-good "\$f" && { echo Running > "\$MOCK_DIR/backend"; echo Success.; exit 0; }
        echo "invalid key" >&2; exit 1 ;;
    esac
    echo "https://login.example/a/abc123" > "\$MOCK_DIR/authurl"
    echo "To authenticate, visit: https://login.example/a/abc123"
    sleep 30 ;;
  logout) echo NeedsLogin > "\$MOCK_DIR/backend" ;;
  up) echo Running > "\$MOCK_DIR/backend" ;;
  down) echo Stopped > "\$MOCK_DIR/backend" ;;
  netcheck) echo "Report: mock" ;;
  *) echo "mock: unsupported \$cmd" >&2; exit 2 ;;
esac
EOF
  chmod 0755 "$dir/tailscaled" "$dir/tailscale"
}

# Build a real module zip from fake tarballs, then "install" it like Magisk does.
TB=$T/tarballs
TEST_PACKAGE=tailscale_1.106.4_$TARBALL_ARCH
make_mocks "$TB/$TEST_PACKAGE" 1.106.4
printf 'License fixture\n' > "$TB/$TEST_PACKAGE/LICENSE"
(cd "$TB" && tar -czf "$TEST_PACKAGE.tgz" "$TEST_PACKAGE" && sha256sum "$TEST_PACKAGE.tgz" > "$TEST_PACKAGE.tgz.sha256")

echo "== build"
if out=$(SOURCE_DATE_EPOCH=1700000000 bash "$ROOT/tools/build.sh" --ts-version 1.106.4 --version v1.106.4-r1 \
  --version-code 2026120601 --arch "$INSTALL_ARCH" --tarball-dir "$TB" --out "$T/dist" 2>&1); then
  ok "build.sh produced a zip"
else
  bad "build.sh" "$out"
fi
ZIP=$T/dist/tailscale_xio-v1.106.4-r1.zip
check "zip contains module.prop and WebUI entry point" unzip -t "$ZIP" module.prop webroot/index.html
webui_html=$(unzip -p "$ZIP" webroot/index.html)
for ext in css js; do
  digest=$(sha256sum < "$ROOT/module/webroot/tailscale-xio.$ext")
  asset=tailscale-xio.${digest:0:16}.$ext
  check "zip contains $asset" unzip -t "$ZIP" "webroot/$asset"
  check "WebUI loads $asset" grep -Fq "=\"$asset\"" <<< "$webui_html"
done
# Guard on the listing succeeding: without it a missing zip makes the negated
# grep pass, and the test reports success for a build that never happened.
check "zip has no module.prop.in" sh -c "unzip -l '$ZIP' > /dev/null 2>&1 && ! unzip -l '$ZIP' | grep -q module.prop.in"
check "module.prop rendered" sh -c "unzip -p '$ZIP' module.prop | grep -qx 'versionCode=2026120601'"
check "upstream license is bundled" sh -c "unzip -p '$ZIP' licenses/tailscale-LICENSE | grep -qx 'License fixture'"
check "no development files, state or local logs in the package" rejects grep -Eq '(^|/)(\.git|\.cache|tests?|tools|dist|__pycache__)/|\.(log|state|key|pem|tgz|pyc)$' <<< "$(unzip -Z1 "$ZIP")"
SUM1=$(sha256sum "$ZIP" 2> /dev/null | cut -d' ' -f1)
SOURCE_DATE_EPOCH=1700000000 bash "$ROOT/tools/build.sh" --ts-version 1.106.4 --version v1.106.4-r1 \
  --version-code 2026120601 --arch "$INSTALL_ARCH" --tarball-dir "$TB" --out "$T/dist2" > /dev/null 2>&1
SUM2=$(sha256sum "$T/dist2/tailscale_xio-v1.106.4-r1.zip" 2> /dev/null | cut -d' ' -f1)
# Two empty sums would compare equal, so require a sum to exist first.
check "build is reproducible" test -n "$SUM1" -a "$SUM1" = "$SUM2"

build_fixture() {
  SOURCE_DATE_EPOCH=1700000000 bash "$ROOT/tools/build.sh" --ts-version 1.106.4 --version v1.106.4-r1 \
    --version-code 2026120601 --arch "$INSTALL_ARCH" --tarball-dir "$TB" --out "$T/dist2" "$@"
}
check "bad architecture separator is rejected" rejects build_fixture --arch "$INSTALL_ARCH,"
check "duplicate architecture is rejected" rejects build_fixture --arch "$INSTALL_ARCH,$INSTALL_ARCH"
check "ambiguous versionCode is rejected" rejects build_fixture --version-code 000001
mv "$TB/$TEST_PACKAGE.tgz.sha256" "$TB/held.sha256"
check "missing local checksum stops the build" rejects build_fixture
mv "$TB/held.sha256" "$TB/$TEST_PACKAGE.tgz.sha256"
check "rejected builds preserve existing output" test "$SUM1" = "$(sha256sum "$T/dist2/${ZIP##*/}" | cut -d' ' -f1)"
fixture_url='https://example.org/update.json?one=1&two=2'
check "update URL builds" build_fixture --update-json "$fixture_url"
check "update URL retains ampersand" grep -Fxq "updateJson=$fixture_url" <<< "$(unzip -p "$T/dist2/${ZIP##*/}" module.prop)"
mkdir -p "$T/no-license"
tar -czf "$T/no-license/$TEST_PACKAGE.tgz" -C "$TB" "$TEST_PACKAGE/tailscale" "$TEST_PACKAGE/tailscaled"
(cd "$T/no-license" && sha256sum "$TEST_PACKAGE.tgz" > "$TEST_PACKAGE.tgz.sha256")
echo "Companion license" > "$T/no-license/tailscale_1.106.4.LICENSE"
check "offline build accepts a companion license" build_fixture --tarball-dir "$T/no-license"
check "offline build includes the companion license" grep -Fxq "Companion license" <<< "$(unzip -p "$T/dist2/${ZIP##*/}" licenses/tailscale-LICENSE)"

# --cache-dir is what CI uses to avoid re-downloading the same tarball every run.
CACHE=$T/cache
mkdir -p "$CACHE"
cp "$TB/$TEST_PACKAGE.tgz" "$TB/$TEST_PACKAGE.tgz.sha256" "$CACHE/"
if out=$(SOURCE_DATE_EPOCH=1700000000 bash "$ROOT/tools/build.sh" --ts-version 1.106.4 --version v1.106.4-r1 \
  --version-code 2026120601 --arch "$INSTALL_ARCH" --cache-dir "$CACHE" --out "$T/dist3" 2>&1); then
  check "a cached tarball is reused" grep -q "cached $TEST_PACKAGE.tgz" <<< "$out"
else
  bad "build.sh --cache-dir" "$out"
fi
SUM3=$(sha256sum "$T/dist3/tailscale_xio-v1.106.4-r1.zip" 2> /dev/null | cut -d' ' -f1)
check "cache build matches the download build" test -n "$SUM1" -a "$SUM1" = "$SUM3"
echo garbage > "$CACHE/$TEST_PACKAGE.tgz"
if bash "$ROOT/tools/build.sh" --ts-version 1.106.4 --version v1.106.4-r1 \
  --version-code 2026120601 --arch "$INSTALL_ARCH" --cache-dir "$CACHE" --out "$T/dist4" > /dev/null 2>&1; then
  bad "a corrupted cache entry is refused"
else
  ok "a corrupted cache entry is refused"
fi

echo "== installer (customize.sh) with migration from magisk-tailscaled"
OLD=$T/adb/modules/magisk-tailscaled
export TSX_DATA_DIR=$DATA TSX_ADB_DIR=$T/adb INSTALL_ARCH
mkdir -p "$OLD" "$T/adb/tailscale/tmp" "$T/adb/service.d" "$MODDIR"
echo "id=magisk-tailscaled" > "$OLD/module.prop"
echo '{"old":"state-v1"}' > "$T/adb/tailscale/tmp/tailscaled.state"
sleep 1
echo '{"old":"state-v2"}' > "$T/adb/tailscale/tailscaled.state"
echo "# old general script" > "$T/adb/service.d/tailscaled_service.sh"
(cd "$MODDIR" && unzip -q -o "$ZIP" -x 'META-INF/*')
cat > "$T/installer.sh" << 'EOF'
ui_print() { echo "$1"; }
abort() { echo "$1"; exit 1; }
set_perm() { chmod "$4" "$1"; }
set_perm_recursive() { find "$1" -type d -exec chmod "$4" {} +; find "$1" -type f -exec chmod "$5" {} +; }
cp() {
  if [ "$MOCK_COPY_FAILURE" = 1 ]; then
    case $1 in "$TSX_ADB_DIR"/tailscale/*tailscaled.state) return 1 ;; esac
  fi
  command cp "$@"
}
MODPATH=$1 ARCH=$INSTALL_ARCH API=34 BOOTMODE=true MAGISK_VER=28.1 MAGISK_VER_CODE=28100
. "$MODPATH/customize.sh"
echo "INSTALL-DONE"
EOF
if out=$(MOCK_COPY_FAILURE=1 LANG=C "$BB" sh "$T/installer.sh" "$MODDIR" 2>&1); then
  bad "failed migration copy aborts installation" "$out"
else
  check "failed migration copy aborts installation" grep -q 'Could not stage migration' <<< "$out"
fi
check "failed migration leaves legacy module untouched" test ! -e "$OLD/remove" -a ! -e "$OLD/disable" -a -f "$T/adb/service.d/tailscaled_service.sh"
(cd "$MODDIR" && unzip -q -o "$ZIP" -x 'META-INF/*')
out=$(LANG=C "$BB" sh "$T/installer.sh" "$MODDIR" 2>&1)
check "installer completed" grep -q INSTALL-DONE <<< "$out"
check "binaries moved to bin/" test -x "$MODDIR/bin/tailscaled" -a ! -d "$MODDIR/bin/$INSTALL_ARCH"
check "installed ABI recorded" grep -qx "$INSTALL_ARCH" "$MODDIR/bin/ARCH"
check "default settings created" test -f "$DATA/config/settings.conf"
check "newest old state staged" grep -q state-v2 "$DATA/migration/legacy.state"
check "staged install keeps the legacy boot script live" test -f "$T/adb/service.d/tailscaled_service.sh" -a ! -e "$OLD/remove" -a ! -e "$OLD/disable"
check "staged install skips system overlays" test -f "$MODDIR/skip_mount"
tsctl() { "$BB" sh "$MODDIR/scripts/tsctl" "$@"; }
out=$(tsctl status)
check "status reports pending migration" grep -q 'migration-pending' <<< "$out"
out=$(tsctl start 2>&1)
check "start is blocked until migration is prepared" grep -q 'legacy migration is staged' <<< "$out"
check "prepare migration" tsctl migrate prepare
check "newest old state copied" grep -q state-v2 "$DATA/state/tailscaled.state"
check "state file is 0600" test "$(stat -c %a "$DATA/state/tailscaled.state")" = 600
check "old module disabled but retained" test -f "$OLD/disable" -a ! -e "$OLD/remove"
check "old boot script parked" test ! -e "$T/adb/service.d/tailscaled_service.sh" -a -f "$DATA/migration/legacy-service.sh"
check "prepare is idempotent" tsctl migrate prepare
check "restore migration" tsctl migrate restore
check "restore re-enables old module and boot script" test ! -e "$OLD/disable" -a -f "$T/adb/service.d/tailscaled_service.sh" -a -f "$MODDIR/skip_mount"
check "migration can be prepared again" tsctl migrate prepare
printf '%s' 'TS_VERBOSE="2"' > "$DATA/config/settings.conf"
(cd "$MODDIR" && unzip -q -o "$ZIP" -x 'META-INF/*' && TSX_DATA_DIR=$DATA TSX_ADB_DIR=$T/adb LANG=C "$BB" sh "$T/installer.sh" "$MODDIR") > /dev/null 2>&1
check "reinstall keeps the final setting without a trailing newline" grep -qx 'TS_VERBOSE="2"' "$DATA/config/settings.conf"
check "reinstall adds missing defaults on their own lines" grep -qx 'TS_TUN="userspace-networking"' "$DATA/config/settings.conf"
check "settings remain private" test "$(stat -c %a "$DATA/config/settings.conf")" = 600
check "reinstall adds new keys" grep -q '^TS_SOCKS5=' "$DATA/config/settings.conf"
check "reinstall keeps state" grep -q state-v2 "$DATA/state/tailscaled.state"
sed -i 's/^TS_VERBOSE=.*/TS_VERBOSE="0"/' "$DATA/config/settings.conf"

# ---------------------------------------------------------------------------
# tsctl
# ---------------------------------------------------------------------------

export MOCK_DIR=$MOCK TSX_POLL_INTERVAL=1 TSX_HEALTH_TIMEOUT=12 TSX_HOSTNAME=test-phone LANG=C
desc() { sed -n 's/^description=//p' "$MODDIR/module.prop"; }
json_ok() { python3 -c 'import json,sys; json.load(sys.stdin)'; }
jq_get() { python3 -c "import json,sys; d=json.load(sys.stdin); print(eval(sys.argv[1], {'d': d}))" "$1"; }
ts_pid() { cat "$DATA/run/tailscaled.pid" 2> /dev/null; }
# A zombie waiting for the sandbox's init to reap it counts as gone.
gone() { ! grep -Eq '^State:[[:space:]]+[RSDTtWI]' "/proc/$1/status" 2> /dev/null; }

echo "== tsctl daemon lifecycle"
check "status while stopped" sh -c "'$BB' sh '$MODDIR/scripts/tsctl' status | grep -q stopped"
out=$(tsctl start 2>&1)
check "start" grep -q "tailscaled is running" <<< "$out"
check "tailscaled flags" grep -q -- "--statedir=$DATA/state --state=$DATA/state/tailscaled.state --socket=$DATA/run/tailscaled.sock --port=41641 --tun=userspace-networking --verbose=0 --no-logs-no-support" "$MOCK/tailscaled.args"
check "HOME points at the state dir" grep -q "HOME=$DATA/state" "$DATA/logs/tailscaled.log"
if [ "$(id -u)" = 0 ]; then
  check "tailscaled sees the device hostname" grep -qx test-phone "$MOCK/hostname"
  check "the system hostname is untouched" test "$(cat /proc/sys/kernel/hostname)" != test-phone
else
  echo "  (not root: UTS namespace hostname check skipped; run with sudo for full coverage)"
fi
check "sanitize_hostname matches the old module" test "$("$BB" sh -c ". '$MODDIR/scripts/common.sh'; sanitize_hostname 'Example-Phone Pro_5G (CN)'")" = "example-phone-pro-5g-cn"
check "start is idempotent" sh -c "'$BB' sh '$MODDIR/scripts/tsctl' start | grep -q running"
out=$(flock "$DATA/operation.lock" "$BB" sh "$MODDIR/scripts/tsctl" restart 2>&1)
check "restart is refused under the operation lock" grep -q 'another daemon or update operation' <<< "$out"
check "description shows connected" wait_until 5 sh -c "sed -n 's/^description=//p' '$MODDIR/module.prop' | grep -q 'Connected · 100.64.0.1'"
state=$(tsctl webui-state)
check "webui-state is valid JSON" json_ok <<< "$state"
check "webui-state daemon running" test "$(jq_get "d['daemon']['state']" <<< "$state")" = running
check "webui-state backend" test "$(jq_get "d['status']['BackendState']" <<< "$state")" = Running
check "webui-state prefs" test "$(jq_get "d['prefs']['RouteAll']" <<< "$state")" = False
check "webui-state config" test "$(jq_get "d['config']['TS_PORT']" <<< "$state")" = 41641
check "runtime snapshot matches the first start" test "$(jq_get "d['daemon']['runtime'] == {'mode':'userspace-networking','socks5':'','httpProxy':'','pending':[]}" <<< "$state")" = True
check "runtime snapshot is private" test "$(stat -c %a "$DATA/run/daemon.conf")" = 600
check "webui-state module" test "$(jq_get "d['module']['tsVersion'] + d['module']['version']" <<< "$state")" = "1.106.4v1.106.4-r1"
check "status --json is valid" sh -c "'$BB' sh '$MODDIR/scripts/tsctl' status --json | python3 -c 'import json,sys; json.load(sys.stdin)'"
printf '{"latest":' > "$DATA/run/update.json"
printf '{"ok":' > "$DATA/run/update.result"
check "truncated update caches do not break status" test "$(tsctl webui-state | jq_get "d['update'] is None and d['lastUpdate'] is None and d['status']['BackendState']=='Running'")" = True
rm -f "$DATA/run/update.json" "$DATA/run/update.result"
out=$(tsctl status)
check "human status" grep -q "ipv4       100.64.0.1" <<< "$out"
check "ts passthrough" sh -c "'$BB' sh '$MODDIR/scripts/tsctl' ts ip -4 | grep -qx 100.64.0.1"

echo "== crash recovery"
p1=$(ts_pid)
kill -KILL "$p1"
check "tailscaled restarted after a crash" wait_until 15 sh -c "p=\$(cat '$DATA/run/tailscaled.pid' 2>/dev/null); [ -n \"\$p\" ] && [ \"\$p\" != '$p1' ] && kill -0 \$p"
check "restart counted" wait_until 5 grep -qx 1 "$DATA/run/restarts"
check "last exit recorded" grep -q "code 137" "$DATA/run/last_exit"

echo "== crash loop backoff"
touch "$MOCK/crash"
kill -TERM "$(ts_pid)"
check "enters backoff/crashloop" wait_until 20 grep -Eq 'backoff|crashloop' "$DATA/run/state"
rm -f "$MOCK/crash"
check "recovers after the cause is gone" wait_until 40 grep -qx running "$DATA/run/state"

echo "== disable / enable from the root manager"
touch "$MODDIR/disable"
check "disable stops tailscaled" wait_until 10 sh -c "grep -qx disabled '$DATA/run/state' && ! grep -Eq '^State:[[:space:]]+[RSDT]' /proc/\$(cat '$MOCK/tailscaled.pid')/status 2>/dev/null"
# The supervisor writes run/state before it refreshes module.prop.
check "description shows disabled" wait_until 5 grep -q '^description=.*Module disabled' "$MODDIR/module.prop"
rm -f "$MODDIR/disable"
check "enable starts tailscaled again" wait_until 10 grep -qx running "$DATA/run/state"

echo "== config"
check "rejects unknown key" sh -c "! '$BB' sh '$MODDIR/scripts/tsctl' config set FOO 1"
check "rejects bad value" sh -c "! '$BB' sh '$MODDIR/scripts/tsctl' config set TS_SOCKS5_ADDR 'x; rm -rf /'"
check "rejects bad port" sh -c "! '$BB' sh '$MODDIR/scripts/tsctl' config set TS_PORT 70000"
for addr in '999.10.0.1:1080' '01.1.2.3:1' '1.2.3.4:0' '127.0.0.1:65536' '192..168.1:10' '10.0.0.1:009'; do
  check "rejects invalid listener $addr" rejects tsctl config set TS_SOCKS5_ADDR "$addr"
done
check "rejects ambiguous config key" rejects tsctl config get 'TS_TUN TS_PORT'
check "rejects multiline interface name" rejects tsctl config set TS_TUN $'tailscale0\nextra'
check "rejects multiline extra flags" rejects tsctl config set TS_EXTRA_ARGS $'--flag\n--other'
check "invalid group keeps original port" rejects tsctl config set TS_PORT 5555 TS_HTTP_PROXY_ADDR 'x:0'
check "failed group left port unmodified" test "$(tsctl config get TS_PORT)" = 41641
check "accepts IPv6 loopback" tsctl config set TS_HTTP_PROXY_ADDR '[::1]:65535'
tsctl config set TS_HTTP_PROXY_ADDR '127.0.0.1:1056' >/dev/null
tsctl config set TS_PORT 0 TS_EXTRA_ARGS '--extra=private-value' >/dev/null
state=$(tsctl webui-state)
check "pending settings survive a new tsctl invocation" test "$(jq_get "d['daemon']['runtime']['pending']" <<< "$state")" = "['TS_PORT', 'TS_EXTRA_ARGS']"
check "human status names changed keys" grep -q 'pending.*TS_PORT TS_EXTRA_ARGS' <<< "$(tsctl status)"
tsctl config set TS_PORT 41641 TS_EXTRA_ARGS '' >/dev/null
check "reverting changes removes the restart requirement" test "$(tsctl webui-state | jq_get "d['daemon']['runtime']['pending']")" = '[]'
cp "$DATA/run/daemon.conf" "$T/live.conf"
sed -i '1s/.*/pid=0/' "$DATA/run/daemon.conf"
check "ignores a snapshot written for another PID" test "$(tsctl webui-state | jq_get "d['daemon']['runtime']")" = None
mv "$T/live.conf" "$DATA/run/daemon.conf"
check "set two keys" sh -c "'$BB' sh '$MODDIR/scripts/tsctl' config set TS_SOCKS5 1 TS_SOCKS5_ADDR 127.0.0.1:1080 | grep -q restart"
printf 'garbage line\nTS_VERBOSE=banana\n' >> "$DATA/config/settings.conf"
check "garbage in settings.conf is ignored" sh -c "'$BB' sh '$MODDIR/scripts/tsctl' config get TS_VERBOSE | grep -qx 0"
tsctl restart > /dev/null 2>&1
check "restart applies the SOCKS5 flag" grep -q -- "--socks5-server=127.0.0.1:1080" "$MOCK/tailscaled.args"
tsctl config set TS_SOCKS5 0 > /dev/null
state=$(tsctl webui-state)
check "saved switch does not hide a live proxy" test "$(jq_get "d['config']['TS_SOCKS5']=='0' and d['daemon']['runtime']['socks5']=='127.0.0.1:1080'" <<< "$state")" = True
printf '%s\n' 'do-not-share@example.org https://private.example.net/ tskey-auth-fake' >> "$DATA/logs/tsctl.log"
summary=$(tsctl doctor --summary)
check "summary reports active mode and pending keys" grep -q 'mode=userspace socks5=on http=off' <<< "$summary"
check "summary identifies a pending change" grep -qx 'pending=TS_SOCKS5' <<< "$summary"
check "summary omits logs, addresses, paths and names" rejects grep -Eq 'example|tskey-|[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+|/|@|mock|test-phone' <<< "$summary"
check "summary rejects mistyped options" rejects tsctl doctor --summarize
before=$(ts_pid)
tsctl config set LOG_MAX_KB 64 >/dev/null
head -c 70000 /dev/zero >> "$DATA/logs/tailscaled.log"
check "live log limit rotates without restart" wait_until 15 test -s "$DATA/logs/tailscaled.log.1"
check "log rotation keeps the daemon and pending settings" test "$(ts_pid)" = "$before" -a "$(tsctl webui-state | jq_get "d['daemon']['runtime']['pending']")" = "['TS_SOCKS5']"
tsctl config set LOG_MAX_KB 1024 >/dev/null
tsctl config set STATUS_IN_DESCRIPTION 0 > /dev/null
check "status can be hidden from the description" test "$(desc)" = "$(cat "$MODDIR/description.txt")"
sleep 2
check "supervisor keeps status hidden across refreshes" test "$(desc)" = "$(cat "$MODDIR/description.txt")"
tsctl config set STATUS_IN_DESCRIPTION 1 > /dev/null
check "status can be shown again without restarting" wait_until 5 grep -q 'Connected · 100.64.0.1' "$MODDIR/module.prop"

echo "== login"
echo NeedsLogin > "$MOCK/backend"
out=$(tsctl login --json)
check "interactive login returns a URL" test "$(jq_get "d['authUrl']" <<< "$out")" = "https://login.example/a/abc123"
rm -f "$MOCK/authurl"
touch "$MOCK/nondefault"
out=$(tsctl login --json)
check "falls back to LocalAPI when prefs are customised" test "$(jq_get "d['authUrl']" <<< "$out")" = "https://login.example/a/fallback"
check "LocalAPI start then login-interactive" sh -c "grep -q 'POST start' '$MOCK/localapi.log' && grep -q 'POST login-interactive' '$MOCK/localapi.log'"
rm -f "$MOCK/nondefault" "$MOCK/authurl"
check "rejects malformed auth key" sh -c "echo 'bad key' | '$BB' sh '$MODDIR/scripts/tsctl' login --authkey-stdin; [ \$? -eq 2 ]"
out=$(echo tskey-auth-good123456 | tsctl login --authkey-stdin --json)
check "auth key login" test "$(cat "$MOCK/backend")" = Running
check "auth key passed by file, not argv" sh -c "grep -q 'auth-key=file:' '$MOCK/login.log' && ! grep -q tskey '$MOCK/login.log'"
check "auth key file removed" sh -c "! ls '$DATA/run/' | grep -q authkey"
echo NeedsLogin > "$MOCK/backend"
touch "$MOCK/nondefault"
echo tskey-auth-good999999 | tsctl login --authkey-stdin > /dev/null 2>&1
check "auth key falls back to LocalAPI start via stdin" grep -q '"AuthKey":"tskey-auth-good999999"' "$MOCK/localapi.body"
rm -f "$MOCK/nondefault"
echo Running > "$MOCK/backend"
check "down / up" sh -c "'$BB' sh '$MODDIR/scripts/tsctl' down && grep -qx Stopped '$MOCK/backend' && '$BB' sh '$MODDIR/scripts/tsctl' up && grep -qx Running '$MOCK/backend'"

echo "== quick update and rollback"
PK=$T/pkgs
mkdir -p "$PK/stable"
make_mocks "$PK/build/tailscale_1.200.0_$TARBALL_ARCH" 1.200.0
make_mocks "$PK/build/tailscale_1.300.0_$TARBALL_ARCH" 1.300.0 crash
# Enough incompressible data to observe curl writing to disk before EOF.
head -c 262144 /dev/urandom > "$PK/build/tailscale_1.200.0_$TARBALL_ARCH/padding"
for v in 1.200.0 1.300.0; do
  name=tailscale_${v}_$TARBALL_ARCH
  tar -czf "$PK/stable/$name.tgz" -C "$PK/build" "$name"
  (cd "$PK/stable" && sha256sum "$name.tgz" > "$name.tgz.sha256")
done
echo '{"TarballsVersion":"1.200.0"}' > "$PK/stable/index.html"
openssl req -x509 -newkey rsa:2048 -nodes -days 1 -subj /CN=localhost \
  -addext 'subjectAltName=IP:127.0.0.1' -out "$PK/cert.pem" -keyout "$PK/key.pem" > /dev/null 2>&1
python3 - "$PK" > "$PK/server.log" 2>&1 <<'PY' &
import functools
import http.server
import pathlib
import ssl
import sys
import time
import threading

directory = pathlib.Path(sys.argv[1])


class Packages(http.server.SimpleHTTPRequestHandler):
    def do_GET(self):
        if not (self.path.endswith(".tgz") and (directory / "drop").exists()):
            return super().do_GET()
        body = pathlib.Path(self.translate_path(self.path)).read_bytes()
        start = 65536 if self.headers.get("Range") == "bytes=65536-" else 0
        self.send_response(206 if start else 200)
        if start:
            self.send_header("Content-Range", f"bytes {start}-{len(body)-1}/{len(body)}")
        self.send_header("Content-Length", str(len(body) - start))
        self.end_headers()
        self.wfile.write(body[start:start + 65536])
        time.sleep(2)
        if start:
            self.wfile.write(body[start + 65536:])


handler = functools.partial(Packages, directory=directory)
server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), handler)
context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
context.load_cert_chain(directory / "cert.pem", directory / "key.pem")
server.socket = context.wrap_socket(server.socket, server_side=True)


# A local CONNECT fixture terminates TLS itself and serves the same static
# release list. It never opens an outbound connection.
class Proxy(http.server.BaseHTTPRequestHandler):
    def do_CONNECT(self):
        if (directory / "auth").exists():
            self.send_error(407)
            return
        if self.path != f"127.0.0.1:{server.server_port}":
            self.send_error(403)
            return
        self.send_response(200)
        self.end_headers()
        with context.wrap_socket(self.connection, server_side=True) as tls:
            handler(tls, self.client_address, self.server)


proxy = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Proxy)
threading.Thread(target=proxy.serve_forever, daemon=True).start()
(directory / "proxy").write_text(str(proxy.server_port))
(directory / "port").write_text(str(server.server_port) + "\n")
server.serve_forever()
PY
HTTP_PID=$!
wait_until 10 test -s "$PK/port"
PORT=$(cat "$PK/port")
export TSX_PKGS_BASE=https://127.0.0.1:$PORT
out=$(TSX_PKGS_BASE=http://127.0.0.1:$PORT tsctl update check --json 2> /dev/null)
check "plain HTTP is refused" test "$(jq_get "d['tlsVerified'] or d['available']" <<< "$out")" = False
out=$(tsctl update check --json 2> /dev/null)
check "untrusted TLS certificate is refused" test "$(jq_get "d['tlsVerified'] or d['available']" <<< "$out")" = False
check "release list error includes curl code" grep -q "release list: curl 60" <<< "$out"
export CURL_CA_BUNDLE=$PK/cert.pem
out=$(tsctl update check --json)
check "update check finds 1.200.0" test "$(jq_get "str(d['available']) + d['latest']" <<< "$out")" = "True1.200.0"
check "trusted TLS download is confirmed" test "$(jq_get "d['tlsVerified']" <<< "$out")" = True
echo "== official metadata, fallback archives and explicit proxy"
proxy_url="http://127.0.0.1:$(cat "$PK/proxy")"
before=$(cat "$DATA/run/update.json")
out=$(tsctl update test-proxy "$proxy_url" --json)
check "proxy check fetches a verified release list" test "$(jq_get "d['ok'] and d['version'] == '1.200.0' and d['http'] == 200" <<< "$out")" = True
touch "$PK/auth"
out=$(tsctl update test-proxy "$proxy_url" --json)
check "proxy authentication is diagnosed" test "$(jq_get "d['reason'] == 'auth' and d['connect'] == 407" <<< "$out")" = True
rm -f "$PK/auth"
check "proxy check does not change saved settings" test -z "$(tsctl config get UPDATE_PROXY)"
check "proxy check does not touch release cache" test "$before" = "$(cat "$DATA/run/update.json")"
check "official alternate is the default" test "$(tsctl config get UPDATE_MIRRORS)" = https://dl.tailscale.com
for bad_url in 'http://example.org' 'https://a@b.test' 'https://a.test?key=value' 'https://a.test/../escape' 'https://a.test:65536' 'https://a.test,,https://b.test' 'https://a.test,https://a.test/' 'https://a.test//dir' 'https://pkgs.tailscale.com'; do
  if tsctl config set UPDATE_MIRRORS "$bad_url" >/dev/null 2>&1; then bad "accepted invalid mirror"; else ok "rejects invalid mirror"; fi
done
out=$(tsctl config set UPDATE_MIRRORS '' UPDATE_PROXY 'http://private@test.invalid:8080' 2>&1)
check "invalid proxy omitted from diagnostics" test "$out" = "invalid value for UPDATE_PROXY"
check "invalid proxy leaves mirror list unchanged" test "$(tsctl config get UPDATE_MIRRORS)" = https://dl.tailscale.com
check "accepts SOCKS5h proxy" tsctl config set UPDATE_PROXY socks5h://127.0.0.1:1
out=$(tsctl update test-proxy --json)
check "saved proxy failure identifies connection problem" test "$(jq_get "d['reason']" <<< "$out")" = connect
out=$(TSX_DL_TRIES=1 tsctl update check --json)
check "proxy failure does not silently go direct" grep -q 'via proxy' <<< "$out"
check "proxy address omitted from error" test "$(jq_get "'127.0.0.1' not in d['error']" <<< "$out")" = True
tsctl config set UPDATE_PROXY "" >/dev/null
printf 'UPDATE_PROXY="http://private@test.invalid:8080"\n' >> "$DATA/config/settings.conf"
before=$(grep -c 'GET ' "$PK/server.log")
out=$(tsctl update check --json)
check "unusable saved proxy blocks metadata" test "$(jq_get "not d['tlsVerified'] and 'invalid saved update proxy' in d['error']" <<< "$out")" = True
out=$(tsctl update apply 1.200.0 --json)
check "explicit update cannot bypass a broken proxy" test "$(jq_get "not d['ok'] and 'invalid saved update proxy' in d['message']" <<< "$out")" = True
check "broken proxy results in no direct requests" test "$before" = "$(grep -c 'GET ' "$PK/server.log")"
out=$(tsctl webui-state)
check "status signals repair without including the invalid address" test "$(jq_get "d['updateProxyInvalid'] and 'private@test.invalid' not in str(d)" <<< "$out")" = True
check "a replacement proxy can still be tested" tsctl update test-proxy "$proxy_url" --json
tsctl config set UPDATE_PROXY "" >/dev/null
check "repair discards the obsolete proxy warning" test ! -f "$DATA/run/update.json"
check "clearing invalid proxy restores downloads" tsctl update check --json
check "unknown update options are refused" rejects tsctl update check --detach
check "unexpected rollback arguments never start a worker" rejects tsctl rollback --detach --dry-run
pkg=tailscale_1.200.0_$TARBALL_ARCH.tgz
mkdir -p "$PK"/{mirror,origin}/stable
cp "$PK/stable/$pkg.sha256" "$PK/origin/stable/"
cp "$PK/stable/$pkg" "$PK/mirror/stable/"
echo invalid > "$PK/mirror/stable/$pkg.sha256"
echo truncated > "$PK/origin/stable/$pkg"
primary=$TSX_PKGS_BASE
out=$(TSX_PKGS_ALT="$primary" TSX_PKGS_BASE="$primary/missing" tsctl update check --json)
check "official metadata falls back" test "$(jq_get "d['available']" <<< "$out")" = True
echo 'invalid release page' > "$PK/origin/stable/index.html"
out=$(TSX_PKGS_ALT="$primary" TSX_PKGS_BASE="$primary/origin" tsctl update check --json)
check "HTTP 200 with invalid metadata tries the official alternate" test "$(jq_get "d['latest']" <<< "$out")" = 1.200.0
echo '{"TarballsVersion":"1.0.0"}' > "$PK/origin/stable/index.html"
out=$(TSX_PKGS_BASE="$primary/origin" tsctl update apply --json)
check "automatic update never downgrades a newer node" grep -q 'keeping 1.106.4' <<< "$out"
check "detached update rejects malformed versions before starting" rejects tsctl update apply nonsense --detach --json
echo 'not a checksum' > "$PK/origin/stable/$pkg.sha256"
# Exercise the real fetch pipeline without swapping the installed binaries.
fetch_test() {
  "$BB" sh -s -- "$MODDIR" "$PK" "$TARBALL_ARCH" <<'SH'
  MODDIR=$1
  . "$MODDIR/scripts/common.sh"
  . "$MODDIR/scripts/update.sh"
  config_load
  pick_downloader
  name=tailscale_1.200.0_$3
  expected=$(awk '{print $1}' "$2/stable/$name.tgz.sha256")
  fetch_archive "$name" "$2/test.tgz" 1.200.0 "$expected" && cmp -s "$2/test.tgz" "$2/stable/$name.tgz"
SH
}
check "official alternate replaces bad primary archive" env TSX_PKGS_BASE="$primary/origin" TSX_PKGS_ALT="$primary" "$BB" sh "$MODDIR/scripts/tsctl" update apply 1.200.0 --json
check "official fallback archive verified" grep -q "verified archive from alternate" "$DATA/logs/tsctl.log"
check "invalid official checksum retried at alternate" grep -q 'invalid official checksum.*trying alternate' "$DATA/logs/tsctl.log"
backup="$DATA/backup/$(cat "$DATA/backup/current")"
cp "$backup/tailscaled" "$T/good-backup"
echo 'broken backup' > "$backup/tailscaled"
before=$(ts_pid)
check "rollback refuses an unusable backup" rejects tsctl rollback --json
check "bad backup leaves the running daemon and recovery state untouched" test "$(ts_pid)" = "$before" -a ! -e "$DATA/backup/update-pending" -a ! -e "$MODDIR/bin/.tailscale.new"
cp "$T/good-backup" "$backup/tailscaled"
tsctl rollback >/dev/null
tsctl config set UPDATE_MIRRORS "$primary/missing,$primary/mirror/" >/dev/null
TSX_PKGS_BASE="$primary/origin" check "custom fallback chain replaces partial file" fetch_test
check "mirror did not supply checksum" test "$(grep -c 'GET /mirror/.*sha256' "$PK/server.log")" = 0
tsctl config set UPDATE_MIRRORS "" >/dev/null
if TSX_PKGS_BASE="$primary/origin" fetch_test; then bad "empty mirrors disabled"; else ok "empty mirrors disabled"; fi
tsctl config set UPDATE_MIRRORS https://dl.tailscale.com >/dev/null
mkdir "$DATA/backup/update-pending"
out=$(tsctl update apply --json | tail -n 1)
check "backup commit failure blocks updates" grep -q 'could not record a complete backup' <<< "$out"
check "old daemon restarted after backup commit failure" grep -qx 1.106.4 "$MOCK/daemon_version"
rmdir "$DATA/backup/update-pending"
out=$(tsctl update apply --json 2>&1 | tail -n 1)
check "quick update succeeds" test "$(jq_get "d['ok']" <<< "$out")" = True
check "new daemon runs 1.200.0" wait_until 10 grep -qx 1.200.0 "$MOCK/daemon_version"
check "backup kept" grep -qx 1.106.4 "$DATA/backup/$(cat "$DATA/backup/current")/VERSION"
check "description shows the new version" wait_until 5 sh -c "sed -n 's/^description=//p' '$MODDIR/module.prop' | grep -q 'Tailscale 1.200.0'"
out=$(tsctl rollback --json | tail -n 1)
check "rollback" test "$(jq_get "d['ok']" <<< "$out")" = True
check "daemon back on 1.106.4" wait_until 10 grep -qx 1.106.4 "$MOCK/daemon_version"
# A node that cannot reach the control server must not be mistaken for a broken
# binary: it was offline before the update, so it is allowed to stay offline.
echo NoState > "$MOCK/backend"
out=$(tsctl update apply 1.200.0 --json 2>&1 | tail -n 1)
check "an offline node is updated without a false rollback" test "$(jq_get "d['ok']" <<< "$out")" = True
check "the offline node keeps the new binaries" sh -c "'$MODDIR/bin/tailscale' version | head -n1 | grep -qx 1.200.0"
echo Running > "$MOCK/backend"
tsctl rollback > /dev/null 2>&1
check "back on 1.106.4 after the offline update" sh -c "'$MODDIR/bin/tailscale' version | head -n1 | grep -qx 1.106.4"
echo NeedsLogin > "$MOCK/backend.1.200.0"
echo 'changed state' > "$MOCK/state.1.200.0"
out=$(tsctl update apply 1.200.0 --json 2>&1 | tail -n 1)
check "an online node must return online" grep -q 'restored and verified 1.106.4' <<< "$out"
check "automatic recovery restores state" grep -q state-v2 "$DATA/state/tailscaled.state"
rm -f "$MOCK/backend.1.200.0" "$MOCK/state.1.200.0"
out=$(tsctl update apply 1.300.0 --json 2>&1 | tail -n 1)
check "a broken update is reported" test "$(jq_get "d['ok']" <<< "$out")" = False
check "and rolled back automatically" sh -c "'$MODDIR/bin/tailscale' version | head -n1 | grep -qx 1.106.4"
check "daemon healthy after auto-rollback" wait_until 15 sh -c "grep -qx 1.106.4 '$MOCK/daemon_version' && grep -qx running '$DATA/run/state'"
tsctl update apply 1.200.0 >/dev/null
tsctl stop >/dev/null
echo 'online state' > "$DATA/backup/update-pending"
out=$(tsctl start 2>&1)
check "interrupted update blocks startup" grep -q 'interrupted update' <<< "$out"
out=$(tsctl rollback --json)
check "interrupted update can be restored" test "$(jq_get "d['ok']" <<< "$out")" = True
check "recovery marker cleared after verification" test ! -e "$DATA/backup/update-pending"

echo "== detached quick update (the path the WebUI uses)"
out=$(tsctl update status --json)
check "update status is idle before an update" test "$(jq_get "str(d['running']) + '|' + d['phase']" <<< "$out")" = "False|"
echo '{"phase":"download","version":"1.200.0","since":123,"pid":0}' > "$DATA/run/update.state"
check "vanished worker has no invented elapsed duration" test "$(tsctl update status | jq_get "d['phase']=='interrupted' and d['elapsed'] is None")" = True
check "page reopen reports an interrupted download without requiring rollback" test "$(tsctl webui-state | jq_get "d['lastUpdate']['interrupted'] and d['daemon']['state']=='running'")" = True
echo '{"phase":"done","version":"1.200.0","since":000008,"finished":000009}' > "$DATA/run/update.state"
check "numeric fields in old status records are normalized" test "$(tsctl update status | jq_get "d['since']==8 and d['elapsed']==1")" = True
check "completed phase is never reported as an interrupted download" test "$(tsctl webui-state | jq_get "d['lastUpdate']")" = None
rm -f "$DATA/run/update.state"
touch "$PK/drop"
size=$(stat -c %s "$PK/stable/tailscale_1.200.0_$TARBALL_ARCH.tgz")
out=$(tsctl update apply 1.200.0 --detach --json)
check "a detached update returns immediately" test "$(jq_get "str(d['started'])" <<< "$out")" = True
check "the worker is reported as running" wait_until 10 sh -c "'$BB' sh '$MODDIR/scripts/tsctl' update status --json | grep -q '\"running\":true'"
out=$(tsctl update status --json)
check "the worker reports a phase" grep -Eq '"phase":"(start|checksum|download|verify|unpack|backup|install|restart)"' <<< "$out"
out=$(tsctl update apply 1.200.0 --detach --json)
check "second detached start cannot overwrite worker status" grep -q 'already running' <<< "$out"
has_progress() {
  tsctl update status --json | grep -Fq "\"bytes\":$1,\"total\":$size,\"attempt\":$2"
}
check "real bytes and content length during download" wait_until 5 has_progress 65536 1
check "resumed bytes and full content-range total" wait_until 10 has_progress 131072 2
rm -f "$PK/drop"
check "the detached update finishes" wait_until 60 sh -c "'$BB' sh '$MODDIR/scripts/tsctl' update status --json | grep -Eq '\"phase\":\"(done|failed)\"'"
out=$(tsctl update status --json)
check "the detached update reports success" test "$(jq_get "str(d['result']['ok']) + '|' + d['phase']" <<< "$out")" = "True|done"
elapsed=$(jq_get "d['elapsed']" <<< "$out")
sleep 1
check "completed update elapsed time stops increasing" test "$elapsed" != None -a "$(tsctl update status | jq_get "d['elapsed']")" = "$elapsed"
check "the detached update installed 1.200.0" sh -c "'$MODDIR/bin/tailscale' version | head -n1 | grep -qx 1.200.0"
check "the quick update is logged" grep -q 'update: now on 1.200.0' "$DATA/logs/tsctl.log"
echo 'online state' > "$DATA/backup/update-pending"
out=$(tsctl rollback --detach --json)
check "a detached rollback starts" test "$(jq_get "str(d['started'])" <<< "$out")" = True
check "the detached rollback finishes" wait_until 60 sh -c "'$BB' sh '$MODDIR/scripts/tsctl' update status --json | grep -Eq '\"phase\":\"(done|failed)\"'"
check "the detached rollback restored 1.106.4" sh -c "'$MODDIR/bin/tailscale' version | head -n1 | grep -qx 1.106.4"
check "update checks are logged" grep -q 'update check: installed' "$DATA/logs/tsctl.log"

echo 0000000000000000000000000000000000000000000000000000000000000000 > "$PK/stable/tailscale_1.200.0_$TARBALL_ARCH.tgz.sha256"
out=$(tsctl update apply 1.200.0 --json 2>&1 | tail -n 1)
check "checksum mismatch refused" test "$(jq_get "d['message']" <<< "$out")" = "checksum mismatch"
check "binaries untouched after refusal" sh -c "'$MODDIR/bin/tailscale' version | head -n1 | grep -qx 1.106.4"

echo "== download metadata"
# A redirect's size is unrelated to the final chunked response.
out=$("$BB" sh -s -- "$MODDIR" "$T" <<'SH'
  MODDIR=$1
  . "$MODDIR/scripts/common.sh"
  . "$MODDIR/scripts/update.sh"
  UPDATE_TRANSFER=$2/metadata
  echo "1 3 primary $2/sample" > "$UPDATE_TRANSFER"
  printf abc > "$2/sample"
  printf "HTTP/1.1 302 Found\r\nContent-Length: 91\r\n\r\nHTTP/2 200\r\nTransfer-Encoding: chunked\r\n\r\n" > "$2/sample.headers"
  download_json
SH
)
check "redirect size ignored for unknown length" test "$(jq_get "d['total'] is None and d['bytes'] == 3" <<< "$out")" = True

echo "== a failed detached update explains itself"
out=$(tsctl update apply 1.200.0 --detach --json)
check "a failing detached update still starts" test "$(jq_get "str(d['started'])" <<< "$out")" = True
check "the failure reaches the status call" wait_until 60 sh -c "'$BB' sh '$MODDIR/scripts/tsctl' update status --json | grep -q 'checksum mismatch'"
out=$(tsctl update status --json)
check "a failed worker is marked failed" test "$(jq_get "d['phase']" <<< "$out")" = failed
check "WebUI retains the last worker failure" test "$(tsctl webui-state | jq_get "d['lastUpdate']['message']")" = "checksum mismatch"
check "the failure reason is in the log" grep -q 'update: checksum mismatch' "$DATA/logs/tsctl.log"
check "a failed detached update leaves the binaries alone" sh -c "'$MODDIR/bin/tailscale' version | head -n1 | grep -qx 1.106.4"

out=$(TSX_DL_TRIES=1 tsctl update apply 1.404.0 --json)
check "failed download reports curl and HTTP codes" grep -Eq 'download failed: curl 22: .*404' <<< "$out"
check "download progress metadata cleaned up" test ! -e "$DATA/run/update.transfer"

echo "== conflicting tailscaled"
tsctl stop > /dev/null
mkdir -p "$T/other"
fake=0
if foreign_binary "$T/other/tailscaled"; then
  "$T/other/tailscaled" 300 &
  OTHER=$!
  sleep 1
  kill -0 "$OTHER" 2> /dev/null && fake=1
fi
if [ "$fake" = 1 ]; then
  tsctl start > /dev/null 2>&1
  check "refuses to start next to another tailscaled" wait_until 5 grep -qx conflict "$DATA/run/state"
  check "doctor reports the conflict" sh -c "'$BB' sh '$MODDIR/scripts/tsctl' doctor | grep -q CONFLICT"
  kill "$OTHER" 2> /dev/null
  wait "$OTHER" 2> /dev/null
  check "starts once it is gone" wait_until 40 grep -qx running "$DATA/run/state"
else
  echo "  (skipped: could not fake a foreign tailscaled on this system)"
  tsctl start > /dev/null 2>&1
  wait_until 40 grep -qx running "$DATA/run/state"
fi

echo "== stop"
sup=$(cat "$DATA/run/supervisor.pid")
tp=$(ts_pid)
kill -KILL "$sup"
check "lost supervisor is detected" wait_until 5 gone "$sup"
check "orphaned daemon is shown as unsupervised" test "$(tsctl webui-state | jq_get "d['daemon']['state']")" = unsupervised
check "start refuses to launch a second daemon" rejects tsctl start
check "existing orphan continues to run" test "$(ts_pid)" = "$tp"
check "an explicit restart restores supervision" tsctl restart
check "old orphan is gone after restart" gone "$tp"
sup=$(cat "$DATA/run/supervisor.pid")
tp=$(ts_pid)
out=$(tsctl stop)
check "stop" grep -q stopped <<< "$out"
check "supervisor gone" gone "$sup"
check "tailscaled gone" gone "$tp"
check "stop clears runtime snapshot and uptime" test ! -e "$DATA/run/daemon.conf" -a ! -e "$DATA/run/tailscaled.started"
check "description shows stopped" grep -q Stopped <<< "$(desc)"
touch "$MODDIR/bin/.tailscale.new" "$MODDIR/bin/.tailscaled.new" "$DATA/run/authkey.stale"
check "boot starts it" sh -c "'$BB' sh '$MODDIR/scripts/tsctl' boot && sleep 3 && grep -qx running '$DATA/run/state'"
check "boot removes abandoned staging files" test ! -e "$MODDIR/bin/.tailscaled.new" -a ! -e "$MODDIR/bin/.tailscale.new" -a ! -e "$DATA/run/authkey.stale"
tsctl stop > /dev/null

echo "== uninstall"
"$BB" sh "$MODDIR/uninstall.sh"
check "uninstall keeps the state by default" test -f "$DATA/state/tailscaled.state" -a ! -d "$DATA/run"
for value in '0garbage' '"0bad"' '"0' '00' '0 extra' $'1\nKEEP_DATA_ON_UNINSTALL=0'; do
  printf 'KEEP_DATA_ON_UNINSTALL=%s\n' "$value" > "$DATA/config/settings.conf"
  "$BB" sh "$MODDIR/uninstall.sh"
  check "ambiguous wipe flag preserves the state" test -f "$DATA/state/tailscaled.state"
done
echo 'KEEP_DATA_ON_UNINSTALL="0" # wipe requested' > "$DATA/config/settings.conf"
"$BB" sh "$MODDIR/uninstall.sh"
check "uninstall wipes data when asked" test ! -d "$DATA"

echo
echo "passed: $PASS, failed: $FAIL"
[ "$FAIL" -eq 0 ]
