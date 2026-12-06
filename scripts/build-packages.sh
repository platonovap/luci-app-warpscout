#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MAKEFILE_PATH="$ROOT_DIR/Makefile"

read_mk_var() {
	local var_name="$1"
	sed -n "s/^${var_name}:=//p" "$MAKEFILE_PATH" | head -n 1 | tr -d '\r'
}

PKG_NAME="${PKG_NAME:-$(read_mk_var PKG_NAME)}"
PKG_VERSION="${PKG_VERSION:-$(read_mk_var PKG_VERSION)}"
PKG_RELEASE="${PKG_RELEASE:-$(read_mk_var PKG_RELEASE)}"
PKG_LICENSE="${PKG_LICENSE:-$(read_mk_var PKG_LICENSE)}"
LUCI_TITLE="${LUCI_TITLE:-$(read_mk_var LUCI_TITLE)}"
LUCI_DEPENDS="${LUCI_DEPENDS:-$(read_mk_var LUCI_DEPENDS)}"

if [[ -z "$PKG_NAME" || -z "$PKG_VERSION" || -z "$PKG_RELEASE" ]]; then
	echo "Failed to read package metadata from $MAKEFILE_PATH" >&2
	exit 1
fi

FULL_VERSION="${PKG_VERSION}-r${PKG_RELEASE}"
I18N_PKG_NAME="luci-i18n-warpscout-ru"
PROJECT_URL="https://github.com/platonovap/luci-app-warpscout"
MAINTAINER="platonovap"

OUTPUT_DIR="${1:-$ROOT_DIR/dist}"
BUILD_DIR="${BUILD_DIR:-$ROOT_DIR/build/pkg}"
SDK_CACHE_DIR="${SDK_CACHE_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/warpscout/openwrt-sdk}"
SDK_DIR="${SDK_DIR:-$SDK_CACHE_DIR/extracted}"

IPK_SDK_URL="${IPK_SDK_URL:-https://downloads.openwrt.org/releases/24.10.8/targets/x86/64/openwrt-sdk-24.10.8-x86-64_gcc-13.3.0_musl.Linux-x86_64.tar.zst}"
APK_SDK_URL="${APK_SDK_URL:-https://downloads.openwrt.org/releases/25.12.6/targets/x86/64/openwrt-sdk-25.12.6-x86-64_gcc-14.3.0_musl.Linux-x86_64.tar.zst}"

# Convert Makefile LUCI_DEPENDS (+pkg1 +pkg2) to ipk/apk dependency lists.
# Dependencies are NOT compiled here; opkg/apk installs them from OpenWrt feeds on the router.
build_depends_lists() {
	local tokens=()
	local dep
	for dep in $LUCI_DEPENDS; do
		dep="${dep#+}"
		[[ -n "$dep" ]] && tokens+=("$dep")
	done
	APP_DEPENDS_IPK="libc"
	APP_DEPENDS_APK="libc"
	for dep in "${tokens[@]}"; do
		APP_DEPENDS_IPK="${APP_DEPENDS_IPK}, ${dep}"
		APP_DEPENDS_APK="${APP_DEPENDS_APK} ${dep}"
	done
}

ensure_host_deps() {
	local missing=()
	local cmd
	for cmd in curl fakeroot flock gcc git make sha256sum tar zstd; do
		command -v "$cmd" >/dev/null 2>&1 || missing+=("$cmd")
	done
	if ((${#missing[@]} > 0)); then
		echo "Missing host dependencies: ${missing[*]}" >&2
		exit 1
	fi
}

download_sdk_archive() {
	local url="$1"
	local archive_name
	archive_name="$(basename "$url")"
	local archive_path="$SDK_CACHE_DIR/$archive_name"
	mkdir -p "$SDK_CACHE_DIR"
	if [[ ! -f "$archive_path" ]]; then
		echo "Downloading SDK: $url" >&2
		curl --fail --location --retry 3 --output "$archive_path.part" "$url"
		mv "$archive_path.part" "$archive_path"
	fi
	printf '%s\n' "$archive_path"
}

extract_sdk() {
	local kind="$1"
	local archive_path="$2"
	local sdk_url="$3"
	local destination="$SDK_DIR/$kind"
	local marker_file="$destination/.warpscout-sdk-url"
	local temp_dir
	local extracted_root

	mkdir -p "$SDK_DIR"
	if [[ -d "$destination" && -f "$marker_file" ]] && [[ "$(cat "$marker_file")" == "$sdk_url" ]]; then
		printf '%s\n' "$destination"
		return 0
	fi

	rm -rf "$destination"
	temp_dir="$(mktemp -d "$SDK_DIR/.${kind}.XXXXXX")"
	tar --zstd -xf "$archive_path" -C "$temp_dir"
	extracted_root="$(find "$temp_dir" -mindepth 1 -maxdepth 1 -type d | head -n 1)"
	mv "$extracted_root" "$destination"
	printf '%s\n' "$sdk_url" >"$marker_file"
	rmdir "$temp_dir" 2>/dev/null || true
	printf '%s\n' "$destination"
}

ensure_po2lmo() {
	local ipk_sdk_dir="$1"
	local cached_po2lmo="$SDK_CACHE_DIR/po2lmo"
	local sdk_po2lmo="$ipk_sdk_dir/staging_dir/hostpkg/bin/po2lmo"
	local luci_src_dir="$ipk_sdk_dir/feeds/luci/modules/luci-base/src"

	if [[ -x "$cached_po2lmo" ]]; then
		printf '%s\n' "$cached_po2lmo"
		return 0
	fi
	if [[ -x "$sdk_po2lmo" ]]; then
		cp "$sdk_po2lmo" "$cached_po2lmo"
		chmod 0755 "$cached_po2lmo"
		printf '%s\n' "$cached_po2lmo"
		return 0
	fi

	if [[ ! -f "$luci_src_dir/po2lmo.c" ]]; then
		(
			cd "$ipk_sdk_dir"
			rm -rf feeds/luci
			./scripts/feeds update luci >&2
		)
	fi

	make -C "$luci_src_dir" po2lmo >&2
	cp "$luci_src_dir/po2lmo" "$cached_po2lmo"
	chmod 0755 "$cached_po2lmo"
	printf '%s\n' "$cached_po2lmo"
}

normalize_modes() {
	local root_dir="$1"
	find "$root_dir" -type d -exec chmod 0755 {} +
	find "$root_dir" -type f -exec chmod 0644 {} +
}

build_app_root() {
	local output_root="$1"
	rm -rf "$output_root"
	mkdir -p "$output_root/www"

	cp -a "$ROOT_DIR/htdocs/." "$output_root/www/"
	cp -a "$ROOT_DIR/root/." "$output_root/"

	normalize_modes "$output_root"
	chmod 0755 "$output_root"/usr/libexec/warpscout/*.sh
	chmod 0600 "$output_root/etc/config/warpscout"
}

build_i18n_root() {
	local output_root="$1"
	local po2lmo_bin="$2"
	local lmo_path="$output_root/usr/lib/lua/luci/i18n/warpscout.ru.lmo"

	rm -rf "$output_root"
	mkdir -p "$output_root/etc/uci-defaults" "$(dirname "$lmo_path")"

	cat >"$output_root/etc/uci-defaults/luci-i18n-warpscout-ru" <<'EOF'
uci set luci.languages.ru='Русский (Russian)'; uci commit luci
EOF

	"$po2lmo_bin" "$ROOT_DIR/po/ru/warpscout.po" "$lmo_path"

	normalize_modes "$output_root"
	chmod 0755 "$output_root/etc/uci-defaults/luci-i18n-warpscout-ru"
}

generate_apk_metadata_files() {
	local package_name="$1"
	local package_root="$2"
	local conffile_path="${3:-}"
	local list_file="$package_root/lib/apk/packages/${package_name}.list"

	mkdir -p "$(dirname "$list_file")"
	(
		cd "$package_root"
		find . -type f ! -path './lib/apk/packages/*' | LC_ALL=C sort | sed 's#^\./#/#'
	) >"$list_file"

	if [[ -n "$conffile_path" ]]; then
		local conffiles_file="$package_root/lib/apk/packages/${package_name}.conffiles"
		local conffiles_static_file="$package_root/lib/apk/packages/${package_name}.conffiles_static"
		local hash_value
		hash_value="$(sha256sum "$package_root$conffile_path" | awk '{print $1}')"
		printf '%s\n' "$conffile_path" >"$conffiles_file"
		printf '%s %s\n' "$conffile_path" "$hash_value" >"$conffiles_static_file"
	fi
}

installed_size_bytes() {
	du -sk "$1" | awk '{print $1 * 1024}'
}

write_app_ipk_control() {
	local control_dir="$1"
	local installed_size="$2"
	rm -rf "$control_dir"
	mkdir -p "$control_dir"

	cat >"$control_dir/control" <<EOF
Package: ${PKG_NAME}
Version: ${FULL_VERSION}
Depends: ${APP_DEPENDS_IPK}
License: ${PKG_LICENSE}
Section: luci
URL: ${PROJECT_URL}
Maintainer: ${MAINTAINER}
Architecture: all
Installed-Size: ${installed_size}
Description: ${LUCI_TITLE}
EOF

	cat >"$control_dir/conffiles" <<'EOF'
/etc/config/warpscout
EOF

	cat >"$control_dir/postinst" <<'EOF'
#!/bin/sh
[ -n "${IPKG_INSTROOT}" ] && exit 0
chmod 755 /usr/libexec/warpscout/*.sh 2>/dev/null || true
rm -rf /tmp/luci-indexcache* /tmp/luci-modulecache 2>/dev/null || true
/etc/init.d/rpcd restart 2>/dev/null || true
exit 0
EOF

	cat >"$control_dir/prerm" <<'EOF'
#!/bin/sh
[ -n "${IPKG_INSTROOT}" ] && exit 0
if [ -f /tmp/warpscout/lock ]; then
	job_dir="$(sed -n '2p' /tmp/warpscout/lock 2>/dev/null || true)"
	if [ -n "$job_dir" ] && [ -x /usr/libexec/warpscout/stop.sh ]; then
		: >"$job_dir/stop.flag"
		/usr/libexec/warpscout/stop.sh "$job_dir" scan || true
	fi
fi
exit 0
EOF
	chmod 0755 "$control_dir/postinst" "$control_dir/prerm"
}

write_i18n_ipk_control() {
	local control_dir="$1"
	local installed_size="$2"
	rm -rf "$control_dir"
	mkdir -p "$control_dir"

	cat >"$control_dir/control" <<EOF
Package: ${I18N_PKG_NAME}
Version: ${FULL_VERSION}
Depends: libc, ${PKG_NAME}
License: ${PKG_LICENSE}
Section: luci
URL: ${PROJECT_URL}
Maintainer: ${MAINTAINER}
Architecture: all
Installed-Size: ${installed_size}
Description: Translation for ${PKG_NAME} - Русский (Russian)
EOF

	cat >"$control_dir/postinst" <<'EOF'
#!/bin/sh
[ "${IPKG_NO_SCRIPT}" = "1" ] && exit 0
[ -s "${IPKG_INSTROOT}/lib/functions.sh" ] || exit 0
. "${IPKG_INSTROOT}/lib/functions.sh"
default_postinst "$0" "$@"
EOF

	cat >"$control_dir/prerm" <<'EOF'
#!/bin/sh
[ -s "${IPKG_INSTROOT}/lib/functions.sh" ] || exit 0
. "${IPKG_INSTROOT}/lib/functions.sh"
default_prerm "$0" "$@"
EOF
	chmod 0755 "$control_dir/postinst" "$control_dir/prerm"
}

build_ipk_package() {
	local ipkg_build_bin="$1"
	local package_name="$2"
	local data_root="$3"
	local control_root="$4"
	local output_file="$5"
	local stage_dir="$BUILD_DIR/ipk-${package_name}"
	local pkg_root="$stage_dir/pkg"

	rm -rf "$stage_dir"
	mkdir -p "$pkg_root/CONTROL"
	cp -a "$data_root/." "$pkg_root/"
	cp -a "$control_root/." "$pkg_root/CONTROL/"

	rm -f "$output_file"
	# shellcheck disable=SC2016
	fakeroot sh -c '
		chown -R 0:0 "$1"
		exec "$2" "$1" "$3"
	' sh "$pkg_root" "$ipkg_build_bin" "$stage_dir" >/dev/null

	local built_file="$stage_dir/${package_name}_${FULL_VERSION}_all.ipk"
	if [[ ! -f "$built_file" ]]; then
		echo "Expected IPK not found: $built_file" >&2
		exit 1
	fi
	mv "$built_file" "$output_file"
}

write_apk_scripts() {
	local scripts_dir="$1"
	rm -rf "$scripts_dir"
	mkdir -p "$scripts_dir"

	cat >"$scripts_dir/app-pre-install.sh" <<'EOF'
#!/bin/sh
exit 0
EOF

	cat >"$scripts_dir/app-post-install.sh" <<'EOF'
#!/bin/sh
[ -n "${IPKG_INSTROOT}" ] && exit 0
chmod 755 /usr/libexec/warpscout/*.sh 2>/dev/null || true
rm -rf /tmp/luci-indexcache* /tmp/luci-modulecache 2>/dev/null || true
/etc/init.d/rpcd restart 2>/dev/null || true
exit 0
EOF

	cat >"$scripts_dir/app-post-upgrade.sh" <<'EOF'
#!/bin/sh
[ -n "${IPKG_INSTROOT}" ] && exit 0
chmod 755 /usr/libexec/warpscout/*.sh 2>/dev/null || true
rm -rf /tmp/luci-indexcache* /tmp/luci-modulecache 2>/dev/null || true
/etc/init.d/rpcd restart 2>/dev/null || true
exit 0
EOF

	cat >"$scripts_dir/app-pre-deinstall.sh" <<'EOF'
#!/bin/sh
[ -n "${IPKG_INSTROOT}" ] && exit 0
if [ -f /tmp/warpscout/lock ]; then
	job_dir="$(sed -n '2p' /tmp/warpscout/lock 2>/dev/null || true)"
	if [ -n "$job_dir" ] && [ -x /usr/libexec/warpscout/stop.sh ]; then
		: >"$job_dir/stop.flag"
		/usr/libexec/warpscout/stop.sh "$job_dir" scan || true
	fi
fi
exit 0
EOF

	cat >"$scripts_dir/app-pre-upgrade.sh" <<'EOF'
#!/bin/sh
exit 0
EOF

	cat >"$scripts_dir/i18n-pre-install.sh" <<'EOF'
#!/bin/sh
exit 0
EOF

	cat >"$scripts_dir/i18n-post-install.sh" <<'EOF'
#!/bin/sh
[ "${IPKG_NO_SCRIPT}" = "1" ] && exit 0
[ -s "${IPKG_INSTROOT}/lib/functions.sh" ] || exit 0
. "${IPKG_INSTROOT}/lib/functions.sh"
export root="${IPKG_INSTROOT}"
export pkgname="luci-i18n-warpscout-ru"
default_postinst
EOF

	cat >"$scripts_dir/i18n-post-upgrade.sh" <<'EOF'
#!/bin/sh
export PKG_UPGRADE=1
[ "${IPKG_NO_SCRIPT}" = "1" ] && exit 0
[ -s "${IPKG_INSTROOT}/lib/functions.sh" ] || exit 0
. "${IPKG_INSTROOT}/lib/functions.sh"
export root="${IPKG_INSTROOT}"
export pkgname="luci-i18n-warpscout-ru"
default_postinst
EOF

	cat >"$scripts_dir/i18n-pre-deinstall.sh" <<'EOF'
#!/bin/sh
[ -s "${IPKG_INSTROOT}/lib/functions.sh" ] || exit 0
. "${IPKG_INSTROOT}/lib/functions.sh"
export root="${IPKG_INSTROOT}"
export pkgname="luci-i18n-warpscout-ru"
default_prerm
EOF

	cat >"$scripts_dir/i18n-pre-upgrade.sh" <<'EOF'
#!/bin/sh
exit 0
EOF

	chmod 0755 "$scripts_dir"/*.sh
}

build_apk_package() {
	local apk_bin="$1"
	local package_name="$2"
	local description="$3"
	local depends="$4"
	local files_root="$5"
	local scripts_dir="$6"
	local script_prefix="$7"
	local output_file="$8"

	local temp_root="$BUILD_DIR/apk-root-${package_name}"
	local temp_scripts="$BUILD_DIR/apk-scripts-${package_name}"
	rm -rf "$temp_root" "$temp_scripts"
	cp -a "$files_root" "$temp_root"
	cp -a "$scripts_dir" "$temp_scripts"

	local runner="fakeroot"
	if command -v unshare >/dev/null 2>&1 && unshare -r true >/dev/null 2>&1; then
		runner="unshare -r"
	fi

	# shellcheck disable=SC2016
	$runner sh -c '
		chown -R 0:0 "$1" "$2"
		shift 2
		exec "$@"
	' sh "$temp_root" "$temp_scripts" \
		"$apk_bin" mkpkg \
		--files "$temp_root" \
		--output "$output_file" \
		-I "name:${package_name}" \
		-I "version:${FULL_VERSION}" \
		-I "description:${description}" \
		-I "arch:noarch" \
		-I "license:${PKG_LICENSE}" \
		-I "origin:${PKG_NAME}" \
		-I "maintainer:${MAINTAINER}" \
		-I "url:${PROJECT_URL}" \
		-I "depends:${depends}" \
		-s "pre-install:${temp_scripts}/${script_prefix}-pre-install.sh" \
		-s "post-install:${temp_scripts}/${script_prefix}-post-install.sh" \
		-s "pre-deinstall:${temp_scripts}/${script_prefix}-pre-deinstall.sh" \
		-s "pre-upgrade:${temp_scripts}/${script_prefix}-pre-upgrade.sh" \
		-s "post-upgrade:${temp_scripts}/${script_prefix}-post-upgrade.sh"
}

verify_ipk() {
	local pkg_file="$1"
	local expected_name="$2"
	local tmp_dir
	tmp_dir="$(mktemp -d)"
	tar -xzf "$pkg_file" -C "$tmp_dir"
	tar -xzf "$tmp_dir/control.tar.gz" -C "$tmp_dir"
	grep -q "^Package: ${expected_name}$" "$tmp_dir/control"
	grep -q "^Version: ${FULL_VERSION}$" "$tmp_dir/control"
	rm -rf "$tmp_dir"
}

verify_apk() {
	local apk_bin="$1"
	local pkg_file="$2"
	local expected_name="$3"
	local dump_file
	dump_file="$(mktemp)"
	"$apk_bin" adbdump "$pkg_file" >"$dump_file"
	grep -q "^  name: ${expected_name}$" "$dump_file"
	grep -q "^  version: ${FULL_VERSION}$" "$dump_file"
	rm -f "$dump_file"
}

main() {
	ensure_host_deps
	build_depends_lists

	mkdir -p "$OUTPUT_DIR" "$BUILD_DIR" "$SDK_CACHE_DIR"
	exec 9>"$SDK_CACHE_DIR/.build.lock"
	flock -n 9 || {
		echo "Another package build is already running" >&2
		exit 1
	}

	local ipk_archive apk_archive ipk_sdk_dir apk_sdk_dir po2lmo_bin ipkg_build_bin apk_bin
	ipk_archive="$(download_sdk_archive "$IPK_SDK_URL")"
	apk_archive="$(download_sdk_archive "$APK_SDK_URL")"
	ipk_sdk_dir="$(extract_sdk ipk "$ipk_archive" "$IPK_SDK_URL")"
	apk_sdk_dir="$(extract_sdk apk "$apk_archive" "$APK_SDK_URL")"

	po2lmo_bin="$(ensure_po2lmo "$ipk_sdk_dir")"
	ipkg_build_bin="$ipk_sdk_dir/scripts/ipkg-build"
	apk_bin="$apk_sdk_dir/staging_dir/host/bin/apk"
	[[ -x "$ipkg_build_bin" ]] || { echo "Missing $ipkg_build_bin" >&2; exit 1; }
	[[ -x "$apk_bin" ]] || { echo "Missing $apk_bin" >&2; exit 1; }

	local app_root="$BUILD_DIR/app-root"
	local i18n_root="$BUILD_DIR/i18n-root"
	local app_ctrl="$BUILD_DIR/app-ipk-control"
	local i18n_ctrl="$BUILD_DIR/i18n-ipk-control"
	local apk_scripts="$BUILD_DIR/apk-scripts"

	build_app_root "$app_root"
	build_i18n_root "$i18n_root" "$po2lmo_bin"

	write_app_ipk_control "$app_ctrl" "$(installed_size_bytes "$app_root")"
	write_i18n_ipk_control "$i18n_ctrl" "$(installed_size_bytes "$i18n_root")"

	build_ipk_package "$ipkg_build_bin" "$PKG_NAME" "$app_root" "$app_ctrl" \
		"$OUTPUT_DIR/${PKG_NAME}-openwrt24.ipk"
	build_ipk_package "$ipkg_build_bin" "$I18N_PKG_NAME" "$i18n_root" "$i18n_ctrl" \
		"$OUTPUT_DIR/${I18N_PKG_NAME}-openwrt24.ipk"

	generate_apk_metadata_files "$PKG_NAME" "$app_root" "/etc/config/warpscout"
	generate_apk_metadata_files "$I18N_PKG_NAME" "$i18n_root"
	write_apk_scripts "$apk_scripts"

	build_apk_package "$apk_bin" "$PKG_NAME" "$LUCI_TITLE" "$APP_DEPENDS_APK" \
		"$app_root" "$apk_scripts" "app" "$OUTPUT_DIR/${PKG_NAME}-openwrt25.apk"
	build_apk_package "$apk_bin" "$I18N_PKG_NAME" "Translation for ${PKG_NAME} - Русский (Russian)" \
		"libc ${PKG_NAME}" "$i18n_root" "$apk_scripts" "i18n" "$OUTPUT_DIR/${I18N_PKG_NAME}-openwrt25.apk"

	verify_ipk "$OUTPUT_DIR/${PKG_NAME}-openwrt24.ipk" "$PKG_NAME"
	verify_ipk "$OUTPUT_DIR/${I18N_PKG_NAME}-openwrt24.ipk" "$I18N_PKG_NAME"
	verify_apk "$apk_bin" "$OUTPUT_DIR/${PKG_NAME}-openwrt25.apk" "$PKG_NAME"
	verify_apk "$apk_bin" "$OUTPUT_DIR/${I18N_PKG_NAME}-openwrt25.apk" "$I18N_PKG_NAME"

	rm -rf "$BUILD_DIR"
	echo "Built packages in $OUTPUT_DIR:"
	ls -lh "$OUTPUT_DIR"/*.ipk "$OUTPUT_DIR"/*.apk
}

main "$@"
