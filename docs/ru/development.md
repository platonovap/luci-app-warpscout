# Разработка и сборка

## Тесты
- Unit-тесты runner (с mock-бинарником): `sh tests/test_runner.sh`
- Тесты установщика: `sh tests/test_installer.sh`
- Автотест пресетов (скачивает реальный `warpscout` amd64): `sh tests/test_presets.sh`
- Проверка локализации: `python3 tests/check_po.py`

## Сборка через OpenWrt SDK
CI использует `openwrt/gh-action-sdk` для:
- OpenWrt `24.10.8` (`x86_64-24.10.8`) → `.ipk`
- OpenWrt `25.12.6` (`x86_64-25.12.6`) → `.apk`

## Релиз
Отправка тега `v*` (например, `v0.1.0`) запускает `.github/workflows/release.yml`, который собирает `.ipk` и `.apk`, формирует `SHA256SUMS` и публикует GitHub Release.
