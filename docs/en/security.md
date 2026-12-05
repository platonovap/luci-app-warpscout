# Security

- **No shell injection**: Arguments are validated against a strict whitelist and passed as an explicit `argv` array without `eval` or `sh -c` concatenation.
- **ACLs**: Read-only ACL (`get_status`, `get_job`, `account_info`, `diagnose`, etc.) never exposes private keys or tokens. `get_artifact`, `account_backup`, `account_restore`, `start`, `stop`, and `cleanup` require `write` ACL.
- **File permissions**: `/etc/warpscout/account.json` and `/etc/config/warpscout` are stored with `0600` permissions; `/etc/warpscout/` and `/tmp/warpscout/jobs/` with `0700`.
- **SOCKS non-loopback**: Listening on non-loopback addresses requires explicit confirmation and never modifies firewall rules automatically.
