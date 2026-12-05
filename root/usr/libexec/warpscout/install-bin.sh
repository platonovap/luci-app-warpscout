#!/bin/sh
set -eu

VER="${1:-}"
REPO="vernette/warpscout"
GITHUB_MIRROR="${GITHUB_MIRROR:-https://github.com}"
GITHUB_API="${GITHUB_API:-https://api.github.com}"

DISTRIB_ARCH=""
while IFS= read -r line || [ -n "$line" ]; do
	case "$line" in
	DISTRIB_ARCH=*)
		DISTRIB_ARCH="${line#DISTRIB_ARCH=}"
		DISTRIB_ARCH="${DISTRIB_ARCH#[\'\"]}"
		DISTRIB_ARCH="${DISTRIB_ARCH%[\'\"]}"
		;;
	esac
done </etc/openwrt_release

case "$DISTRIB_ARCH" in
x86_64) ASSET_ARCH="linux_amd64" ;;
aarch64_*) ASSET_ARCH="linux_arm64" ;;
mipsel_*) ASSET_ARCH="linux_mipsle" ;;
mips64*)
	echo "Unsupported arch: $DISTRIB_ARCH" >&2
	exit 1
	;;
mips_*) ASSET_ARCH="linux_mips" ;;
*)
	echo "Unsupported arch: $DISTRIB_ARCH" >&2
	exit 1
	;;
esac

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

fetch() {
	if command -v curl >/dev/null 2>&1; then
		curl -fsSL "$1" -o "$2"
	elif command -v uclient-fetch >/dev/null 2>&1; then
		uclient-fetch -q -O "$2" "$1"
	else
		wget -q -O "$2" "$1"
	fi
}

if [ -z "$VER" ]; then
	fetch "$GITHUB_API/repos/$REPO/releases/latest" "$TMP/rel.json"
	TAG="$(sed -n 's/.*"tag_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$TMP/rel.json" | head -n 1)"
	VER="${TAG#v}"
fi
VER="${VER#v}"
[ -n "$VER" ] || {
	echo "Cannot resolve version" >&2
	exit 1
}

URL="$GITHUB_MIRROR/$REPO/releases/download/v${VER}/warpscout_${VER}_${ASSET_ARCH}.tar.gz"
fetch "$URL" "$TMP/ws.tar.gz"
tar -xzf "$TMP/ws.tar.gz" -C "$TMP" warpscout
chmod 755 "$TMP/warpscout"
"$TMP/warpscout" version
mv -f "$TMP/warpscout" /usr/bin/warpscout
mkdir -p /etc/warpscout
: >/etc/warpscout/.managed-bin
echo "Installed warpscout $VER ($ASSET_ARCH)"
