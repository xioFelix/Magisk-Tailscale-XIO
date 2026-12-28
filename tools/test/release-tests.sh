#!/usr/bin/env bash
# Exercise the actual release helper with offline metadata, never the checkout.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/tools" "$tmp/bin"
cp "$root/tools/release.sh" "$tmp/tools/"
cd "$tmp"
export PATH="$tmp/bin:$PATH" GITHUB_REPOSITORY=example/module GITHUB_OUTPUT="$tmp/steps"
unset PIN FORCE STABLE FALLBACK
cat > bin/curl <<'EOF'
#!/usr/bin/env bash
if [[ $* == *api.github.com* ]]; then
  printf '{"tag_name":"v%s"}\n' "${FALLBACK:-}"
else
  printf '{"TarballsVersion":"%s"}\n' "${STABLE:-}"
fi
EOF
chmod +x bin/curl
printf '%s\n' '{"version":"v1.10.0-r2","versionCode":2026122101}' > update.json
cat > CHANGELOG.md <<'EOF'
# Changelog

## Unreleased

- An unreleased change

## v1.10.0-r2 (2026-12-21)

- Previous change

## v1.9.2-r5 (2026-12-10)
EOF

plan() { bash tools/release.sh plan; }
expect() {
  local name=$1
  shift
  "$@" >/dev/null 2>&1 || { echo "FAIL $name" >&2; exit 1; }
  echo "  ok   $name"
}
rejects() { ! "$@"; }
plan_result=$(STABLE=1.10.0 plan)
expect "repeated checks of the same stable version skip publication" grep -Fxq release=false <<< "$plan_result"
expect "the current revision stays unchanged" grep -Fxq version=v1.10.0-r2 <<< "$plan_result"
plan_result=$(STABLE=1.11.0 plan)
expect "new stable metadata triggers an automatic release" grep -Fxq release=true <<< "$plan_result"
expect "the first module release of a new stable version is r1" grep -Fxq version=v1.11.0-r1 <<< "$plan_result"
plan_result=$(STABLE=1.9.2 plan)
expect "older stable metadata never triggers a downgrade" grep -Fxq release=false <<< "$plan_result"
expect "numeric version ordering keeps the current Tailscale version" grep -Fxq ts_version=1.10.0 <<< "$plan_result"
expect "an explicit older pin gets an unused revision" grep -Fxq version=v1.9.2-r6 <<< "$(PIN=1.9.2 plan)"
expect "fallback metadata is usable" grep -Fxq version=v1.11.0-r1 <<< "$(STABLE=invalid FALLBACK=1.11.0 plan)"
expect "invalid release metadata stops planning" rejects plan
expect "invalid pin stops planning" rejects env PIN=1.2 bash tools/release.sh plan
plan_result=$(PIN=1.10.0 FORCE=true plan)
expect "forced update increments the module revision" grep -Fxq version=v1.10.0-r3 <<< "$plan_result"
code=$(sed -n 's/^version_code=//p' <<< "$plan_result")
expect "code is monotonic" test "$code" -gt 2026122101
expect "plan writes CI output" grep -Fxq "version_code=$code" steps
url='https://example.org/module.zip?a=1&b=2'
cp update.json previous.json
cp CHANGELOG.md previous.md
expect "reject mismatched version" rejects bash tools/release.sh finalize v1.9.2-r6 "$code" 1.10.0 "$url"
expect "reject stale code" rejects bash tools/release.sh finalize v1.10.0-r3 2026122101 1.10.0 "$url"
expect "reject malformed URL" rejects bash tools/release.sh finalize v1.10.0-r3 "$code" 1.10.0 http://example.org/a.zip
expect "failed finalize preserves update metadata" cmp previous.json update.json
expect "failed finalize preserves changelog" cmp previous.md CHANGELOG.md
finalize() { bash tools/release.sh finalize v1.10.0-r3 "$code" 1.10.0 "$url"; }
finalize
# shellcheck disable=SC2016 # jq binds $u and $c, not the shell
expect "URL and versionCode survive serialization" jq -e --arg u "$url" --argjson c "$code" '.zipUrl==$u and .versionCode==$c' update.json
cp CHANGELOG.md once.md
finalize
expect "retry does not duplicate a changelog entry" cmp once.md CHANGELOG.md
notes=$(bash tools/release.sh notes v1.10.0-r3)
expect "notes include this release" grep -Fq 'An unreleased change' <<< "$notes"
expect "notes stop before prior releases" rejects grep -Fq 'Previous change' <<< "$notes"
echo "Release bookkeeping passed."
