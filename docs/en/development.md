# Development & Building

## Tests
- Runner unit tests (with mock binary): `sh tests/test_runner.sh`
- Installer tests: `sh tests/test_installer.sh`
- Preset autotests (downloads real `warpscout` amd64): `sh tests/test_presets.sh`
- Localization check: `python3 tests/check_po.py`

## Building with OpenWrt SDK
CI uses `openwrt/gh-action-sdk` for:
- OpenWrt `24.10.8` (`x86_64-24.10.8`) → `.ipk`
- OpenWrt `25.12.6` (`x86_64-25.12.6`) → `.apk`

## Releasing
Push a tag `v*` (e.g., `v0.1.0`) to trigger `.github/workflows/release.yml`, which builds `.ipk` and `.apk` packages, generates `SHA256SUMS`, and publishes the GitHub Release.
