#!/usr/bin/env python3
import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def test_acl():
    acl_path = os.path.join(ROOT, 'root/usr/share/rpcd/acl.d/luci-app-warpscout.json')
    with open(acl_path, 'r', encoding='utf-8') as f:
        acl = json.load(f)['luci-app-warpscout']

    read_ubus = acl['read']['ubus']['luci.warpscout']
    write_ubus = acl['write']['ubus']['luci.warpscout']
    write_uci = acl['write']['uci']

    assert 'forkop_info' in read_ubus, 'forkop_info must be in read ACL'
    assert 'forkop_preview' in read_ubus, 'forkop_preview must be in read ACL'
    assert 'forkop_apply' in write_ubus, 'forkop_apply must be in write ACL'
    assert 'forkop_apply' not in read_ubus, 'forkop_apply must NOT be in read ACL'
    assert 'forkop' not in write_uci, 'Frontend must not get direct UCI write access to forkop'
    print('PASS test_acl')


def test_ucode_forkop_logic():
    uc_path = os.path.join(ROOT, 'root/usr/share/rpcd/ucode/warpscout.uc')
    with open(uc_path, 'r', encoding='utf-8') as f:
        src = f.read()

    required_tokens = [
        "const FORKOP_BIN = '/usr/bin/forkop'",
        "const FORKOP_SUPPORTED_VERSION = '2.0.0'",
        'show_version',
        'check_forkop_uncommitted',
        'list_forkop_warp_tunnels',
        'parse_awg31_config',
        'validate_forkop_awg31_data',
        'forkop_info:',
        'forkop_preview:',
        'forkop_apply:',
        "lc(trim('' + (t.kind || ''))) != 'warp'",
        'FORKOP_INIT + \' reload 2>&1\'',
    ]
    for tok in required_tokens:
        assert tok in src, f'Missing expected token in warpscout.uc: {tok}'

    # Ensure forkop_apply never modifies auth/profile fields
    apply_block = src.split('forkop_apply:', 1)[1]
    for auth_key in ('warp_profile_id', 'warp_profile_auth_token', 'warp_profile_private_key', 'warp_profile_license_key'):
        assert f"'{auth_key}'" not in apply_block, f'forkop_apply must not touch {auth_key}'

    # Ensure outbound_jsons / endpoint_json are never scanned in list_forkop_warp_tunnels
    list_block = src.split('function list_forkop_warp_tunnels()', 1)[1].split('function split_endpoint_addr_port', 1)[0]
    assert 'outbound_jsons' not in list_block, 'list_forkop_warp_tunnels must skip outbound_jsons'
    assert 'endpoint_json' not in list_block, 'list_forkop_warp_tunnels must skip endpoint_json'
    assert '\\x00' not in src and '\\0]' not in src, 'warpscout.uc must not put NUL bytes inside regex literals'
    assert "conn.call('uci'" not in src, 'warpscout.uc must not call ubus uci from inside rpcd (self-deadlock)'
    print('PASS test_ucode_forkop_logic')


def test_makefile_and_build_script():
    mk_path = os.path.join(ROOT, 'Makefile')
    build_path = os.path.join(ROOT, 'scripts/build-packages.sh')
    with open(mk_path, 'r', encoding='utf-8') as f:
        mk = f.read()
    with open(build_path, 'r', encoding='utf-8') as f:
        bs = f.read()

    assert 'PKG_NAME:=luci-app-warpscout' in mk
    assert 'APP_DEPENDS_IPK=' in bs and 'APP_DEPENDS_APK=' in bs
    assert 'openwrt-sdk-24.10.8' in bs and 'openwrt-sdk-25.12.6' in bs
    print('PASS test_makefile_and_build_script')


def main():
    test_acl()
    test_ucode_forkop_logic()
    test_makefile_and_build_script()
    print('ALL FORKOP INTEGRATION TESTS PASSED')


if __name__ == '__main__':
    main()
