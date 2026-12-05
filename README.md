# luci-app-warpscout

**English** | [Русский](README_RU.md)

LuCI web interface for [warpscout](https://github.com/vernette/warpscout) on **OpenWrt 24.10** (`.ipk` / `opkg`) and **OpenWrt 25.12** (`.apk` / `apk`).

Run `register`, `scan`, `find-junk`, `find-sni`, and `socks` directly from LuCI (**Services → WARPSCOUT**) without SSH: ready-to-use presets, custom command builder with live validation, real-time progress, config/report export, and safe cleanup.

## Supported Versions & Architectures

- **OpenWrt**: `24.10.x` (`opkg`), `25.12.x` (`apk`).
- **Supported architectures** (limited by upstream `warpscout` Linux releases):
  - `x86_64` (`linux_amd64`)
  - `aarch64_*` (`linux_arm64`)
  - `mipsel_*` (`linux_mipsle`)
  - `mips_*` (`linux_mips`)
- **Unsupported architectures**: `arm_*` (ARMv5/6/7), `i386_*`, `mips64*`, `riscv64_*`.

## Installation

```sh
wget -qO- https://raw.githubusercontent.com/platonovap/luci-app-warpscout/main/install.sh | sh
```

## Update

Re-run the same installation command, or update the `warpscout` binary directly from **Services → WARPSCOUT → Account & Settings**.

## Uninstall

```sh
wget -qO- https://raw.githubusercontent.com/platonovap/luci-app-warpscout/main/install.sh | sh -s -- --uninstall
```

Add `--purge` to also remove `/etc/config/warpscout` and `/etc/warpscout/` (WARP account and saved configs).

## Quick Start

1. Open **Services → WARPSCOUT → Overview / Run**.
2. Register a WARP account (first-run wizard).
3. Pick a preset (for example, **AWG without RU nodes**) and click **Run**.
4. Open **Results** to inspect endpoints, copy or download the generated config.

## Documentation

Full documentation is available in **[docs/en/](docs/en/README.md)** ([Russian](docs/ru/README.md)).

## Credits

- Powered by [warpscout](https://github.com/vernette/warpscout).

## License

[MIT](LICENSE)
