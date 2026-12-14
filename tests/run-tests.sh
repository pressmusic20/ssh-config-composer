#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
BIN=$ROOT/bin/ssh-config-build
TMP=$(mktemp -d)
trap 'rm -rf -- "$TMP"' EXIT

pass() { printf 'ok %s\n' "$1"; }
fail() { printf 'not ok %s\n' "$1" >&2; exit 1; }

mkdir -p "$TMP/root"
cat > "$TMP/root/20-work.conf" <<'EOF'
Host work
  HostName work.internal
  User deploy
  Port 2222
EOF
cat > "$TMP/root/10-base.conf" <<'EOF'
Host *
  ServerAliveInterval 30
  AddKeysToAgent yes
EOF
cat > "$TMP/root/order" <<'EOF'
10-base.conf
20-work.conf
EOF

"$BIN" --root "$TMP/root" --out "$TMP/config" >/dev/null
[[ -f $TMP/config ]] || fail "writes output"
grep -q '^# fragment: 10-base.conf$' "$TMP/config" || fail "keeps order"
base_line=$(grep -n '^# fragment: 10-base.conf$' "$TMP/config" | cut -d: -f1)
work_line=$(grep -n '^# fragment: 20-work.conf$' "$TMP/config" | cut -d: -f1)
((base_line < work_line)) || fail "order file wins"
pass "compose order"

before=$(cksum < "$TMP/config")
"$BIN" --root "$TMP/root" --out "$TMP/config" >/dev/null
after=$(cksum < "$TMP/config")
[[ $before == "$after" ]] || fail "idempotent output"
pass "idempotent write"

printf '\n  User extra\n' >> "$TMP/root/20-work.conf"
if "$BIN" --root "$TMP/root" --out "$TMP/config" --check >/dev/null 2>&1; then
  fail "detects drift"
fi
pass "detect drift"

cat > "$TMP/root/bad.conf" <<'EOF'
Include /etc/ssh/ssh_config
EOF
set +e
"$BIN" --root "$TMP/root" --out "$TMP/config" >/dev/null 2>&1
status=$?
set -e
[[ $status -eq 3 ]] || fail "rejects Include with status 3"
pass "reject Include"

cat > "$TMP/root/order" <<'EOF'
10-base.conf
missing.conf
EOF
set +e
"$BIN" --root "$TMP/root" --out "$TMP/config" >/dev/null 2>&1
status=$?
set -e
[[ $status -eq 3 ]] || fail "missing order fragment exits 3"
pass "reject missing order fragment"
