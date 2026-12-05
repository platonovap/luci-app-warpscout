# luci-app-warpscout

[English](README.md) | **Русский**

Веб-интерфейс LuCI для [warpscout](https://github.com/vernette/warpscout) под **OpenWrt 24.10** (`.ipk` / `opkg`) и **OpenWrt 25.12** (`.apk` / `apk`).

Запуск `register`, `scan`, `find-junk`, `find-sni` и `socks` из веб-интерфейса LuCI (**Службы → WARPSCOUT**) без SSH: готовые пресеты, конструктор шаблонов с проверкой параметров, живой прогресс, экспорт конфигов и отчётов, безопасная очистка.

## Поддерживаемые версии и архитектуры

- **OpenWrt**: `24.10.x` (`opkg`), `25.12.x` (`apk`).
- **Поддерживаемые архитектуры** (ограничено релизами `warpscout` для Linux):
  - `x86_64` (`linux_amd64`)
  - `aarch64_*` (`linux_arm64`)
  - `mipsel_*` (`linux_mipsle`)
  - `mips_*` (`linux_mips`)
- **Неподдерживаемые архитектуры**: `arm_*` (ARMv5/6/7), `i386_*`, `mips64*`, `riscv64_*`.

## Установка

```sh
wget -qO- https://raw.githubusercontent.com/platonovap/luci-app-warpscout/main/install.sh | sh
```

## Обновление

Повторно выполните команду установки или обновите бинарник `warpscout` в **Службы → WARPSCOUT → Аккаунт и настройки**.

## Удаление

```sh
wget -qO- https://raw.githubusercontent.com/platonovap/luci-app-warpscout/main/install.sh | sh -s -- --uninstall
```

Добавьте `--purge`, чтобы удалить также `/etc/config/warpscout` и `/etc/warpscout/` (аккаунт WARP и сохранённые конфиги).

## Быстрый старт

1. Откройте **Службы → WARPSCOUT → Обзор / Запуск**.
2. Зарегистрируйте аккаунт WARP (мастер первого запуска).
3. Выберите пресет (например, **AWG без нод в RU**) и нажмите **Запустить**.
4. Откройте **Результаты** для просмотра эндпоинтов, копирования или скачивания конфига.

## Документация

Подробная документация: **[docs/ru/](docs/ru/README.md)** ([English](docs/en/README.md)).

## Благодарности

- Работает поверх [warpscout](https://github.com/vernette/warpscout).

## Лицензия

[MIT](LICENSE)
