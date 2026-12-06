# Changelog

## 0.1.3 (2026-12-06)

- Fixed `LuCI.poll.remove()` error when starting tasks in Overview and SOCKS Test views.
- Fixed `rpcd` self-deadlock when checking Forkop uncommitted UCI changes (`ubus` `uci.changes` replaced with direct file/libuci checks).
- Optimized Results tab loading with a single `get_job_result` RPC call, non-blocking Forkop status loading, and `fetchFullArtifact` loop guard.
- Changed presets layout to full-width 4-line rows and prioritized Forkop-ready `awg31` presets at the top.
- Improved Active/Last Task header layout and completed Russian translations for task commands, states, phases, and duration units.

## 0.1.2 (2026-12-06)

- Added configurable application logging (`log_level`: `off`, `error`, `warn`, `info`, `debug`) to `/tmp/warpscout/app.log` with log viewer, refresh/copy/clear controls in **Account & Settings**.
- Wrapped `validate` and `start` RPC handlers with structured exception logging and error reporting, plus `.catch()` RPC error notifications in LuCI views.
- Replaced `rand()` with built-in `job_seq` counter in `warpscout.uc` so `start` does not fail when `ucode-mod-math` is absent.

## 0.1.1 (2026-12-06)

- Optimized CI package builds with SDK caching and direct `.ipk`/`.apk` packaging without building OpenWrt runtime dependencies.
- Updated `install.sh` to check/install missing OpenWrt dependencies, support offline `--from-dir` cleanly, and print downloader errors on failure.
- Added Forkop `2.0.0` integration: version check (`forkop show_version`), programmatic Cloudflare WARP tunnel discovery (skipping manual JSON outbounds), uncommitted UCI edit & permission checks, and applying `awg31` settings with stale parameter cleanup and rollback on reload failure.
- Fixed `ubus` schema for `validate` and `start` (`args: []`) so all LuCI run/register/validate/SOCKS actions execute properly.
- Renamed UI title from `WARPSCOUT` to `Warpscout` and documented installation options in `README.md` / `README_RU.md`.

## 0.1.0 (2026-12-05)

- Initial release of `luci-app-warpscout` and `luci-i18n-warpscout-ru`.
- Support for OpenWrt 24.10 (`ipk`) and 25.12 (`apk`).
- Full `warpscout` v0.18.0 CLI support: `register`, `scan`, `find-junk`, `find-sni`, `socks`, `version`.
- 16 built-in presets + custom template builder + live validation.
- Live NDJSON progress, paginated results, SOCKS5 test, account management, diagnostics, and cleanup.
