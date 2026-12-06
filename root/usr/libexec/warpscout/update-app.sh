#!/bin/sh
set -eu

REPO="${REPO:-platonovap/luci-app-warpscout}"
GITHUB_MIRROR="${GITHUB_MIRROR:-https://github.com}"
GITHUB_API="${GITHUB_API:-https://api.github.com}"
STAGE_DIR="/tmp/warpscout/app-update"
STATUS_FILE="/tmp/warpscout/app-update.status"

CMD="${1:-}"
ARG="${2:-}"

detect_system() {
	if [ ! -f /etc/openwrt_release ]; then
		echo "Not an OpenWrt system (/etc/openwrt_release not found)"
		return 1
	fi
	OPENWRT_VER=""
	while IFS= read -r line || [ -n "$line" ]; do
		case "$line" in
		DISTRIB_RELEASE=*)
			OPENWRT_VER="${line#DISTRIB_RELEASE=}"
			OPENWRT_VER="${OPENWRT_VER#[\'\"]}"
			OPENWRT_VER="${OPENWRT_VER%[\'\"]}"
			;;
		esac
	done </etc/openwrt_release

	if command -v apk >/dev/null 2>&1; then
		PKG_MGR="apk"
		OPENWRT_MAJOR="openwrt25"
	elif command -v opkg >/dev/null 2>&1; then
		PKG_MGR="opkg"
		OPENWRT_MAJOR="openwrt24"
	else
		echo "Neither opkg nor apk found"
		return 1
	fi

	case "$OPENWRT_VER" in
	24.10.*) OPENWRT_MAJOR="openwrt24" ;;
	25.12.*) OPENWRT_MAJOR="openwrt25" ;;
	esac
}

detect_downloader() {
	if command -v curl >/dev/null 2>&1; then
		DL_TOOL="curl"
	elif command -v uclient-fetch >/dev/null 2>&1; then
		DL_TOOL="uclient-fetch"
	elif command -v wget >/dev/null 2>&1; then
		DL_TOOL="wget"
	else
		echo "No download tool found (curl, uclient-fetch, or wget required)"
		return 1
	fi
}

fetch_url() {
	fu_url="$1"
	fu_out="$2"
	fu_err="$STAGE_DIR/fetch.err"
	: >"$fu_err"
	case "$DL_TOOL" in
	curl)
		if curl -fsSL --connect-timeout 15 --max-time 120 "$fu_url" -o "$fu_out" 2>"$fu_err"; then
			return 0
		fi
		;;
	uclient-fetch)
		if uclient-fetch -T 60 -O "$fu_out" "$fu_url" 2>"$fu_err"; then
			return 0
		fi
		;;
	wget)
		if wget -T 60 -O "$fu_out" "$fu_url" 2>"$fu_err"; then
			return 0
		fi
		;;
	esac
	if [ -s "$fu_err" ]; then
		cat "$fu_err"
	fi
	return 1
}

is_ru_installed() {
	if [ "$PKG_MGR" = "apk" ]; then
		apk info -e luci-i18n-warpscout-ru >/dev/null 2>&1
	else
		opkg status luci-i18n-warpscout-ru 2>/dev/null | grep -q "Status:.*installed"
	fi
}

do_prepare() {
	dp_cur="${1#v}"
	detect_system
	detect_downloader

	rm -rf "$STAGE_DIR"
	mkdir -p "$STAGE_DIR"

	dp_json="$STAGE_DIR/latest.json"
	if ! dp_err="$(fetch_url "$GITHUB_API/repos/$REPO/releases/latest" "$dp_json")"; then
		echo "GitHub API error: ${dp_err:-failed to reach $GITHUB_API}"
		rm -rf "$STAGE_DIR"
		return 1
	fi

	dp_tag="$(sed -n 's/.*"tag_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$dp_json" | head -n 1)"
	dp_ver="${dp_tag#v}"
	if [ -z "$dp_ver" ]; then
		echo "Could not determine latest release version from GitHub API"
		rm -rf "$STAGE_DIR"
		return 1
	fi

	if [ -n "$dp_cur" ] && [ "$dp_ver" = "$dp_cur" ]; then
		rm -rf "$STAGE_DIR"
		echo "UP_TO_DATE:$dp_ver"
		return 0
	fi

	dp_ext="ipk"
	[ "$PKG_MGR" = "apk" ] && dp_ext="apk"
	dp_app="luci-app-warpscout-${OPENWRT_MAJOR}.${dp_ext}"
	dp_ru="luci-i18n-warpscout-ru-${OPENWRT_MAJOR}.${dp_ext}"
	dp_base="$GITHUB_MIRROR/$REPO/releases/download/v${dp_ver}"

	if ! dp_err="$(fetch_url "$dp_base/SHA256SUMS" "$STAGE_DIR/SHA256SUMS")"; then
		echo "Failed to download SHA256SUMS: ${dp_err:-network error}"
		rm -rf "$STAGE_DIR"
		return 1
	fi
	if ! dp_err="$(fetch_url "$dp_base/$dp_app" "$STAGE_DIR/$dp_app")"; then
		echo "Failed to download $dp_app: ${dp_err:-network error}"
		rm -rf "$STAGE_DIR"
		return 1
	fi

	dp_files="$STAGE_DIR/$dp_app"
	if is_ru_installed; then
		if ! dp_err="$(fetch_url "$dp_base/$dp_ru" "$STAGE_DIR/$dp_ru")"; then
			echo "Failed to download $dp_ru: ${dp_err:-network error}"
			rm -rf "$STAGE_DIR"
			return 1
		fi
		dp_files="$dp_files $STAGE_DIR/$dp_ru"
	fi

	if command -v sha256sum >/dev/null 2>&1; then
		for f in $dp_files; do
			bn="$(basename "$f")"
			exp="$(awk -v name="$bn" '$2 == name {print $1}' "$STAGE_DIR/SHA256SUMS")"
			if [ -n "$exp" ]; then
				act="$(sha256sum "$f" | awk '{print $1}')"
				if [ "$act" != "$exp" ]; then
					echo "Checksum mismatch for $bn"
					rm -rf "$STAGE_DIR"
					return 1
				fi
			fi
		done
	fi

	printf '%s\n' "$dp_files" >"$STAGE_DIR/files.list"
	echo "READY:$dp_ver"
}

do_apply() {
	da_ver="${1#v}"
	detect_system
	if [ ! -f "$STAGE_DIR/files.list" ]; then
		printf 'ERR:Missing staged package list\n' >"$STATUS_FILE"
		return 1
	fi
	da_files="$(cat "$STAGE_DIR/files.list")"
	if [ "$PKG_MGR" = "opkg" ]; then
		# shellcheck disable=SC2086
		if ! da_out="$(opkg install --force-reinstall $da_files 2>&1)"; then
			printf 'ERR:%s\n' "$da_out" >"$STATUS_FILE"
			rm -rf "$STAGE_DIR"
			return 1
		fi
	else
		# shellcheck disable=SC2086
		if ! da_out="$(apk add --allow-untrusted $da_files 2>&1)"; then
			printf 'ERR:%s\n' "$da_out" >"$STATUS_FILE"
			rm -rf "$STAGE_DIR"
			return 1
		fi
	fi

	printf 'OK:%s\n' "$da_ver" >"$STATUS_FILE"
	rm -rf "$STAGE_DIR"
	rm -rf /tmp/luci-indexcache* /tmp/luci-modulecache 2>/dev/null || true
	/etc/init.d/rpcd restart 2>/dev/null || true
	return 0
}

case "$CMD" in
prepare) do_prepare "$ARG" ;;
apply) do_apply "$ARG" ;;
*)
	echo "Usage: $0 <prepare|apply> [version]" >&2
	exit 2
	;;
esac
