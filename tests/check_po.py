#!/usr/bin/env python3
import glob
import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def extract_strings():
    strings = set()
    for p in glob.glob(os.path.join(ROOT, 'htdocs', '**', '*.js'), recursive=True):
        with open(p, 'r', encoding='utf-8') as f:
            txt = f.read()
        for m in re.finditer(r"_\(\s*'((?:\\.|[^'])*)'\s*\)", txt):
            strings.add(m.group(1).replace("\\'", "'"))
        for m in re.finditer(r'_\(\s*"((?:\\.|[^"])*)"\s*\)', txt):
            strings.add(m.group(1).replace('\\"', '"'))

    menu_path = os.path.join(ROOT, 'root/usr/share/luci/menu.d/luci-app-warpscout.json')
    with open(menu_path, 'r', encoding='utf-8') as f:
        menu = json.load(f)
    for v in menu.values():
        if 'title' in v and v['title'] not in ('WARPSCOUT', 'Warpscout'):
            strings.add(v['title'])

    presets_path = os.path.join(ROOT, 'root/usr/share/warpscout/presets.json')
    with open(presets_path, 'r', encoding='utf-8') as f:
        presets = json.load(f)['presets']
    for p in presets:
        for k in ('name', 'description', 'warning'):
            if k in p and p[k]:
                strings.add(p[k])

    return sorted(strings)


def parse_po(path):
    entries = {}
    with open(path, 'r', encoding='utf-8') as f:
        lines = f.read().splitlines()
    cur_id = None
    cur_str = None
    mode = None
    for line in lines:
        if line.startswith('msgid '):
            if cur_id is not None:
                entries[cur_id] = cur_str or ''
            cur_id = json.loads(line[6:])
            cur_str = ''
            mode = 'id'
        elif line.startswith('msgstr '):
            cur_str = json.loads(line[7:])
            mode = 'str'
        elif line.startswith('"') and mode == 'id':
            cur_id += json.loads(line)
        elif line.startswith('"') and mode == 'str':
            cur_str += json.loads(line)
    if cur_id is not None:
        entries[cur_id] = cur_str or ''
    return entries


def main():
    if '--list' in sys.argv:
        for s in extract_strings():
            print(s)
        return

    po_path = os.path.join(ROOT, 'po/ru/warpscout.po')
    if not os.path.exists(po_path):
        print('Missing po/ru/warpscout.po')
        sys.exit(1)

    entries = parse_po(po_path)
    empty = [k for k, v in entries.items() if k != '' and not v.strip()]
    if empty:
        print(f'Empty msgstr in {po_path}: {len(empty)}')
        for k in empty[:10]:
            print('  -', k)
        sys.exit(1)

    extracted = extract_strings()
    missing = [s for s in extracted if s not in entries]
    if missing:
        print(f'Missing translations in {po_path}: {len(missing)}')
        for k in missing[:20]:
            print('  -', k)
        sys.exit(1)

    print(f'PO check passed: {len(extracted)} strings, 0 missing, 0 empty.')


if __name__ == '__main__':
    main()
