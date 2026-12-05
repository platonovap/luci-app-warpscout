# Пресеты

| ID | Название | Команда | Примечания |
|---|---|---|---|
| `awg-quick` | AWG: быстрый | `scan -p awg -P` | Быстрый скан с tun-ping |
| `awg-no-ru` | AWG без нод в RU | `scan -p awg -P -exclude-country RU` | Фильтр по `node_country` |
| `awg-no-ru-speed` | AWG без RU + скорость | `scan -p awg -P -speed -exclude-country RU` | Долго |
| `awg-no-dme` | AWG без ноды DME | `scan -p awg -P -exclude-node DME` | Исключает московскую ноду |
| `awg-quic` | AWG: маскировка QUIC | `scan -p awg -P -gen-i1 quic -speed -exclude-country RU` | Долго |
| `awg-fastest` | AWG: самый быстрый | `scan -p awg -P -best-by speed -exclude-country RU` | Долго |
| `awg31` | AWG 3.1 без RU + скорость | `scan -p awg31 -P -speed -exclude-country RU` | Нужен клиент AWG 3.1 (mihomo >= 1.19.34) |
| `awg31-quic` | AWG 3.1 + QUIC | `scan -p awg31 -P -gen-i1 quic -speed -exclude-country RU` | Нужен клиент AWG 3.1 |
| `masque` | MASQUE (QUIC) | `scan -p masque -P -speed` | Фильтр по странам не поддерживается |
| `masque-h2` | MASQUE H2 (TCP) | `scan -p masque-h2 -P -speed -masque-sni www.apple.com` | При сбое используйте «Подобрать SNI» |
| `awg-ipv6` | AWG IPv6 без RU | `scan -p awg -P -6 -exclude-country RU` | Неактивен без глобального IPv6 |
| `awg-full` | AWG: полный скан | `scan -p awg -P -f -jt 4 -exclude-country RU` | Долго, безопасный `-jt 4` |
| `find-junk` | Подбор junk-параметров | `find-junk -gen-i1 random` | Остановите вручную или ждите порога |
| `find-sni` | Подбор SNI (QUIC) | `find-sni -p masque` | |
| `find-sni-h2` | Подбор SNI (TCP) | `find-sni -p masque-h2` | |
| `warp-in-warp` | WARP-in-WARP | `scan -p awg -P -through <ENDPOINT>` | Требует внешний `ip:port` |
