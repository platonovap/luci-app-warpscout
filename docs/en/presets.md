# Presets

| ID | Name | Command | Notes |
|---|---|---|---|
| `awg-quick` | AWG: Quick | `scan -p awg -P` | Fast scan with tun-ping |
| `awg-no-ru` | AWG without RU nodes | `scan -p awg -P -exclude-country RU` | Filters by `node_country` |
| `awg-no-ru-speed` | AWG without RU + speed | `scan -p awg -P -speed -exclude-country RU` | Slow |
| `awg-no-dme` | AWG without DME node | `scan -p awg -P -exclude-node DME` | Excludes Moscow node |
| `awg-quic` | AWG: QUIC disguise | `scan -p awg -P -gen-i1 quic -speed -exclude-country RU` | Slow |
| `awg-fastest` | AWG: Fastest | `scan -p awg -P -best-by speed -exclude-country RU` | Slow |
| `awg31` | AWG 3.1 without RU + speed | `scan -p awg31 -P -speed -exclude-country RU` | Requires AWG 3.1 client (mihomo >= 1.19.34) |
| `awg31-quic` | AWG 3.1 + QUIC | `scan -p awg31 -P -gen-i1 quic -speed -exclude-country RU` | Requires AWG 3.1 client |
| `masque` | MASQUE (QUIC) | `scan -p masque -P -speed` | Country filter not supported |
| `masque-h2` | MASQUE H2 (TCP) | `scan -p masque-h2 -P -speed -masque-sni www.apple.com` | Use Find SNI if example SNI fails |
| `awg-ipv6` | AWG IPv6 without RU | `scan -p awg -P -6 -exclude-country RU` | Disabled without global IPv6 |
| `awg-full` | AWG: Full scan | `scan -p awg -P -f -jt 4 -exclude-country RU` | Slow, conservative `-jt 4` |
| `find-junk` | Find junk parameters | `find-junk -gen-i1 random` | Stop manually or wait for threshold |
| `find-sni` | Find SNI (QUIC) | `find-sni -p masque` | |
| `find-sni-h2` | Find SNI (TCP) | `find-sni -p masque-h2` | |
| `warp-in-warp` | WARP-in-WARP | `scan -p awg -P -through <ENDPOINT>` | Requires outer `ip:port` |
