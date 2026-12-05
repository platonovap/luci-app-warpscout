# Cleanup

Open **Services → WARPSCOUT → Cleanup** to inspect item counts, sizes, and file lists per category:

- **Default selected**: Job logs & temp files, job reports, temporary job configs, version check cache (`/tmp/warpscout-latest-version-*`).
- **Default unselected**: CLI reports (`/root/warpscout-report-*`, `/tmp/warpscout-report-*`), saved configs (`/etc/warpscout/configs/`), custom UCI templates, WARP account (`/etc/warpscout/account.json`, requires extra confirmation).

Active job files are never deleted.
