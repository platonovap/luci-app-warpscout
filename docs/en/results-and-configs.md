# Results & Configs

- **Columns**: `ENDPOINT`, `SEEN AS`, `NODE`, `NODE LOCATION`, `ENDPOINT PING`, `TUN PING`, `LOSS`, `SPEED`.
- **Filter semantics**: `-country` / `-exclude-country` filter by `node_country`, not `seen_as`. Use the **Display filter (`seen_as`)** in the Results table to filter by exit region.
- **Private key masking**: Private keys in config previews are masked by default; click **Show keys** to reveal, or **Copy full config** to copy the unmasked config.
- **Native MASQUE**: Outputs `config.json` (usque format) and displays the `usque socks` command.
- **WARP-in-WARP (native)**: Contains two WireGuard/AWG interfaces in one file; split them before importing into a client.
- **Saved Configs**: Stored in `/etc/warpscout/configs/` (preserved across sysupgrade).
