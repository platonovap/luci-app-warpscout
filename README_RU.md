# luci-app-warpscout

[English](README.md) | **Русский**

Веб-интерфейс LuCI для [warpscout](https://github.com/vernette/warpscout) под **OpenWrt 24.10** (`.ipk` / `opkg`) и **OpenWrt 25.12** (`.apk` / `apk`).

Запуск `register`, `scan`, `find-junk`, `find-sni` и `socks` из веб-интерфейса LuCI (**Службы → Warpscout**) без SSH: готовые пресеты, конструктор шаблонов с проверкой параметров, живой прогресс, экспорт конфигов и отчётов, безопасная очистка.

## Поддерживаемые версии и архитектуры

- **OpenWrt**: `24.10.x` (`opkg`), `25.12.x` (`apk`).
- **Поддерживаемые архитектуры** (ограничено релизами `warpscout` для Linux):
  - `x86_64` (`linux_amd64`)
  - `aarch64_*` (`linux_arm64`)
  - `mipsel_*` (`linux_mipsle`)
  - `mips_*` (`linux_mips`)
- **Неподдерживаемые архитектуры**: `arm_*` (ARMv5/6/7), `i386_*`, `mips64*`, `riscv64_*`.

## Установка

### Обычная установка (онлайн)

```sh
wget -qO- https://raw.githubusercontent.com/platonovap/luci-app-warpscout/main/install.sh | sh
```

### Варианты установки

- **С указанием конкретной версии**:
  ```sh
  wget -qO- https://raw.githubusercontent.com/platonovap/luci-app-warpscout/main/install.sh | sh -s -- --version 0.1.0 --warpscout-version 0.18.0
  ```
- **Через HTTP/SOCKS-прокси** (если `github.com` недоступен напрямую):
  ```sh
  wget -qO- https://raw.githubusercontent.com/platonovap/luci-app-warpscout/main/install.sh | https_proxy=http://<IP>:<PORT> sh
  ```
- **Через зеркало GitHub**:
  ```sh
  wget -qO- https://raw.githubusercontent.com/platonovap/luci-app-warpscout/main/install.sh | GITHUB_MIRROR=https://gh-proxy.com/https://github.com sh
  ```
- **Офлайн из локального каталога** (поместите `warpscout_<ver>_linux_<arch>.tar.gz`, `luci-app-warpscout-*.ipk`/`.apk`, `luci-i18n-warpscout-ru-*.ipk`/`.apk` и `SHA256SUMS` в `/tmp/ws`):
  ```sh
  wget -qO- https://raw.githubusercontent.com/platonovap/luci-app-warpscout/main/install.sh | sh -s -- --from-dir /tmp/ws
  ```
- **Без русской локализации**: добавьте `--no-ru`.
- **Пробный запуск без изменений**: добавьте `--dry-run`.

## Обновление

Повторно выполните команду установки или обновите бинарник `warpscout` в **Службы → Warpscout → Аккаунт и настройки**.

## Удаление

```sh
wget -qO- https://raw.githubusercontent.com/platonovap/luci-app-warpscout/main/install.sh | sh -s -- --uninstall
```

Добавьте `--purge`, чтобы удалить также `/etc/config/warpscout` и `/etc/warpscout/` (аккаунт WARP и сохранённые конфиги).

## Быстрый старт

1. Откройте **Службы → Warpscout → Обзор / Запуск**.
2. Зарегистрируйте аккаунт WARP (мастер первого запуска).
3. Выберите пресет (например, **AWG без нод в RU**) и нажмите **Запустить**.
4. Откройте **Результаты** для просмотра эндпоинтов, копирования или скачивания конфига.

## Документация

Подробная документация: **[docs/ru/](docs/ru/README.md)** ([English](docs/en/README.md)).

## Благодарности

- Работает поверх [warpscout](https://github.com/vernette/warpscout).

## Лицензия

[MIT](LICENSE)
