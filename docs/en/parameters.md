# Parameters & Validation Matrix

All flags match `warpscout` v0.18.0 (`flags.go`). Service flags (`-a`, `-stream-json`, `-conf`, `-o`, `-plain`) are managed by the backend and forbidden in user templates.

## Key Compatibility Rules
- `-node`, `-country`, `-exclude-node`, `-exclude-country`, `-sweep-ports`, and `-through` are **forbidden** with `masque` / `masque-h2`.
- `-sweep-ports` cannot be combined with `-port`.
- `-gen-junk`, `-gen-i1`, `-jc`, `-jmin`, `-jmax`, `-i1` apply only to `awg` / `awg31` (or `register` / `find-junk`).
- `-i1-sni` requires `-gen-i1`; `-gen-i1` and `-i1` are mutually exclusive.
- `1 <= jc <= 128`; `0 <= jmin <= jmax <= 1280`.
- AWG 3.1 flags (`-padding`, `-rekey-after`, `-rekey-timeout`, `-reject-after`, `-keepalive-timeout`, `-max-handshakes`, `-disable-cookies`, `-random-trailers`) apply only when `-p awg31` or `-inner-proto awg31`.
- `-tun-ping-count >= 5`; `-ping-target` requires `-P` and accepts IP or hostname without port/URL.
- `-mtu`: `576..1500`; `-port`: `0..65535`.
- `-table-off` is incompatible with `mihomo` / `mihomo-json`.
- `-dns` and `-no-dns` are mutually exclusive; `-dns` accepts IP addresses only.
- `-target`: IPv4 CIDR must be `/20../32`; IPv4 and IPv6 cannot be mixed.
