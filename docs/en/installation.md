# Installation

## Online Installation

```sh
wget -qO- https://raw.githubusercontent.com/platonovap/luci-app-warpscout/main/install.sh | sh
```

### Installer Options
- `--version X`: specific `luci-app-warpscout` version
- `--warpscout-version X`: specific `warpscout` version
- `--warpscout-only`: install or update only `/usr/bin/warpscout`
- `--no-ru`: skip `luci-i18n-warpscout-ru`
- `--lang en|ru`: installer message language
- `--dry-run`: preview actions without modifying the system
- `-y, --yes`: non-interactive confirmation

### Mirrors
Set `GITHUB_MIRROR` and `GITHUB_API` environment variables if GitHub is blocked or proxied.

## Offline Installation (`--from-dir`)

1. Download `warpscout_<ver>_linux_<arch>.tar.gz`, `luci-app-warpscout-<openwrt24.ipk|openwrt25.apk>`, `luci-i18n-warpscout-ru-<openwrt24.ipk|openwrt25.apk>`, and `SHA256SUMS` to a directory on the router (e.g., `/tmp/ws-offline`).
2. Run:
   ```sh
   sh install.sh --from-dir /tmp/ws-offline -y
   ```

## Uninstallation

```sh
wget -qO- https://raw.githubusercontent.com/platonovap/luci-app-warpscout/main/install.sh | sh -s -- --uninstall
```
- `--keep-warpscout`: keep `/usr/bin/warpscout`
- `--purge`: remove `/etc/config/warpscout`, `/etc/warpscout/`, and `/tmp/warpscout/`
