# Параметры и матрица совместимости

Все флаги соответствуют `warpscout` v0.18.0 (`flags.go`). Служебные флаги (`-a`, `-stream-json`, `-conf`, `-o`, `-plain`) управляются backend и запрещены в пользовательских шаблонах.

## Основные правила совместимости
- `-node`, `-country`, `-exclude-node`, `-exclude-country`, `-sweep-ports` и `-through` **запрещены** для `masque` / `masque-h2`.
- `-sweep-ports` нельзя сочетать с `-port`.
- `-gen-junk`, `-gen-i1`, `-jc`, `-jmin`, `-jmax`, `-i1` применимы только к `awg` / `awg31` (или `register` / `find-junk`).
- `-i1-sni` требует `-gen-i1`; `-gen-i1` и `-i1` взаимоисключающие.
- `1 <= jc <= 128`; `0 <= jmin <= jmax <= 1280`.
- Флаги AWG 3.1 (`-padding`, `-rekey-after`, `-rekey-timeout`, `-reject-after`, `-keepalive-timeout`, `-max-handshakes`, `-disable-cookies`, `-random-trailers`) действуют только при `-p awg31` или `-inner-proto awg31`.
- `-tun-ping-count >= 5`; `-ping-target` требует `-P` и принимает только IP или домен без порта/URL.
- `-mtu`: `576..1500`; `-port`: `0..65535`.
- `-table-off` несовместим с `mihomo` / `mihomo-json`.
- `-dns` и `-no-dns` взаимоисключающие; `-dns` принимает только IP-адреса.
- `-target`: IPv4 CIDR не шире `/20`; нельзя смешивать IPv4 и IPv6.
