# Установка

## Установка онлайн

```sh
wget -qO- https://raw.githubusercontent.com/platonovap/luci-app-warpscout/main/install.sh | sh
```

### Параметры установщика
- `--version X`: конкретная версия `luci-app-warpscout`
- `--warpscout-version X`: конкретная версия `warpscout`
- `--warpscout-only`: установить или обновить только `/usr/bin/warpscout`
- `--no-ru`: не устанавливать пакет русской локализации
- `--lang en|ru`: язык сообщений установщика
- `--dry-run`: показать действия без изменений
- `-y, --yes`: не задавать вопросов

### Зеркала
При блокировке GitHub можно задать переменные окружения `GITHUB_MIRROR` и `GITHUB_API`.

## Офлайн-установка (`--from-dir`)

1. Скачайте `warpscout_<ver>_linux_<arch>.tar.gz`, `luci-app-warpscout-<openwrt24.ipk|openwrt25.apk>`, `luci-i18n-warpscout-ru-<openwrt24.ipk|openwrt25.apk>` и `SHA256SUMS` в каталог на роутере (например, `/tmp/ws-offline`).
2. Выполните:
   ```sh
   sh install.sh --from-dir /tmp/ws-offline -y
   ```

## Удаление

```sh
wget -qO- https://raw.githubusercontent.com/platonovap/luci-app-warpscout/main/install.sh | sh -s -- --uninstall
```
- `--keep-warpscout`: оставить бинарник `/usr/bin/warpscout`
- `--purge`: также удалить `/etc/config/warpscout`, `/etc/warpscout/` и `/tmp/warpscout/`
