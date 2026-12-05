#!/bin/sh
set -eu

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
INST="$ROOT_DIR/install.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

make_rel() {
	printf "DISTRIB_RELEASE='%s'\nDISTRIB_ARCH='%s'\n" "$1" "$2" >"$TMP/openwrt_release"
}

# 1. Help
sh "$INST" --help >/dev/null
echo "PASS help"

# 2. Supported architectures (--dry-run)
for pair in "24.10.8:x86_64:linux_amd64" "25.12.6:aarch64_cortex-a53:linux_arm64" "24.10.8:mipsel_24kc:linux_mipsle" "24.10.8:mips_24kc:linux_mips"; do
	rel="${pair%%:*}"
	rest="${pair#*:}"
	arch="${rest%%:*}"
	expect="${rest#*:}"
	make_rel "$rel" "$arch"
	out="$(OPENWRT_RELEASE_FILE="$TMP/openwrt_release" sh "$INST" --dry-run --warpscout-version 0.18.0 -y)"
	if ! printf '%s' "$out" | grep -q "$expect"; then
		echo "FAIL arch $arch: expected $expect in output: $out"
		exit 1
	fi
	echo "PASS arch $arch -> $expect"
done

# 3. Unsupported architectures must fail cleanly
for bad_arch in "arm_cortex-a7_neon-vfpv4" "i386_pentium4" "mips64_octeonplus" "riscv64_riscv64"; do
	make_rel "24.10.8" "$bad_arch"
	if OPENWRT_RELEASE_FILE="$TMP/openwrt_release" sh "$INST" --dry-run --warpscout-version 0.18.0 -y 2>/dev/null; then
		echo "FAIL bad arch $bad_arch should have failed"
		exit 1
	fi
	echo "PASS rejected bad arch $bad_arch"
done

# 4. Dry-run uninstall
make_rel "25.12.6" "x86_64"
out="$(OPENWRT_RELEASE_FILE="$TMP/openwrt_release" sh "$INST" --uninstall --dry-run -y)"
if ! printf '%s' "$out" | grep -q "dry-run"; then
	echo "FAIL dry-run uninstall"
	exit 1
fi
echo "PASS dry-run uninstall"

echo "ALL INSTALLER TESTS PASSED"
