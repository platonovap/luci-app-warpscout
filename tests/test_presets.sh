#!/bin/sh
set -eu

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
PRESETS_JSON="$ROOT_DIR/root/usr/share/warpscout/presets.json"
WARPSCOUT_VER="${WARPSCOUT_VER:-0.18.0}"

TMP_BIN_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_BIN_DIR"' EXIT

BIN="$TMP_BIN_DIR/warpscout"
URL="https://github.com/vernette/warpscout/releases/download/v${WARPSCOUT_VER}/warpscout_${WARPSCOUT_VER}_linux_amd64.tar.gz"
echo "Downloading $URL ..."
curl -fsSL "$URL" -o "$TMP_BIN_DIR/ws.tar.gz"
tar -xzf "$TMP_BIN_DIR/ws.tar.gz" -C "$TMP_BIN_DIR" warpscout
chmod +x "$BIN"

python3 - "$PRESETS_JSON" "$BIN" <<'PY'
import json, subprocess, sys

presets_path, bin_path = sys.argv[1], sys.argv[2]
with open(presets_path, 'r', encoding='utf-8') as f:
    presets = json.load(f)['presets']

fake_acc = '/tmp/nonexistent-warpscout-account-autotest.json'

for p in presets:
    cmd_name = p['command']
    args = [a.replace('<ENDPOINT>', '162.159.192.1:2408') for a in p['args']]
    service = ['-a', fake_acc]
    if cmd_name == 'scan':
        service += ['-stream-json', '-conf', '/tmp/test-conf.conf', '-o', '/tmp/test-rep.txt']
    else:
        service += ['-plain']
    full_cmd = [bin_path, cmd_name] + service + args
    res = subprocess.run(full_cmd, capture_output=True, text=True)
    combined = res.stdout + '\n' + res.stderr
    if res.returncode == 2:
        print(f"FAIL preset {p['id']}: exit code 2! {combined}")
        sys.exit(1)
    if res.returncode != 1 or 'no WARP account' not in combined:
        print(f"FAIL preset {p['id']}: expected rc=1 + 'no WARP account', got rc={res.returncode}: {combined}")
        sys.exit(1)
    print(f"PASS preset {p['id']}")

neg_cases = [
    ['scan', '-a', fake_acc, '-p', 'masque', '-exclude-country', 'RU'],
    ['scan', '-a', fake_acc, '-p', 'wg', '-gen-i1', 'quic'],
    ['scan', '-a', fake_acc, '-p', 'awg', '-padding', '0'],
    ['scan', '-a', fake_acc, '-p', 'awg', '-best', '-stream-json'],
    ['scan', '-a', fake_acc, '-p', 'awg', '-tun-ping-count', '3'],
]

for nc in neg_cases:
    res = subprocess.run([bin_path] + nc, capture_output=True, text=True)
    if res.returncode != 2:
        print(f"FAIL negative case {nc}: expected rc=2, got rc={res.returncode}")
        sys.exit(1)
    print(f"PASS negative {' '.join(nc)}")

print("ALL PRESET AUTOTESTS PASSED")
PY
