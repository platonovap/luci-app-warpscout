# Безопасность

- **Защита от инъекций**: аргументы проверяются по строгому белому списку и передаются массивом `argv` без `eval` и конкатенации в `sh -c`.
- **Права ACL**: методы чтения (`get_status`, `get_job`, `account_info`, `diagnose` и др.) не возвращают приватные ключи и токены. `get_artifact`, `account_backup`, `account_restore`, `start`, `stop`, `cleanup` требуют права `write`.
- **Права на файлы**: `/etc/warpscout/account.json` и `/etc/config/warpscout` хранятся с правами `0600`; `/etc/warpscout/` и `/tmp/warpscout/jobs/` — с правами `0700`.
- **SOCKS не на loopback**: прослушивание не на `127.0.0.1` требует явного подтверждения и не меняет правила firewall.
