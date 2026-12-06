#!/bin/sh
set -eu

REPO="platonovap/luci-app-warpscout"
WARPSCOUT_REPO="vernette/warpscout"
GITHUB_MIRROR="${GITHUB_MIRROR:-https://github.com}"
GITHUB_API="${GITHUB_API:-https://api.github.com}"
OPENWRT_RELEASE_FILE="${OPENWRT_RELEASE_FILE:-/etc/openwrt_release}"
MARKER_FILE="/etc/warpscout/.managed-bin"
APP_DEPS="luci-base rpcd-mod-ucode ucode-mod-fs ucode-mod-uci ucode-mod-ubus ca-bundle"

OPT_UNINSTALL=0
OPT_PURGE=0
OPT_KEEP_WARPSCOUT=0
OPT_APP_VER=""
OPT_WS_VER=""
OPT_WS_ONLY=0
OPT_NO_RU=0
OPT_LANG=""
OPT_FROM_DIR=""
OPT_DRY_RUN=0
OPT_YES=0

TMP_DIR=""
DL_TOOL=""
PKG_MGR=""
OPENWRT_VER=""
OPENWRT_MAJOR=""
DISTRIB_ARCH=""
ASSET_ARCH=""

cleanup() {
	if [ -n "$TMP_DIR" ] && [ -d "$TMP_DIR" ]; then
		rm -rf "$TMP_DIR"
	fi
}

msg() {
	en_text="$1"
	ru_text="${2:-$1}"
	if [ "$OPT_LANG" = "ru" ]; then
		printf '%s\n' "$ru_text"
	else
		printf '%s\n' "$en_text"
	fi
}

die() {
	msg "$1" "${2:-$1}" >&2
	exit 1
}

confirm() {
	prompt_en="$1"
	prompt_ru="${2:-$1}"
	if [ "$OPT_YES" -eq 1 ]; then
		return 0
	fi
	if [ "$OPT_LANG" = "ru" ]; then
		printf '%s [y/N]: ' "$prompt_ru"
	else
		printf '%s [y/N]: ' "$prompt_en"
	fi
	if [ -r /dev/tty ]; then
		IFS= read -r ans </dev/tty || ans=""
	elif [ -t 0 ]; then
		IFS= read -r ans || ans=""
	else
		die "Non-interactive mode without -y: confirmation required." "Неинтерактивный режим без -y: требуется подтверждение."
	fi
	case "$ans" in
	y | Y | yes | YES) return 0 ;;
	*) return 1 ;;
	esac
}

usage() {
	cat <<'EOF'
Usage: install.sh [OPTIONS]

Options:
  --uninstall              Remove luci-app-warpscout, i18n package, and warpscout
  --purge                  With --uninstall: also remove config, account, and saved data
  --keep-warpscout         With --uninstall: keep /usr/bin/warpscout
  --version X              Install specific luci-app-warpscout version (e.g. 0.1.0)
  --warpscout-version X    Install specific warpscout version (e.g. 0.18.0)
  --warpscout-only         Install or update only /usr/bin/warpscout
  --no-ru                  Do not install Russian localization package
  --lang en|ru             Message language (default: en or LuCI setting)
  --from-dir DIR           Offline install from local directory
  --dry-run                Print actions without making changes
  -y, --yes                Assume yes to all prompts
  -h, --help               Show this help
EOF
}

parse_args() {
	while [ "$#" -gt 0 ]; do
		case "$1" in
		--uninstall) OPT_UNINSTALL=1 ;;
		--purge) OPT_PURGE=1 ;;
		--keep-warpscout) OPT_KEEP_WARPSCOUT=1 ;;
		--version)
			shift
			[ "$#" -gt 0 ] || die "Missing value for --version" "Не указано значение для --version"
			OPT_APP_VER="$1"
			;;
		--warpscout-version)
			shift
			[ "$#" -gt 0 ] || die "Missing value for --warpscout-version" "Не указано значение для --warpscout-version"
			OPT_WS_VER="$1"
			;;
		--warpscout-only) OPT_WS_ONLY=1 ;;
		--no-ru) OPT_NO_RU=1 ;;
		--lang)
			shift
			[ "$#" -gt 0 ] || die "Missing value for --lang" "Не указано значение для --lang"
			OPT_LANG="$1"
			;;
		--from-dir)
			shift
			[ "$#" -gt 0 ] || die "Missing value for --from-dir" "Не указано значение для --from-dir"
			OPT_FROM_DIR="$1"
			;;
		--dry-run) OPT_DRY_RUN=1 ;;
		-y | --yes) OPT_YES=1 ;;
		-h | --help)
			usage
			exit 0
			;;
		*)
			die "Unknown option: $1" "Неизвестный параметр: $1"
			;;
		esac
		shift
	done

	if [ -z "$OPT_LANG" ]; then
		if command -v uci >/dev/null 2>&1; then
			luci_lang="$(uci -q get luci.main.lang 2>/dev/null || true)"
			case "$luci_lang" in
			ru*) OPT_LANG="ru" ;;
			*) OPT_LANG="en" ;;
			esac
		else
			OPT_LANG="en"
		fi
	fi
}

map_arch() {
	ma_arch="$1"
	case "$ma_arch" in
	x86_64) ASSET_ARCH="linux_amd64" ;;
	aarch64_*) ASSET_ARCH="linux_arm64" ;;
	mipsel_*) ASSET_ARCH="linux_mipsle" ;;
	mips64*) ASSET_ARCH="" ;;
	mips_*) ASSET_ARCH="linux_mips" ;;
	*) ASSET_ARCH="" ;;
	esac
}

detect_system() {
	[ -f "$OPENWRT_RELEASE_FILE" ] || die "Not an OpenWrt system ($OPENWRT_RELEASE_FILE not found)." "Система не является OpenWrt ($OPENWRT_RELEASE_FILE не найден)."

	DISTRIB_ARCH=""
	OPENWRT_VER=""
	while IFS= read -r line || [ -n "$line" ]; do
		case "$line" in
		DISTRIB_ARCH=*)
			DISTRIB_ARCH="${line#DISTRIB_ARCH=}"
			DISTRIB_ARCH="${DISTRIB_ARCH#[\'\"]}"
			DISTRIB_ARCH="${DISTRIB_ARCH%[\'\"]}"
			;;
		DISTRIB_RELEASE=*)
			OPENWRT_VER="${line#DISTRIB_RELEASE=}"
			OPENWRT_VER="${OPENWRT_VER#[\'\"]}"
			OPENWRT_VER="${OPENWRT_VER%[\'\"]}"
			;;
		esac
	done <"$OPENWRT_RELEASE_FILE"

	map_arch "$DISTRIB_ARCH"
	if [ -z "$ASSET_ARCH" ]; then
		die "Unsupported architecture: '$DISTRIB_ARCH'. warpscout provides Linux binaries only for amd64, arm64, mips, mipsle." \
			"Неподдерживаемая архитектура: '$DISTRIB_ARCH'. warpscout выпускает бинарники только для amd64, arm64, mips, mipsle."
	fi

	case "$OPENWRT_VER" in
	24.10.*)
		OPENWRT_MAJOR="openwrt24"
		PKG_MGR="opkg"
		;;
	25.12.*)
		OPENWRT_MAJOR="openwrt25"
		PKG_MGR="apk"
		;;
	*)
		msg "Warning: OpenWrt version '$OPENWRT_VER' is not 24.10.x or 25.12.x." \
			"Предупреждение: версия OpenWrt '$OPENWRT_VER' отличается от 24.10.x и 25.12.x."
		if [ "$OPT_DRY_RUN" -eq 0 ]; then
			confirm "Continue anyway?" "Всё равно продолжить?" || exit 1
		fi
		if command -v apk >/dev/null 2>&1; then
			PKG_MGR="apk"
			OPENWRT_MAJOR="openwrt25"
		else
			PKG_MGR="opkg"
			OPENWRT_MAJOR="openwrt24"
		fi
		;;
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
		die "No download tool found (curl, uclient-fetch, or wget required)." \
			"Не найден инструмент загрузки (требуется curl, uclient-fetch или wget)."
	fi
}

fetch_url() {
	fu_url="$1"
	fu_out="$2"
	fu_err="$TMP_DIR/fetch.err"
	fu_try=0
	while [ "$fu_try" -lt 3 ]; do
		fu_try=$((fu_try + 1))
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
		sleep 2
	done
	if [ -s "$fu_err" ]; then
		cat "$fu_err" >&2
	fi
	return 1
}

resolve_latest_ws_version() {
	if [ -n "$OPT_WS_VER" ]; then
		OPT_WS_VER="${OPT_WS_VER#v}"
		return 0
	fi
	rlw_json="$TMP_DIR/ws_latest.json"
	if fetch_url "$GITHUB_API/repos/$WARPSCOUT_REPO/releases/latest" "$rlw_json"; then
		rlw_tag="$(sed -n 's/.*"tag_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$rlw_json" | head -n 1)"
		if [ -n "$rlw_tag" ]; then
			OPT_WS_VER="${rlw_tag#v}"
			return 0
		fi
	fi
	die "Failed to resolve latest warpscout version. Specify --warpscout-version." \
		"Не удалось определить последнюю версию warpscout. Укажите --warpscout-version."
}

verify_sha256_value() {
	vsv_file="$1"
	vsv_expected="$2"
	if ! command -v sha256sum >/dev/null 2>&1; then
		msg "Warning: sha256sum not found, skipping checksum verification." \
			"Предупреждение: sha256sum не найден, проверка контрольной суммы пропущена."
		return 0
	fi
	vsv_actual="$(sha256sum "$vsv_file" | awk '{print $1}')"
	[ "$vsv_actual" = "$vsv_expected" ] || die "Checksum mismatch for $vsv_file (expected $vsv_expected, got $vsv_actual)" \
		"Несовпадение контрольной суммы для $vsv_file (ожидалось $vsv_expected, получено $vsv_actual)"
}

install_warpscout_bin() {
	resolve_latest_ws_version
	iwb_asset="warpscout_${OPT_WS_VER}_${ASSET_ARCH}.tar.gz"
	iwb_url="$GITHUB_MIRROR/$WARPSCOUT_REPO/releases/download/v${OPT_WS_VER}/${iwb_asset}"

	msg "Installing warpscout v${OPT_WS_VER} (${ASSET_ARCH})..." \
		"Установка warpscout v${OPT_WS_VER} (${ASSET_ARCH})..."

	if [ "$OPT_DRY_RUN" -eq 1 ]; then
		msg "[dry-run] Would download $iwb_url -> /usr/bin/warpscout" \
			"[dry-run] Загрузка $iwb_url -> /usr/bin/warpscout"
		return 0
	fi

	iwb_tgz="$TMP_DIR/$iwb_asset"
	if [ -n "$OPT_FROM_DIR" ] && [ -f "$OPT_FROM_DIR/$iwb_asset" ]; then
		cp "$OPT_FROM_DIR/$iwb_asset" "$iwb_tgz"
	else
		fetch_url "$iwb_url" "$iwb_tgz" || die "Failed to download $iwb_url" "Не удалось скачать $iwb_url"
	fi

	# Check digest from GitHub API JSON if present
	if [ -f "$TMP_DIR/ws_latest.json" ]; then
		iwb_digest="$(tr '\n' ' ' <"$TMP_DIR/ws_latest.json" | sed -n "s/.*${iwb_asset}[^\}]*\"digest\"[[:space:]]*:[[:space:]]*\"sha256:\([a-f0-9]\{64\}\)\".*/\1/p" | head -n 1 || true)"
		if [ -n "$iwb_digest" ]; then
			verify_sha256_value "$iwb_tgz" "$iwb_digest"
		else
			msg "Notice: SHA256 digest unavailable in API response for $iwb_asset." \
				"Примечание: SHA256-дайджест для $iwb_asset отсутствует в ответе API."
		fi
	fi

	tar -xzf "$iwb_tgz" -C "$TMP_DIR" warpscout || die "Failed to extract warpscout" "Не удалось распаковать warpscout"
	chmod 755 "$TMP_DIR/warpscout"
	"$TMP_DIR/warpscout" version >/dev/null || die "Downloaded binary failed self-check (warpscout version)" \
		"Скачанный бинарник не прошёл проверку (warpscout version)"

	iwb_bak=""
	if [ -f /usr/bin/warpscout ]; then
		iwb_bak="$TMP_DIR/warpscout.bak"
		cp /usr/bin/warpscout "$iwb_bak"
	fi
	if ! mv -f "$TMP_DIR/warpscout" /usr/bin/warpscout; then
		if [ -n "$iwb_bak" ]; then
			mv -f "$iwb_bak" /usr/bin/warpscout || true
		fi
		die "Failed to install /usr/bin/warpscout" "Не удалось установить /usr/bin/warpscout"
	fi
	mkdir -p /etc/warpscout
	chmod 700 /etc/warpscout
	: >"$MARKER_FILE"
}

missing_app_deps() {
	mad_missing=""
	for mad_pkg in $APP_DEPS; do
		if [ "$PKG_MGR" = "apk" ]; then
			if ! apk info -e "$mad_pkg" >/dev/null 2>&1; then
				mad_missing="$mad_missing $mad_pkg"
			fi
		else
			if ! opkg status "$mad_pkg" 2>/dev/null | grep -q "Status:.*installed"; then
				mad_missing="$mad_missing $mad_pkg"
			fi
		fi
	done
	printf '%s\n' "${mad_missing# }"
}

install_app_packages() {
	iap_ext="ipk"
	[ "$PKG_MGR" = "apk" ] && iap_ext="apk"

	iap_app="luci-app-warpscout-${OPENWRT_MAJOR}.${iap_ext}"
	iap_ru="luci-i18n-warpscout-ru-${OPENWRT_MAJOR}.${iap_ext}"

	if [ "$OPT_DRY_RUN" -eq 1 ]; then
		msg "[dry-run] Would ensure OpenWrt dependencies ($APP_DEPS) and install $iap_app via $PKG_MGR" \
			"[dry-run] Проверка/установка зависимостей OpenWrt ($APP_DEPS) и $iap_app через $PKG_MGR"
		[ "$OPT_NO_RU" -eq 0 ] && msg "[dry-run] Would install $iap_ru via $PKG_MGR" "[dry-run] Установка $iap_ru через $PKG_MGR"
		return 0
	fi

	iap_base_url="$GITHUB_MIRROR/$REPO/releases/latest/download"
	if [ -n "$OPT_APP_VER" ]; then
		iap_base_url="$GITHUB_MIRROR/$REPO/releases/download/v${OPT_APP_VER#v}"
	fi

	iap_files="$TMP_DIR/$iap_app"
	if [ -n "$OPT_FROM_DIR" ]; then
		cp "$OPT_FROM_DIR/$iap_app" "$TMP_DIR/$iap_app" || die "Missing $OPT_FROM_DIR/$iap_app" "Отсутствует $OPT_FROM_DIR/$iap_app"
		if [ "$OPT_NO_RU" -eq 0 ] && [ -f "$OPT_FROM_DIR/$iap_ru" ]; then
			cp "$OPT_FROM_DIR/$iap_ru" "$TMP_DIR/$iap_ru"
			iap_files="$iap_files $TMP_DIR/$iap_ru"
		fi
		if [ -f "$OPT_FROM_DIR/SHA256SUMS" ]; then
			cp "$OPT_FROM_DIR/SHA256SUMS" "$TMP_DIR/SHA256SUMS"
		fi
	else
		fetch_url "$iap_base_url/SHA256SUMS" "$TMP_DIR/SHA256SUMS" || die "Failed to download SHA256SUMS" "Не удалось скачать SHA256SUMS"
		fetch_url "$iap_base_url/$iap_app" "$TMP_DIR/$iap_app" || die "Failed to download $iap_app" "Не удалось скачать $iap_app"
		if [ "$OPT_NO_RU" -eq 0 ]; then
			fetch_url "$iap_base_url/$iap_ru" "$TMP_DIR/$iap_ru" || die "Failed to download $iap_ru" "Не удалось скачать $iap_ru"
			iap_files="$iap_files $TMP_DIR/$iap_ru"
		fi
	fi

	if [ -f "$TMP_DIR/SHA256SUMS" ] && command -v sha256sum >/dev/null 2>&1; then
		for f in $iap_files; do
			bn="$(basename "$f")"
			exp="$(awk -v name="$bn" '$2 == name {print $1}' "$TMP_DIR/SHA256SUMS")"
			[ -n "$exp" ] && verify_sha256_value "$f" "$exp"
		done
	fi

	iap_missing_deps="$(missing_app_deps)"
	if [ -n "$iap_missing_deps" ]; then
		msg "Installing missing OpenWrt dependencies: $iap_missing_deps" \
			"Установка недостающих зависимостей OpenWrt: $iap_missing_deps"
	fi

	if [ "$PKG_MGR" = "opkg" ]; then
		if [ -z "$OPT_FROM_DIR" ]; then
			opkg update
		elif [ -n "$iap_missing_deps" ]; then
			opkg update || true
		fi
		# shellcheck disable=SC2086
		opkg install $iap_missing_deps $iap_files
	else
		msg "Note: installing unsigned apk package (--allow-untrusted)." \
			"Примечание: установка неподписанного apk-пакета (--allow-untrusted)."
		if [ -z "$OPT_FROM_DIR" ]; then
			apk update
		elif [ -n "$iap_missing_deps" ]; then
			apk update || true
		fi
		# shellcheck disable=SC2086
		apk add --allow-untrusted $iap_missing_deps $iap_files
	fi

	rm -rf /tmp/luci-indexcache* /tmp/luci-modulecache 2>/dev/null || true
	/etc/init.d/rpcd restart 2>/dev/null || true
}

do_uninstall() {
	if [ "$OPT_DRY_RUN" -eq 1 ]; then
		msg "[dry-run] Would uninstall luci-app-warpscout and warpscout" \
			"[dry-run] Удаление luci-app-warpscout и warpscout"
		return 0
	fi

	if [ -f /tmp/warpscout/lock ] && [ -x /usr/libexec/warpscout/stop.sh ]; then
		jdir="$(sed -n '2p' /tmp/warpscout/lock 2>/dev/null || true)"
		if [ -n "$jdir" ]; then
			: >"$jdir/stop.flag"
			/usr/libexec/warpscout/stop.sh "$jdir" scan || true
		fi
	fi

	if [ "$PKG_MGR" = "apk" ]; then
		apk del luci-i18n-warpscout-ru luci-app-warpscout 2>/dev/null || true
	else
		opkg remove luci-i18n-warpscout-ru luci-app-warpscout 2>/dev/null || true
	fi

	if [ "$OPT_KEEP_WARPSCOUT" -eq 0 ] && [ -f /usr/bin/warpscout ]; then
		if [ -f "$MARKER_FILE" ] || confirm "Remove /usr/bin/warpscout (was not installed by this script)?" "Удалить /usr/bin/warpscout (установлен не этим скриптом)?"; then
			rm -f /usr/bin/warpscout "$MARKER_FILE"
		fi
	fi

	if [ "$OPT_PURGE" -eq 1 ]; then
		rm -rf /etc/config/warpscout /etc/warpscout /tmp/warpscout
		msg "All warpscout data purged." "Все данные warpscout удалены."
	else
		msg "Uninstalled. Account and config preserved in /etc/warpscout and /etc/config/warpscout." \
			"Удалено. Аккаунт и настройки сохранены в /etc/warpscout и /etc/config/warpscout."
	fi

	rm -rf /tmp/luci-indexcache* /tmp/luci-modulecache 2>/dev/null || true
	/etc/init.d/rpcd restart 2>/dev/null || true
}

main() {
	parse_args "$@"
	TMP_DIR="$(mktemp -d)"
	trap cleanup EXIT

	if [ "$OPT_DRY_RUN" -eq 0 ] && [ "$(id -u)" -ne 0 ]; then
		die "This script must be run as root." "Скрипт должен запускаться от root."
	fi

	detect_system

	if [ "$OPT_UNINSTALL" -eq 1 ]; then
		do_uninstall
		return 0
	fi

	if [ -z "$OPT_FROM_DIR" ]; then
		detect_downloader
	fi

	install_warpscout_bin
	if [ "$OPT_WS_ONLY" -eq 0 ]; then
		install_app_packages
	fi

	msg "Done! Open LuCI -> Services -> Warpscout. Uninstall: wget -qO- $GITHUB_MIRROR/$REPO/raw/main/install.sh | sh -s -- --uninstall" \
		"Готово! Откройте LuCI -> Службы -> Warpscout. Удаление: wget -qO- $GITHUB_MIRROR/$REPO/raw/main/install.sh | sh -s -- --uninstall"
}

main "$@"
