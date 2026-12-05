# Troubleshooting & Diagnostics

Use **Account & Settings → Check System** to run diagnostics (OpenWrt version, architecture, `warpscout` version, account, `/tmp` & `/overlay` space, RAM, system time, DNS, IPv4/IPv6 routes, ICMP, active VPN interfaces).

Common issues:
- **Exit code 137 (OOM)**: Reduce `-jt` (e.g. `4`), avoid `-f`, or lower `GOMEMLIMIT` (e.g. `16MiB`).
- **No working endpoints / torn down**: Try `-gen-i1 quic` or run `find-junk`, or switch to `masque-h2` + `find-sni`.
- **Active VPN on router**: Bind `warpscout` to WAN using `-I <wan_iface>`.
- **Clipboard over HTTP**: If browser blocks automatic copy, the app falls back to `execCommand('copy')` and then a pre-selected text modal.
