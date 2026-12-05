# Usage Guide

Open **Services → WARPSCOUT** in LuCI.

1. **Overview / Run**: First-run wizard (install binary, register account), preset cards, and live task monitor (auto-restores on page reload).
2. **Custom Template**: Build custom `scan`, `find-junk`, or `find-sni` commands with grouped fields, protocol-aware disabling, and raw argument mode.
3. **Results**: Inspect `working`, `picks`, and `torn` endpoints, filter by `seen_as` (display filter), copy/download/save configs, or launch per-endpoint verification and SOCKS test.
4. **SOCKS Test**: Start a local SOCKS5 proxy (`127.0.0.1:1080` by default) and verify exit IP via `curl`.
5. **Account & Settings**: Register/rotate keys, backup/restore/import account JSON, configure `GOMEMLIMIT`, timeouts, and run **System Diagnostics**.
6. **Cleanup**: Preview and selectively delete temporary job files, reports, caches, saved configs, templates, or account.
