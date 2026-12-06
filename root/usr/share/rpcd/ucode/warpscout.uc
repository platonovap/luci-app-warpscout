'use strict';

import * as fs from 'fs';
import * as uci from 'uci';
import * as ubus from 'ubus';

const APP_VERSION = '0.1.3';
const MIN_WARPSCOUT_VERSION = '0.18.0';
const JOBS_DIR = '/tmp/warpscout/jobs';
const LOCK_FILE = '/tmp/warpscout/lock';
const APP_LOG_PATH = '/tmp/warpscout/app.log';
const APP_LOG_MAX_BYTES = 524288;
const LOG_LEVELS = { off: 0, error: 1, warn: 2, info: 3, debug: 4 };
const CONFIGS_DIR = '/etc/warpscout/configs';
const PRESETS_PATH = '/usr/share/warpscout/presets.json';
const RUNNER_PATH = '/usr/libexec/warpscout/runner.sh';
const STOP_PATH = '/usr/libexec/warpscout/stop.sh';
const CHUNK_LIMIT = 65536;
let job_seq = 0;
const FORKOP_BIN = '/usr/bin/forkop';
const FORKOP_CONFIG = '/etc/config/forkop';
const FORKOP_INIT = '/etc/init.d/forkop';
const FORKOP_UCI_DELTA = '/tmp/.uci/forkop';
const FORKOP_SUPPORTED_VERSION = '2.0.0';
const FORKOP_AMNEZIA_ALL_KEYS = [
	'jc', 'jmin', 'jmax',
	's1', 's2', 's3', 's4',
	'h1', 'h2', 'h3', 'h4',
	'i1', 'i2', 'i3', 'i4', 'i5',
	'header_protection_key',
	'content_padding_addition',
	'rekey_after_time',
	'rekey_timeout',
	'reject_after_time',
	'keepalive_timeout',
	'max_handshake_attempts',
	'random_trailers',
	'disable_cookies'
];
const FORKOP_AMNEZIA_ONE_SIDED_KEYS = [
	'jc', 'jmin', 'jmax',
	'i1', 'i2', 'i3', 'i4', 'i5',
	'content_padding_addition',
	'rekey_after_time',
	'rekey_timeout',
	'reject_after_time',
	'keepalive_timeout',
	'max_handshake_attempts'
];
const FORKOP_SIGNATURE_TAGS = ['b', 'c', 't', 'r', 'rc', 'rd', 'd', 'ds', 'dz'];

function read_json_file(path) {
	let content = fs.readfile(path);
	if (content == null)
		return null;
	try {
		return json(content);
	} catch (e) {
		return null;
	}
}

function write_file_atomic(path, content, mode) {
	let tmp = path + '.tmp.' + sprintf('%d', time());
	if (fs.writefile(tmp, content) == null)
		return false;
	if (mode != null)
		fs.chmod(tmp, mode);
	if (!fs.rename(tmp, path)) {
		fs.unlink(tmp);
		return false;
	}
	return true;
}

function ensure_dir(path, mode) {
	let st = fs.stat(path);
	if (st && st.type == 'directory')
		return true;
	let parts = split(path, '/');
	let cur = '';
	for (let p in parts) {
		if (p == '')
			continue;
		cur += '/' + p;
		let s = fs.stat(cur);
		if (!s) {
			if (!fs.mkdir(cur, mode || 0o755))
				return false;
		}
	}
	return true;
}

function get_uci_settings() {
	let c = uci.cursor();
	let s = c.get_all('warpscout', 'main') || {};
	return {
		binary_path: s.binary_path || '/usr/bin/warpscout',
		account_path: s.account_path || '/etc/warpscout/account.json',
		gomemlimit: s.gomemlimit || '32MiB',
		history_limit: int(s.history_limit || 10),
		log_limit_kb: int(s.log_limit_kb || 2048),
		timeout_register: int(s.timeout_register || 180),
		timeout_scan: int(s.timeout_scan || 900),
		timeout_scan_long: int(s.timeout_scan_long || 3600),
		timeout_find_junk: int(s.timeout_find_junk || 900),
		timeout_find_sni: int(s.timeout_find_sni || 600),
		timeout_socks: int(s.timeout_socks || 1800),
		auto_cleanup_days: int(s.auto_cleanup_days || 7),
		auto_cleanup_count: int(s.auto_cleanup_count || 10),
		log_level: (s.log_level && LOG_LEVELS[s.log_level] != null) ? s.log_level : 'info'
	};
}

function app_log(level, msg) {
	try {
		let cfg = get_uci_settings();
		let cur_lvl = LOG_LEVELS[cfg.log_level] ?? 3;
		let msg_lvl = LOG_LEVELS[level] ?? 3;
		if (cur_lvl <= 0 || msg_lvl > cur_lvl)
			return;
		ensure_dir('/tmp/warpscout', 0o700);
		let st = fs.stat(APP_LOG_PATH);
		if (st && int(st.size || 0) >= APP_LOG_MAX_BYTES) {
			let old = fs.readfile(APP_LOG_PATH) || '';
			let keep = substr(old, int(length(old) / 2));
			fs.writefile(APP_LOG_PATH, keep);
		}
		let f = fs.open(APP_LOG_PATH, 'a');
		if (f) {
			let tm = localtime();
			let ts = sprintf('%04d-%02d-%02d %02d:%02d:%02d',
				tm.year, tm.mon, tm.mday, tm.hour, tm.min, tm.sec);
			f.write(sprintf('[%s] [%s] %s\n', ts, uc(level), '' + msg));
			f.close();
		}
	} catch (e) {}
}

function safe_id(str) {
	return type(str) == 'string' && match(str, /^[A-Za-z0-9._-]+$/) && !match(str, /\.\./);
}

function safe_abs_path(str) {
	return type(str) == 'string' && match(str, /^\/[A-Za-z0-9\/_.-]+$/) && !match(str, /\.\./);
}

function parse_version_tuple(v) {
	if (type(v) != 'string')
		return [0, 0, 0];
	let m = match(v, /([0-9]+)\.([0-9]+)\.([0-9]+)/);
	if (!m)
		return [0, 0, 0];
	return [int(m[1]), int(m[2]), int(m[3])];
}

function version_gte(a, b) {
	let va = parse_version_tuple(a);
	let vb = parse_version_tuple(b);
	for (let i = 0; i < 3; i++) {
		if (va[i] > vb[i]) return true;
		if (va[i] < vb[i]) return false;
	}
	return true;
}

function get_openwrt_release() {
	let content = fs.readfile('/etc/openwrt_release') || '';
	let arch = '';
	let rel = '';
	for (let line in split(content, '\n')) {
		let m1 = match(line, /^DISTRIB_ARCH=['"]?([^'"]+)['"]?/);
		if (m1) arch = m1[1];
		let m2 = match(line, /^DISTRIB_RELEASE=['"]?([^'"]+)['"]?/);
		if (m2) rel = m2[1];
	}
	return { arch: arch, release: rel };
}

function map_asset_arch(distrib_arch) {
	if (distrib_arch == 'x86_64') return 'linux_amd64';
	if (match(distrib_arch, /^aarch64_/)) return 'linux_arm64';
	if (match(distrib_arch, /^mipsel_/)) return 'linux_mipsle';
	if (match(distrib_arch, /^mips_/) && !match(distrib_arch, /^mips64/)) return 'linux_mips';
	return null;
}

function get_pkg_manager() {
	if (fs.stat('/usr/bin/apk') || fs.stat('/sbin/apk'))
		return 'apk';
	return 'opkg';
}

function get_warpscout_version(bin_path) {
	if (!safe_abs_path(bin_path))
		return null;
	let st = fs.stat(bin_path);
	if (!st || st.type != 'file')
		return null;
	let p = fs.popen(bin_path + ' version 2>/dev/null', 'r');
	if (!p)
		return null;
	let out = trim(p.read('all') || '');
	p.close();
	let m = match(out, /([0-9]+\.[0-9]+\.[0-9]+)/);
	return m ? m[1] : (length(out) > 0 ? out : null);
}

function is_pid_warpscout(pid) {
	if (!pid || int(pid) <= 0)
		return false;
	let p = sprintf('%d', int(pid));
	let st = fs.stat('/proc/' + p);
	if (!st)
		return false;
	let cmdline = fs.readfile('/proc/' + p + '/cmdline');
	if (cmdline == null)
		return false;
	return index(cmdline, 'warpscout') >= 0;
}

function reconcile_job(job_id) {
	if (!safe_id(job_id))
		return null;
	let jdir = JOBS_DIR + '/' + job_id;
	let status = read_json_file(jdir + '/status.json');
	let meta = read_json_file(jdir + '/meta.json');
	if (!status || !meta)
		return null;

	if (status.state == 'running' || status.state == 'queued') {
		let pid_str = trim(fs.readfile(jdir + '/pid') || '');
		let alive = length(pid_str) > 0 && is_pid_warpscout(pid_str);
		if (!alive) {
			// Check if runner itself just started
			let age = time() - int(status.started_at || meta.created_at || time());
			if (status.state == 'running' && age > 2) {
				status.state = 'interrupted';
				status.finished_at = time();
				write_file_atomic(jdir + '/status.json', sprintf('%J\n', status), 0o600);
			}
		}
	}
	return { meta: meta, status: status };
}

function get_active_job() {
	let lock_content = fs.readfile(LOCK_FILE);
	if (lock_content == null)
		return null;
	let lines = split(trim(lock_content), '\n');
	let job_id = lines[0] || '';
	if (!safe_id(job_id)) {
		fs.unlink(LOCK_FILE);
		return null;
	}
	let j = reconcile_job(job_id);
	if (!j || (j.status.state != 'running' && j.status.state != 'queued')) {
		fs.unlink(LOCK_FILE);
		return null;
	}
	return { job_id: job_id, meta: j.meta, status: j.status };
}

// --- Validation Engine (mirrors 2.4 & 5.2) ---

function has_control_chars(s) {
	if (type(s) != 'string')
		return true;
	let len = length(s);
	for (let i = 0; i < len; i++) {
		let c = ord(s, i);
		if (c < 32 || c == 127)
			return true;
	}
	return false;
}

function has_newline_or_nul(s) {
	if (type(s) != 'string')
		return true;
	let len = length(s);
	for (let i = 0; i < len; i++) {
		let c = ord(s, i);
		if (c == 0 || c == 10 || c == 13)
			return true;
	}
	return false;
}

function tokenize_command(str) {
	if (type(str) != 'string')
		return { error: 'Command must be a string' };
	if (has_newline_or_nul(str))
		return { error: 'Control characters and newlines are not allowed' };
	let tokens = [];
	let cur = '';
	let in_sq = false;
	let in_dq = false;
	let has_token = false;
	let len = length(str);
	for (let i = 0; i < len; i++) {
		let ch = substr(str, i, 1);
		if (in_sq) {
			if (ch == "'") {
				in_sq = false;
			} else {
				cur += ch;
			}
		} else if (in_dq) {
			if (ch == '"') {
				in_dq = false;
			} else if (ch == '\\' && i + 1 < len) {
				i++;
				cur += substr(str, i, 1);
			} else {
				cur += ch;
			}
		} else {
			if (ch == ' ' || ch == '\t') {
				if (has_token) {
					push(tokens, cur);
					cur = '';
					has_token = false;
				}
			} else if (ch == "'") {
				in_sq = true;
				has_token = true;
			} else if (ch == '"') {
				in_dq = true;
				has_token = true;
			} else if (ch == '\\' && i + 1 < len) {
				i++;
				cur += substr(str, i, 1);
				has_token = true;
			} else {
				cur += ch;
				has_token = true;
			}
		}
	}
	if (in_sq || in_dq)
		return { error: 'Unterminated quote in command' };
	if (has_token)
		push(tokens, cur);
	return { tokens: tokens };
}

function is_valid_ipv4(ip) {
	let m = match(ip, /^([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})$/);
	if (!m) return false;
	for (let i = 1; i <= 4; i++) {
		if (int(m[i]) > 255) return false;
	}
	return true;
}

function is_valid_ipv6(ip) {
	return index(ip, ':') >= 0 && match(ip, /^[0-9a-fA-F:]+$/) != null;
}

function is_valid_ip(ip) {
	return is_valid_ipv4(ip) || is_valid_ipv6(ip);
}

function is_valid_hostname(h) {
	if (type(h) != 'string' || length(h) == 0 || length(h) > 253)
		return false;
	if (substr(h, 0, 1) == '-')
		return false;
	return match(h, /^[A-Za-z0-9._-]+$/) != null && index(h, '..') < 0;
}

function is_valid_host_or_ip(v) {
	return is_valid_ip(v) || is_valid_hostname(v);
}

function is_valid_endpoint(v) {
	if (type(v) != 'string' || length(v) == 0 || substr(v, 0, 1) == '-')
		return false;
	let m6 = match(v, /^\[([0-9a-fA-F:]+)\]:([0-9]{1,5})$/);
	if (m6) {
		let port = int(m6[2]);
		return is_valid_ipv6(m6[1]) && port >= 1 && port <= 65535;
	}
	let m4 = match(v, /^([0-9.]+):([0-9]{1,5})$/);
	if (m4) {
		let port = int(m4[2]);
		return is_valid_ipv4(m4[1]) && port >= 1 && port <= 65535;
	}
	return false;
}

function is_valid_range(v, min_val) {
	let m1 = match(v, /^([0-9]+)$/);
	if (m1) return int(m1[1]) >= (min_val || 1);
	let m2 = match(v, /^([0-9]+)-([0-9]+)$/);
	if (m2) {
		let a = int(m2[1]);
		let b = int(m2[2]);
		return a >= (min_val || 1) && a <= b;
	}
	return false;
}

function validate_args(command, raw_args) {
	let errors = [];
	let warnings = [];
	let add_err = function(field, code, msg) {
		push(errors, { field: field, code: code, message: msg });
	};

	if (!(command in ['scan', 'register', 'find-junk', 'find-sni', 'socks'])) {
		add_err('command', 'INVALID_COMMAND', 'Unsupported command: ' + (command || ''));
		return { valid: false, argv: [], command: '', errors: errors, warnings: warnings };
	}

	let tokens = [];
	if (type(raw_args) == 'string') {
		let tok = tokenize_command(raw_args);
		if (tok.error) {
			add_err('args', 'SYNTAX_ERROR', tok.error);
			return { valid: false, argv: [], command: '', errors: errors, warnings: warnings };
		}
		tokens = tok.tokens;
	} else if (type(raw_args) == 'array') {
		tokens = raw_args;
	} else if (raw_args != null) {
		add_err('args', 'INVALID_TYPE', 'Arguments must be array or string');
		return { valid: false, argv: [], command: '', errors: errors, warnings: warnings };
	}

	// If user accidentally included the subcommand as first token
	if (length(tokens) > 0 && tokens[0] == command) {
		shift(tokens);
	}

	// Flag definitions per command
	// type: 'bool' | 'int' | 'str'
	const net_flags = {
		't': 'int', 'timeout': 'int',
		'6': 'bool', 'ipv6': 'bool',
		'target': 'str',
		'I': 'str', 'interface': 'str'
	};
	const awg_flags = {
		'gen-junk': 'bool',
		'gen-i1': 'str',
		'i1-sni': 'str',
		'jc': 'int',
		'jmin': 'int',
		'jmax': 'int',
		'i1': 'str'
	};
	const awg31_flags = {
		'padding': 'str',
		'rekey-after': 'str',
		'rekey-timeout': 'str',
		'reject-after': 'str',
		'keepalive-timeout': 'str',
		'max-handshakes': 'str',
		'disable-cookies': 'bool',
		'random-trailers': 'bool'
	};
	const masque_flags = {
		'masque-sni': 'str',
		'masque-attempts': 'int'
	};
	const wi_flags = {
		'through': 'str',
		'inner-proto': 'str'
	};

	const forbidden_flags = {
		'a': true, 'account': true,
		'o': true, 'output': true,
		'conf': true,
		'json': true,
		'stream-json': true,
		'best': true,
		'no-report': true,
		'plain': true
	};

	let allowed = {};
	for (let k, v in net_flags) allowed[k] = v;

	if (command == 'scan') {
		let scan_only = {
			'jt': 'int', 'tunnel-jobs': 'int',
			'n': 'int', 'sample': 'int',
			'f': 'bool', 'full': 'bool',
			'P': 'bool', 'tun-ping': 'bool',
			'ping-target': 'str',
			'tun-ping-count': 'int',
			'speed': 'bool',
			'port': 'int',
			'sweep-ports': 'str',
			'p': 'str', 'proto': 'str',
			'conf-type': 'str',
			'table-off': 'bool',
			'mtu': 'int',
			'dns': 'str',
			'no-dns': 'bool',
			'node': 'str',
			'country': 'str',
			'exclude-node': 'str',
			'exclude-country': 'str',
			'best-by': 'str',
			'emoji': 'bool'
		};
		for (let k, v in scan_only) allowed[k] = v;
		for (let k, v in awg_flags) allowed[k] = v;
		for (let k, v in awg31_flags) allowed[k] = v;
		for (let k, v in masque_flags) allowed[k] = v;
		for (let k, v in wi_flags) allowed[k] = v;
	} else if (command == 'register') {
		allowed['x'] = 'str'; allowed['proxy'] = 'str';
		allowed['relay'] = 'str';
		allowed['fresh'] = 'bool';
		for (let k, v in awg_flags) allowed[k] = v;
	} else if (command == 'find-junk') {
		allowed['i1'] = 'str';
		allowed['gen-i1'] = 'str';
		allowed['i1-sni'] = 'str';
		allowed['jt'] = 'int'; allowed['tunnel-jobs'] = 'int';
		allowed['n'] = 'int'; allowed['sample'] = 'int';
		allowed['threshold'] = 'int';
	} else if (command == 'find-sni') {
		allowed['p'] = 'str'; allowed['proto'] = 'str';
		allowed['jt'] = 'int'; allowed['tunnel-jobs'] = 'int';
		allowed['threshold'] = 'int';
		allowed['masque-attempts'] = 'int';
	} else if (command == 'socks') {
		delete allowed['6']; delete allowed['ipv6']; delete allowed['target'];
		allowed['e'] = 'str'; allowed['endpoint'] = 'str';
		allowed['P'] = 'int'; allowed['port'] = 'int';
		allowed['l'] = 'str'; allowed['listen'] = 'str';
		allowed['p'] = 'str'; allowed['proto'] = 'str';
		for (let k, v in awg_flags) allowed[k] = v;
		for (let k, v in awg31_flags) allowed[k] = v;
		for (let k, v in masque_flags) allowed[k] = v;
		for (let k, v in wi_flags) allowed[k] = v;
	}

	let parsed = {};
	let clean_argv = [];

	for (let i = 0; i < length(tokens); i++) {
		let t = tokens[i];
		if (has_control_chars(t)) {
			add_err('args', 'CONTROL_CHAR', 'Control characters are forbidden in arguments');
			continue;
		}
		if (substr(t, 0, 1) != '-') {
			add_err('args', 'UNEXPECTED_ARG', 'Unexpected positional argument: ' + t);
			continue;
		}
		let raw_flag = substr(t, 0, 2) == '--' ? substr(t, 2) : substr(t, 1);
		let eq_idx = index(raw_flag, '=');
		let fname = eq_idx >= 0 ? substr(raw_flag, 0, eq_idx) : raw_flag;
		let inline_val = eq_idx >= 0 ? substr(raw_flag, eq_idx + 1) : null;

		if (forbidden_flags[fname]) {
			add_err(fname, 'FORBIDDEN_FLAG', 'Flag -' + fname + ' is managed by the backend and cannot be set by user');
			continue;
		}
		let ftype = allowed[fname];
		if (!ftype) {
			add_err(fname, 'UNKNOWN_FLAG', 'Flag -' + fname + ' is not allowed for ' + command);
			continue;
		}

		if (ftype == 'bool') {
			let bval = true;
			if (inline_val != null) {
				if (inline_val == 'true' || inline_val == '1') bval = true;
				else if (inline_val == 'false' || inline_val == '0') bval = false;
				else {
					add_err(fname, 'INVALID_BOOL', 'Invalid boolean value for -' + fname);
					continue;
				}
			}
			parsed[fname] = bval;
			if (fname == 'random-trailers' && !bval)
				push(clean_argv, '-random-trailers=false');
			else if (bval)
				push(clean_argv, '-' + fname);
		} else {
			let val = inline_val;
			if (val == null) {
				if (i + 1 >= length(tokens)) {
					add_err(fname, 'MISSING_VALUE', 'Flag -' + fname + ' requires a value');
					continue;
				}
				val = tokens[++i];
			}
			if (has_control_chars(val)) {
				add_err(fname, 'CONTROL_CHAR', 'Control characters are forbidden');
				continue;
			}
			if (substr(val, 0, 1) == '-') {
				add_err(fname, 'VALUE_STARTS_WITH_DASH', 'Value for -' + fname + ' cannot start with "-"');
				continue;
			}
			if (ftype == 'int') {
				if (!match(val, /^[0-9]+$/)) {
					add_err(fname, 'INVALID_INT', 'Flag -' + fname + ' requires a non-negative integer');
					continue;
				}
				parsed[fname] = int(val);
			} else {
				parsed[fname] = val;
			}
			push(clean_argv, '-' + fname);
			push(clean_argv, val);
		}
	}

	// Normalize aliases
	let proto = parsed.p || parsed.proto || (command == 'find-sni' ? 'masque' : 'wg');
	let inner_proto = parsed['inner-proto'] || 'wg';
	let is_masque = (proto == 'masque' || proto == 'masque-h2');
	let is_awg = (proto == 'awg' || proto == 'awg31');
	let is_awg31 = (proto == 'awg31' || inner_proto == 'awg31');

	// Protocol value check
	if (command == 'find-sni') {
		if (!(proto in ['masque', 'masque-h2']))
			add_err('p', 'INVALID_PROTO', 'find-sni supports only masque or masque-h2');
	} else if (command == 'scan' || command == 'socks') {
		if (!(proto in ['wg', 'awg', 'awg31', 'masque', 'masque-h2']))
			add_err('p', 'INVALID_PROTO', 'Invalid protocol: ' + proto);
	}

	// 2.4 Matrix rules
	if (is_masque) {
		for (let nf in ['node', 'country', 'exclude-node', 'exclude-country']) {
			if (parsed[nf] != null)
				add_err(nf, 'MASQUE_NO_FILTER', '-' + nf + ' is not supported with ' + proto);
		}
		if (parsed['sweep-ports'] != null)
			add_err('sweep-ports', 'MASQUE_NO_SWEEP', '-sweep-ports is not allowed with ' + proto);
		if (parsed.through != null)
			add_err('through', 'MASQUE_NO_THROUGH', '-through is not allowed with ' + proto);
	}

	if (parsed['sweep-ports'] != null) {
		if (!(parsed['sweep-ports'] in ['open', 'all']))
			add_err('sweep-ports', 'INVALID_SWEEP', '-sweep-ports must be open or all');
		if (parsed.port != null)
			add_err('sweep-ports', 'SWEEP_WITH_PORT', '-sweep-ports cannot be used together with -port');
	}

	if (command == 'scan' || command == 'socks') {
		if (!is_awg) {
			if (parsed['gen-junk'])
				add_err('gen-junk', 'AWG_ONLY', '-gen-junk is only valid for awg/awg31');
			if (parsed['gen-i1'] != null)
				add_err('gen-i1', 'AWG_ONLY', '-gen-i1 is only valid for awg/awg31');
			for (let af in ['jc', 'jmin', 'jmax', 'i1']) {
				if (parsed[af] != null)
					add_err(af, 'AWG_ONLY', '-' + af + ' is only valid for awg/awg31');
			}
		}
	}

	if (parsed['i1-sni'] != null) {
		if (parsed['gen-i1'] == null)
			add_err('i1-sni', 'REQUIRES_GEN_I1', '-i1-sni requires -gen-i1');
		if (!is_valid_hostname(parsed['i1-sni']))
			add_err('i1-sni', 'INVALID_HOST', '-i1-sni must be a valid hostname');
	}
	if (parsed['gen-i1'] != null) {
		if (!(parsed['gen-i1'] in ['quic', 'dns', 'sip', 'stun', 'random']))
			add_err('gen-i1', 'INVALID_GEN_I1', '-gen-i1 must be quic, dns, sip, stun, or random');
		if (parsed.i1 != null)
			add_err('gen-i1', 'MUTEX_I1', '-gen-i1 and -i1 cannot be used together');
	}

	if (parsed.jc != null && (parsed.jc < 1 || parsed.jc > 128))
		add_err('jc', 'RANGE_JC', '-jc must be between 1 and 128');
	if (parsed.jmin != null && parsed.jmin > 1280)
		add_err('jmin', 'RANGE_JMIN', '-jmin must be <= 1280');
	if (parsed.jmax != null && parsed.jmax > 1280)
		add_err('jmax', 'RANGE_JMAX', '-jmax must be <= 1280');
	if (parsed.jmin != null && parsed.jmax != null && parsed.jmin > parsed.jmax)
		add_err('jmin', 'JMIN_GT_JMAX', '-jmin must be <= -jmax');

	// AWG 3.1
	for (let f31 in keys(awg31_flags)) {
		if (parsed[f31] != null) {
			if (!is_awg31)
				add_err(f31, 'AWG31_ONLY', '-' + f31 + ' is only valid for awg31');
			if (awg31_flags[f31] == 'str' && !is_valid_range(parsed[f31], 1))
				add_err(f31, 'INVALID_RANGE', '-' + f31 + ' must be N (>=1) or MIN-MAX');
		}
	}

	// Tun ping
	let has_tun_ping = parsed.P || parsed['tun-ping'] || (parsed['tun-ping-count'] != null);
	if (parsed['tun-ping-count'] != null && parsed['tun-ping-count'] < 5)
		add_err('tun-ping-count', 'MIN_TUN_PING_COUNT', '-tun-ping-count must be >= 5');
	if (parsed['ping-target'] != null) {
		if (!has_tun_ping)
			add_err('ping-target', 'REQUIRES_TUN_PING', '-ping-target requires -P (-tun-ping)');
		if (!is_valid_host_or_ip(parsed['ping-target']) || index(parsed['ping-target'], ':') >= 0 && !is_valid_ipv6(parsed['ping-target']))
			add_err('ping-target', 'INVALID_PING_TARGET', '-ping-target must be an IP or hostname without port/URL');
	}

	// Ports & MTU
	if (parsed.port != null && (parsed.port < 0 || parsed.port > 65535))
		add_err('port', 'RANGE_PORT', '-port must be 0..65535');
	if (command == 'socks' && parsed.P != null && (parsed.P < 1 || parsed.P > 65535))
		add_err('P', 'RANGE_PORT', '-P (port) must be 1..65535');
	if (parsed.mtu != null && (parsed.mtu < 576 || parsed.mtu > 1500))
		add_err('mtu', 'RANGE_MTU', '-mtu must be 576..1500');

	// Config output
	let conf_type = parsed['conf-type'] || 'native';
	if (!(conf_type in ['native', 'mihomo', 'mihomo-json']))
		add_err('conf-type', 'INVALID_CONF_TYPE', '-conf-type must be native, mihomo, or mihomo-json');
	if (parsed['table-off'] && (conf_type == 'mihomo' || conf_type == 'mihomo-json'))
		add_err('table-off', 'TABLE_OFF_MIHOMO', '-table-off is incompatible with ' + conf_type);
	if (parsed.dns != null && parsed['no-dns'])
		add_err('dns', 'DNS_MUTEX', '-dns and -no-dns cannot be used together');
	if (parsed.dns != null) {
		let dns_list = split(parsed.dns, ',');
		for (let d in dns_list) {
			if (!is_valid_ip(trim(d)))
				add_err('dns', 'INVALID_DNS_IP', '-dns must contain valid IP addresses only');
		}
	}

	// WARP-in-WARP
	if (parsed['inner-proto'] != null) {
		if (parsed.through == null)
			add_err('inner-proto', 'REQUIRES_THROUGH', '-inner-proto requires -through');
		if (!(inner_proto in ['wg', 'awg', 'awg31']))
			add_err('inner-proto', 'INVALID_INNER_PROTO', '-inner-proto must be wg, awg, or awg31');
	}
	if (parsed.through != null) {
		if (!is_valid_endpoint(parsed.through) && !is_valid_ip(parsed.through))
			add_err('through', 'INVALID_THROUGH', '-through must be IP or ip:port');
	}

	// Target validation (IPv4 CIDR >= /20, no mixing v4 and v6)
	if (parsed.target != null) {
		let items = split(parsed.target, ',');
		let has_v4 = false;
		let has_v6 = false;
		for (let item in items) {
			let s = trim(item);
			let parts = split(s, '/');
			let addr = parts[0];
			if (is_valid_ipv4(addr)) {
				has_v4 = true;
				if (length(parts) == 2) {
					if (!match(parts[1], /^[0-9]+$/) || int(parts[1]) < 20 || int(parts[1]) > 32)
						add_err('target', 'CIDR_TOO_WIDE', 'IPv4 CIDR in -target must be /20../32: ' + s);
				} else if (length(parts) > 2) {
					add_err('target', 'INVALID_TARGET', 'Invalid target: ' + s);
				}
			} else if (is_valid_ipv6(addr)) {
				has_v6 = true;
				if (length(parts) == 2 && (!match(parts[1], /^[0-9]+$/) || int(parts[1]) > 128))
					add_err('target', 'INVALID_TARGET', 'Invalid IPv6 CIDR: ' + s);
			} else {
				add_err('target', 'INVALID_TARGET', 'Invalid IP/CIDR in -target: ' + s);
			}
		}
		if (has_v4 && has_v6)
			add_err('target', 'MIXED_IP_FAMILY', 'Cannot mix IPv4 and IPv6 in -target');
	}

	// Other numeric bounds
	if (parsed.threshold != null && (parsed.threshold < 1 || parsed.threshold > 100))
		add_err('threshold', 'RANGE_THRESHOLD', '-threshold must be 1..100');
	if (parsed['masque-attempts'] != null && parsed['masque-attempts'] < 1)
		add_err('masque-attempts', 'MIN_ATTEMPTS', '-masque-attempts must be >= 1');
	if ((parsed.n != null && parsed.n < 1) || (parsed.sample != null && parsed.sample < 1))
		add_err('n', 'MIN_SAMPLE', '-n (-sample) must be >= 1');
	if ((parsed.jt != null && parsed.jt < 1) || (parsed['tunnel-jobs'] != null && parsed['tunnel-jobs'] < 1))
		add_err('jt', 'MIN_JT', '-jt must be >= 1');
	if ((parsed.t != null && parsed.t < 1) || (parsed.timeout != null && parsed.timeout < 1))
		add_err('t', 'MIN_TIMEOUT', '-t (-timeout) must be >= 1');
	if (parsed['best-by'] != null && !(parsed['best-by'] in ['ping', 'speed']))
		add_err('best-by', 'INVALID_BEST_BY', '-best-by must be ping or speed');
	if (parsed['masque-sni'] != null && !is_valid_hostname(parsed['masque-sni']))
		add_err('masque-sni', 'INVALID_SNI', '-masque-sni must be a valid hostname');

	let iface = parsed.I || parsed['interface'];
	if (iface != null && (!match(iface, /^[A-Za-z0-9_.-]+$/) || length(iface) > 15))
		add_err('I', 'INVALID_IFACE', 'Invalid interface name');

	if (command == 'socks') {
		let ep = parsed.e || parsed.endpoint;
		if (ep != null && !is_valid_endpoint(ep))
			add_err('e', 'INVALID_ENDPOINT', '-e (-endpoint) must be ip:port');
		let listen = parsed.l || parsed.listen;
		if (listen != null && !is_valid_ip(listen))
			add_err('l', 'INVALID_LISTEN', '-l (-listen) must be a valid IP address');
	}

	if (command == 'register') {
		let px = parsed.x || parsed.proxy;
		if (px != null && !match(px, /^(https?|socks5h?):\/\/[^ \t\r\n]+$/))
			add_err('x', 'INVALID_PROXY', '-x (-proxy) must be http(s):// or socks5(h):// URL');
		if (parsed.relay != null && parsed.relay != 'none' && !match(parsed.relay, /^https?:\/\/[^ \t\r\n]+$/))
			add_err('relay', 'INVALID_RELAY', '-relay must be http(s):// URL or "none"');
	}

	let cmd_preview = 'warpscout ' + command;
	for (let a in clean_argv) {
		if (index(a, ' ') >= 0 || index(a, '<') >= 0 || index(a, '>') >= 0)
			cmd_preview += " '" + replace(a, "'", "'\\''") + "'";
		else
			cmd_preview += ' ' + a;
	}

	return {
		valid: length(errors) == 0,
		command: cmd_preview,
		argv: clean_argv,
		proto: proto,
		conf_type: conf_type,
		is_long: (parsed.f || parsed.full || parsed.speed || parsed.through != null) ? true : false,
		errors: errors,
		warnings: warnings
	};
}

function match_error_hints(stderr_text, exit_code) {
	let hints = [];
	if (type(stderr_text) != 'string') stderr_text = '';
	let checks = [
		['no WARP account at', 'no_account', 'WARP account not found. Register an account first.'],
		['holds no MASQUE device', 'no_masque', 'Current account has no MASQUE device. Re-register account.'],
		['registration failed', 'reg_failed', 'Registration failed. Try specifying -proxy or -relay, and check network & system time.'],
		['no reachable WARP port', 'no_port', 'No reachable WARP port. Try awg protocol, check WAN interface and firewall.'],
		['no working endpoints found', 'no_working', 'No working endpoints found. Try -gen-i1 quic, then find-junk.'],
		['every endpoint was excluded by', 'excluded', 'All endpoints were excluded by filters. Relax your filters.'],
		['no endpoint landed on', 'excluded', 'No endpoint matched your node/country filter. Relax your filters.'],
		['every matching endpoint was torn down mid-stream', 'torn_down', 'All matching endpoints were torn down mid-stream. Try changing -gen-i1.'],
		['no MASQUE endpoint passed data', 'masque_fail', 'No MASQUE endpoint passed data. Try find-sni, masque-h2, or awg.'],
		['no routable IPv6 address', 'no_ipv6', 'No routable IPv6 address. Check WAN IPv6 or disable -6.'],
		['no routable IPv4 address', 'no_ipv4', 'No routable IPv4 address. Check WAN connection.'],
		['exec format error', 'exec_format', 'Binary architecture mismatch (exec format error). Reinstall warpscout.']
	];
	for (let c in checks) {
		if (index(stderr_text, c[0]) >= 0)
			push(hints, { code: c[1], message: c[2] });
	}
	if (exit_code == 137)
		push(hints, { code: 'oom', message: 'Process killed (137, likely OOM). Reduce -jt, disable -f, or adjust GOMEMLIMIT.' });
	else if (exit_code == 2)
		push(hints, { code: 'bad_flags', message: 'Invalid CLI flags reported by warpscout (exit code 2).' });
	return hints;
}

function get_df_kb(path) {
	let p = fs.popen('df -k ' + path + ' 2>/dev/null | tail -n 1', 'r');
	if (!p) return null;
	let line = trim(p.read('all') || '');
	p.close();
	let cols = split(line, /\s+/);
	if (length(cols) >= 4 && match(cols[3], /^[0-9]+$/))
		return int(cols[3]);
	return null;
}

function get_mem_info() {
	let content = fs.readfile('/proc/meminfo') || '';
	let total = 0;
	let avail = 0;
	for (let line in split(content, '\n')) {
		let m1 = match(line, /^MemTotal:[ \t]+([0-9]+)/);
		if (m1) total = int(m1[1]);
		let m2 = match(line, /^MemAvailable:[ \t]+([0-9]+)/);
		if (m2) avail = int(m2[1]);
		let m3 = match(line, /^MemFree:[ \t]+([0-9]+)/);
		if (m3 && avail == 0) avail = int(m3[1]);
	}
	return { total_kb: total, available_kb: avail };
}

function get_conf_filename(proto, conf_type) {
	if (conf_type == 'mihomo') return 'best.yaml';
	if (conf_type == 'mihomo-json') return 'best.json';
	if (proto == 'masque' || proto == 'masque-h2') return 'config.json';
	return 'best.conf';
}

function list_dir_safe(dir) {
	let entries = fs.lsdir(dir);
	if (!entries) return [];
	let res = [];
	for (let e in entries) {
		if (e != '.' && e != '..')
			push(res, e);
	}
	return res;
}

function dir_stats(dir, filter_fn) {
	let files = list_dir_safe(dir);
	let count = 0;
	let bytes = 0;
	let items = [];
	for (let f in files) {
		let full = dir + '/' + f;
		let st = fs.stat(full);
		if (!st) continue;
		if (filter_fn && !filter_fn(f, st)) continue;
		count++;
		bytes += int(st.size || 0);
		push(items, full);
	}
	return { count: count, bytes: bytes, items: items };
}

// --- Forkop 2.0.0 Integration ---

function is_file_exec(path) {
	let st = fs.stat(path);
	if (!st || st.type != 'file')
		return false;
	return (int(st.mode || 0) & 73) != 0;
}

function is_file_readable(path) {
	let f = fs.open(path, 'r');
	if (!f)
		return false;
	f.close();
	return true;
}

function is_file_writable(path) {
	let f = fs.open(path, 'r+');
	if (!f)
		return false;
	f.close();
	return true;
}

function get_forkop_version() {
	let st = fs.stat(FORKOP_BIN);
	let installed = st != null && st.type == 'file';
	let executable = installed && is_file_exec(FORKOP_BIN);
	if (!executable) {
		return {
			installed: installed,
			executable: executable,
			version: null,
			supported: false
		};
	}
	let p = fs.popen(FORKOP_BIN + ' show_version </dev/null 2>/dev/null', 'r');
	if (!p) {
		return {
			installed: true,
			executable: true,
			version: null,
			supported: false
		};
	}
	let out = trim(p.read('all') || '');
	p.close();
	let m = match(out, /([0-9]+\.[0-9]+\.[0-9]+)/);
	let ver = m ? m[1] : (length(out) > 0 ? out : null);
	return {
		installed: true,
		executable: true,
		version: ver,
		supported: ver == FORKOP_SUPPORTED_VERSION
	};
}

function get_forkop_permissions() {
	let cfg_st = fs.stat(FORKOP_CONFIG);
	let cfg_exists = cfg_st != null && cfg_st.type == 'file';
	return {
		bin_exec: is_file_exec(FORKOP_BIN),
		config_exists: cfg_exists,
		config_read: cfg_exists && is_file_readable(FORKOP_CONFIG),
		config_write: cfg_exists && is_file_writable(FORKOP_CONFIG),
		init_exec: is_file_exec(FORKOP_INIT)
	};
}

function check_forkop_uncommitted(ubus_rpc_session) {
	let sources = [];
	let dst = fs.stat(FORKOP_UCI_DELTA);
	if (dst && int(dst.size || 0) > 0)
		push(sources, 'uci_delta_file');

	try {
		let c = uci.cursor();
		let ch = c.changes('forkop');
		if (ch && ((type(ch) == 'object' && length(keys(ch)) > 0) || (type(ch) == 'array' && length(ch) > 0)))
			push(sources, 'uci_cursor');
	} catch (e) {}

	// Check rpcd per-session UCI delta files directly on disk (never call ubus 'uci' from inside rpcd: single-threaded deadlock!)
	if (type(ubus_rpc_session) == 'string' && length(ubus_rpc_session) > 0 && match(ubus_rpc_session, /^[A-Za-z0-9]+$/)) {
		for (let p in ['/var/run/rpcd-uci-' + ubus_rpc_session + '/forkop', '/tmp/run/rpcd-uci-' + ubus_rpc_session + '/forkop']) {
			let sst = fs.stat(p);
			if (sst && int(sst.size || 0) > 0) {
				push(sources, 'luci_session');
				break;
			}
		}
	}

	return {
		has_changes: length(sources) > 0,
		sources: sources
	};
}

// Programmatically locate Cloudflare WARP tunnels inside configured sections only.
// Intentionally skips manual JSON outbounds (outbound_jsons / kind == 'json') for speed.
function list_forkop_warp_tunnels() {
	let c = uci.cursor();
	c.load('forkop');

	let sections_map = {};
	c.foreach('forkop', 'section', function(s) {
		let sid = s['.name'];
		if (!sid) return;
		let lbl = trim('' + (s.label || ''));
		sections_map[sid] = {
			id: sid,
			label: length(lbl) > 0 ? lbl : sid,
			enabled: (s.enabled == null || s.enabled != '0'),
			action: '' + (s.action || '')
		};
	});

	let tunnels = [];
	c.foreach('forkop', 'tunnel', function(t) {
		if (lc(trim('' + (t.kind || ''))) != 'warp')
			return;
		let sec_id = trim('' + (t.section || ''));
		let sec = sections_map[sec_id];
		if (!sec)
			return;

		let tid = t['.name'];
		let tname = trim('' + (t.name || ''));
		let active_amnezia = {};
		let extra_keys = [];
		for (let k in FORKOP_AMNEZIA_ALL_KEYS) {
			let v = t['amnezia_' + k];
			if (v != null && length(trim('' + v)) > 0) {
				if (k in FORKOP_AMNEZIA_ONE_SIDED_KEYS)
					active_amnezia[k] = trim('' + v);
				else
					push(extra_keys, 'amnezia_' + k);
			}
		}

		push(tunnels, {
			id: tid,
			name: length(tname) > 0 ? tname : tid,
			section_id: sec_id,
			section_label: sec.label,
			section_enabled: sec.enabled,
			warp_address: trim('' + (t.warp_address || '')),
			warp_port: trim('' + (t.warp_port || '')),
			warp_keepalive: trim('' + (t.warp_keepalive || '')),
			has_profile: (length(trim('' + (t.warp_profile_id || ''))) > 0 &&
				length(trim('' + (t.warp_profile_auth_token || ''))) > 0 &&
				length(trim('' + (t.warp_profile_private_key || ''))) > 0),
			amnezia: active_amnezia,
			extra_amnezia_keys: extra_keys
		});
	});

	sort(tunnels, function(a, b) {
		if (a.section_label != b.section_label)
			return a.section_label < b.section_label ? -1 : 1;
		return a.name < b.name ? -1 : (a.name > b.name ? 1 : 0);
	});
	return tunnels;
}

function split_endpoint_addr_port(ep) {
	if (type(ep) != 'string')
		return null;
	let s = trim(ep);
	let m6 = match(s, /^\[([0-9a-fA-F:]+)\]:([0-9]{1,5})$/);
	if (m6) {
		let p = int(m6[2]);
		if (is_valid_ipv6(m6[1]) && p >= 1 && p <= 65535)
			return { address: m6[1], port: p };
		return null;
	}
	let colon = rindex(s, ':');
	if (colon <= 0)
		return null;
	let host = substr(s, 0, colon);
	let port_str = substr(s, colon + 1);
	if (!match(port_str, /^[0-9]{1,5}$/))
		return null;
	let port = int(port_str);
	if (port < 1 || port > 65535)
		return null;
	if (!is_valid_ipv4(host) && !is_valid_hostname(host))
		return null;
	return { address: host, port: port };
}

function is_valid_forkop_signature(val) {
	let rest = trim('' + val);
	let tags = 0;
	while (true) {
		let st = index(rest, '<');
		if (st < 0)
			break;
		rest = substr(rest, st + 1);
		let en = index(rest, '>');
		if (en < 0)
			return false;
		let body = trim(substr(rest, 0, en));
		let parts = split(body, /[ \t]+/);
		if (!(parts[0] in FORKOP_SIGNATURE_TAGS))
			return false;
		tags++;
		rest = substr(rest, en + 1);
	}
	return tags > 0;
}

function is_job_awg31(meta) {
	if (!meta)
		return false;
	if (meta.proto == 'awg31')
		return true;
	let cmd = '' + (meta.command || '');
	if (match(cmd, /(^|[ \t])-(p|proto)[ \t=]+awg31([ \t]|$)/))
		return true;
	let argv = meta.argv || [];
	for (let i = 0; i < length(argv) - 1; i++) {
		if ((argv[i] == '-p' || argv[i] == '-proto' || argv[i] == '--proto') && argv[i + 1] == 'awg31')
			return true;
	}
	return false;
}

function strip_yaml_quotes(val) {
	let s = trim('' + val);
	if (length(s) >= 2) {
		let f = substr(s, 0, 1);
		let l = substr(s, length(s) - 1, 1);
		if ((f == '"' && l == '"') || (f == "'" && l == "'"))
			return substr(s, 1, length(s) - 2);
	}
	return s;
}

function parse_awg31_config(content, conf_type) {
	let res = {
		address: '',
		port: 0,
		keepalive: '',
		amnezia: {}
	};

	if (conf_type == 'mihomo-json') {
		let arr = null;
		try {
			arr = json(content);
		} catch (e) {
			return { ok: false, error: 'Failed to parse JSON config' };
		}
		if (type(arr) == 'array') {
			if (length(arr) == 0)
				return { ok: false, error: 'Empty JSON proxy list' };
			arr = arr[length(arr) - 1];
		}
		if (type(arr) != 'object')
			return { ok: false, error: 'Invalid mihomo JSON config object' };

		let peer = (type(arr.peers) == 'array' && length(arr.peers) > 0) ? arr.peers[0] : arr;
		if (peer.server) res.address = trim('' + peer.server);
		if (peer.port != null) res.port = int(peer.port);
		if (peer['persistent-keepalive'] != null) res.keepalive = '' + peer['persistent-keepalive'];

		let awg = arr['amnezia-wg-option'] || {};
		let jmap = {
			'jc': 'jc',
			'jmin': 'jmin',
			'jmax': 'jmax',
			'i1': 'i1',
			'content-padding-addition': 'content_padding_addition',
			'rekey-after-time': 'rekey_after_time',
			'rekey-timeout': 'rekey_timeout',
			'reject-after-time': 'reject_after_time',
			'keepalive-timeout': 'keepalive_timeout',
			'max-handshake-attempts': 'max_handshake_attempts'
		};
		for (let mk, fk in jmap) {
			if (awg[mk] != null && length(trim('' + awg[mk])) > 0) {
				let v = trim('' + awg[mk]);
				if (fk == 'i1' && lc(v) == 'none') continue;
				res.amnezia[fk] = v;
			}
		}
	} else if (conf_type == 'mihomo') {
		let in_awg = false;
		let awg_indent = -1;
		let ymap = {
			'jc': 'jc',
			'jmin': 'jmin',
			'jmax': 'jmax',
			'i1': 'i1',
			'content-padding-addition': 'content_padding_addition',
			'rekey-after-time': 'rekey_after_time',
			'rekey-timeout': 'rekey_timeout',
			'reject-after-time': 'reject_after_time',
			'keepalive-timeout': 'keepalive_timeout',
			'max-handshake-attempts': 'max_handshake_attempts'
		};
		for (let raw_line in split(content, '\n')) {
			let line = replace(raw_line, /\r$/, '');
			if (match(line, /^[ \t]*$/) || match(line, /^[ \t]*#/))
				continue;
			let m_indent = match(line, /^([ ]*)(.*)$/);
			let indent = length(m_indent[1]);
			let trimmed = trim(m_indent[2]);
			if (in_awg && indent <= awg_indent)
				in_awg = false;
			if (match(trimmed, /^amnezia-wg-option:[ \t]*$/)) {
				in_awg = true;
				awg_indent = indent;
				continue;
			}
			let kv = match(trimmed, /^([A-Za-z0-9_-]+):[ \t]*(.*)$/);
			if (!kv)
				continue;
			let k = kv[1];
			let v = strip_yaml_quotes(kv[2]);
			if (in_awg) {
				let fk = ymap[k];
				if (fk && length(v) > 0) {
					if (fk == 'i1' && lc(v) == 'none') continue;
					res.amnezia[fk] = v;
				}
			} else {
				if (k == 'server' && length(v) > 0) res.address = v;
				else if (k == 'port' && match(v, /^[0-9]+$/)) res.port = int(v);
				else if (k == 'persistent-keepalive' && length(v) > 0) res.keepalive = v;
			}
		}
	} else {
		// Native WireGuard/AmneziaWG .conf
		let src = content;
		let inner_pos = index(src, '# --- inner:');
		if (inner_pos >= 0)
			src = substr(src, inner_pos);

		let section = '';
		let imap = {
			'jc': 'jc',
			'jmin': 'jmin',
			'jmax': 'jmax',
			'i1': 'i1',
			'contentpaddingaddition': 'content_padding_addition',
			'rekeyaftertime': 'rekey_after_time',
			'rekeytimeout': 'rekey_timeout',
			'rejectaftertime': 'reject_after_time',
			'keepalivetimeout': 'keepalive_timeout',
			'maxhandshakeattempts': 'max_handshake_attempts'
		};
		for (let raw_line in split(src, '\n')) {
			let line = trim(replace(raw_line, /\r$/, ''));
			if (length(line) == 0 || substr(line, 0, 1) == '#')
				continue;
			if (substr(line, 0, 1) == '[' && substr(line, length(line) - 1, 1) == ']') {
				section = lc(substr(line, 1, length(line) - 2));
				continue;
			}
			let eq = index(line, '=');
			if (eq <= 0)
				continue;
			let k = lc(trim(substr(line, 0, eq)));
			let v = trim(substr(line, eq + 1));
			if (section == 'interface') {
				let fk = imap[k];
				if (fk && length(v) > 0) {
					if (fk == 'i1' && lc(v) == 'none') continue;
					res.amnezia[fk] = v;
				}
			} else if (section == 'peer') {
				if (k == 'endpoint') {
					let ep = split_endpoint_addr_port(v);
					if (ep) {
						res.address = ep.address;
						res.port = ep.port;
					}
				} else if (k == 'persistentkeepalive' && length(v) > 0) {
					res.keepalive = v;
				}
			}
		}
	}

	return { ok: true, data: res };
}

function validate_forkop_awg31_data(data) {
	if (!data.address || !is_valid_host_or_ip(data.address))
		return 'Invalid server address in config';
	if (!data.port || data.port < 1 || data.port > 65535)
		return 'Invalid server port in config';
	if (length(data.keepalive) > 0 && !is_valid_range(data.keepalive, 0))
		return 'Invalid PersistentKeepalive value';

	let a = data.amnezia || {};
	for (let ck in ['jc', 'jmin', 'jmax']) {
		if (a[ck] != null && !match('' + a[ck], /^[0-9]+$/))
			return 'Invalid AmneziaWG ' + ck + ' value';
	}
	if (a.jmin != null && a.jmax != null && int(a.jmin) > int(a.jmax))
		return 'AmneziaWG jmin must be <= jmax';
	for (let rk in ['content_padding_addition', 'rekey_after_time', 'rekey_timeout', 'reject_after_time', 'keepalive_timeout', 'max_handshake_attempts']) {
		if (a[rk] != null && !is_valid_range('' + a[rk], 0))
			return 'Invalid AmneziaWG ' + rk + ' range';
	}
	if (a.i1 != null && !is_valid_forkop_signature(a.i1))
		return 'Invalid AmneziaWG I1 signature';
	return null;
}

return {
	'luci.warpscout': {
		get_status: {
			call: function() {
				let cfg = get_uci_settings();
				let rel = get_openwrt_release();
				let asset_arch = map_asset_arch(rel.arch);
				let ver = get_warpscout_version(cfg.binary_path);
				let acc_st = fs.stat(cfg.account_path);
				let active = get_active_job();
				let forkop_ver = get_forkop_version();
				let v6p = fs.popen('ip -6 route show default 2>/dev/null', 'r');
				let has_v6 = false;
				if (v6p) {
					has_v6 = length(trim(v6p.read('all') || '')) > 0;
					v6p.close();
				}
				return {
					app_version: APP_VERSION,
					openwrt_version: rel.release,
					arch: rel.arch,
					supported_arch: asset_arch != null,
					asset_arch: asset_arch,
					pkg_manager: get_pkg_manager(),
					warpscout_installed: ver != null,
					warpscout_version: ver,
					warpscout_min_version: MIN_WARPSCOUT_VERSION,
					account_exists: acc_st != null && acc_st.type == 'file',
					active_job: active,
					has_ipv6: has_v6,
					forkop_installed: forkop_ver.installed,
					forkop_version: forkop_ver.version,
					forkop_supported: forkop_ver.supported
				};
			}
		},

		diagnose: {
			call: function() {
				let cfg = get_uci_settings();
				let rel = get_openwrt_release();
				let asset_arch = map_asset_arch(rel.arch);
				let checks = [];

				push(checks, {
					id: 'openwrt',
					name: 'OpenWrt & Package Manager',
					status: (length(rel.release) > 0) ? 'ok' : 'warn',
					detail: (rel.release || 'unknown') + ' (' + get_pkg_manager() + ')',
					advice: ''
				});

				push(checks, {
					id: 'arch',
					name: 'Architecture',
					status: asset_arch ? 'ok' : 'error',
					detail: rel.arch + (asset_arch ? (' -> ' + asset_arch) : ' (unsupported)'),
					advice: asset_arch ? '' : 'warpscout provides Linux binaries only for amd64, arm64, mips, mipsle.'
				});

				let ver = get_warpscout_version(cfg.binary_path);
				push(checks, {
					id: 'binary',
					name: 'warpscout Binary',
					status: ver ? (version_gte(ver, MIN_WARPSCOUT_VERSION) ? 'ok' : 'warn') : 'error',
					detail: ver ? ('v' + ver + ' at ' + cfg.binary_path) : ('Not found at ' + cfg.binary_path),
					advice: ver ? (version_gte(ver, MIN_WARPSCOUT_VERSION) ? '' : 'Update warpscout to >= ' + MIN_WARPSCOUT_VERSION) : 'Install warpscout from Overview or Account & Settings.'
				});

				let acc_st = fs.stat(cfg.account_path);
				let acc_ok = acc_st && acc_st.type == 'file';
				push(checks, {
					id: 'account',
					name: 'WARP Account',
					status: acc_ok ? 'ok' : 'warn',
					detail: acc_ok ? ('Present at ' + cfg.account_path) : 'Not registered',
					advice: acc_ok ? '' : 'Register an account before running scan/find-junk/find-sni/socks.'
				});

				let tmp_kb = get_df_kb('/tmp');
				let ovl_kb = get_df_kb('/overlay') || get_df_kb('/');
				push(checks, {
					id: 'storage',
					name: 'Free Space',
					status: (tmp_kb != null && tmp_kb < 10240) ? 'error' : 'ok',
					detail: sprintf('/tmp: %s KB, /overlay: %s KB', tmp_kb != null ? tmp_kb : '?', ovl_kb != null ? ovl_kb : '?'),
					advice: (tmp_kb != null && tmp_kb < 10240) ? 'Free up space in /tmp (at least 10 MB required).' : ''
				});

				let mem = get_mem_info();
				push(checks, {
					id: 'ram',
					name: 'Memory (RAM)',
					status: mem.available_kb < 16384 ? 'warn' : 'ok',
					detail: sprintf('Available: %d MB / Total: %d MB', int(mem.available_kb / 1024), int(mem.total_kb / 1024)),
					advice: mem.available_kb < 16384 ? 'Low RAM: use lower -jt (e.g. 4) and GOMEMLIMIT.' : ''
				});

				let now_t = time();
				push(checks, {
					id: 'time',
					name: 'System Time',
					status: now_t > 1704067200 ? 'ok' : 'error',
					detail: sprintf('Epoch: %d', now_t),
					advice: now_t > 1704067200 ? '' : 'System clock is out of sync; TLS and registration will fail. Check NTP.'
				});

				let dns_p = fs.popen('nslookup api.cloudflareclient.com 2>/dev/null | head -n 5', 'r');
				let dns_out = dns_p ? trim(dns_p.read('all') || '') : '';
				if (dns_p) dns_p.close();
				push(checks, {
					id: 'dns',
					name: 'DNS Resolution',
					status: length(dns_out) > 0 ? 'ok' : 'warn',
					detail: length(dns_out) > 0 ? 'DNS responds' : 'nslookup failed',
					advice: length(dns_out) > 0 ? '' : 'Check DNS settings in OpenWrt.'
				});

				let r4p = fs.popen('ip -4 route show default 2>/dev/null', 'r');
				let r4 = r4p ? trim(r4p.read('all') || '') : '';
				if (r4p) r4p.close();
				let r6p = fs.popen('ip -6 route show default 2>/dev/null', 'r');
				let r6 = r6p ? trim(r6p.read('all') || '') : '';
				if (r6p) r6p.close();
				push(checks, {
					id: 'routes',
					name: 'IPv4 / IPv6 Routes',
					status: length(r4) > 0 ? 'ok' : 'warn',
					detail: 'IPv4: ' + (length(r4) > 0 ? 'yes' : 'no') + ', IPv6: ' + (length(r6) > 0 ? 'yes' : 'no'),
					advice: length(r4) > 0 ? '' : 'No default IPv4 route.'
				});

				let icmp = trim(fs.readfile('/proc/sys/net/ipv4/ping_group_range') || '');
				push(checks, {
					id: 'icmp',
					name: 'ICMP (ping_group_range)',
					status: length(icmp) > 0 ? 'ok' : 'warn',
					detail: length(icmp) > 0 ? icmp : 'unavailable',
					advice: ''
				});

				let ifaces = list_dir_safe('/sys/class/net');
				let tunnels = [];
				for (let ifn in ifaces) {
					if (match(ifn, /^(tun|tap|wg|awg|ppp|utun)/))
						push(tunnels, ifn);
				}
				push(checks, {
					id: 'tunnels',
					name: 'Active VPN / Proxy Interfaces',
					status: length(tunnels) > 0 ? 'warn' : 'ok',
					detail: length(tunnels) > 0 ? join(', ', tunnels) : 'None detected',
					advice: length(tunnels) > 0 ? 'Active VPN may affect scan results; consider binding to WAN with -I <wan>.' : ''
				});

				let fk_ver = get_forkop_version();
				let fk_perms = get_forkop_permissions();
				let fk_unc = check_forkop_uncommitted('');
				let fk_status = 'ok';
				let fk_detail = 'Not installed';
				let fk_advice = '';
				if (fk_ver.installed) {
					if (!fk_ver.executable) {
						fk_status = 'warn';
						fk_detail = 'Found at ' + FORKOP_BIN + ' (not executable)';
						fk_advice = 'Check execute permissions on /usr/bin/forkop.';
					} else if (!fk_ver.supported) {
						fk_status = 'warn';
						fk_detail = 'v' + (fk_ver.version || '?') + ' (supported: ' + FORKOP_SUPPORTED_VERSION + ')';
						fk_advice = 'Forkop integration requires version ' + FORKOP_SUPPORTED_VERSION + '.';
					} else if (!fk_perms.config_read || !fk_perms.config_write) {
						fk_status = 'warn';
						fk_detail = 'v' + fk_ver.version + ' (/etc/config/forkop permissions error)';
						fk_advice = 'Ensure /etc/config/forkop exists and is readable/writable.';
					} else if (fk_unc.has_changes) {
						fk_status = 'warn';
						fk_detail = 'v' + fk_ver.version + ' (uncommitted UCI changes detected)';
						fk_advice = 'Apply or revert pending Forkop UCI changes before syncing WARP tunnels.';
					} else {
						let wt = list_forkop_warp_tunnels();
						fk_detail = sprintf('v%s (%d WARP tunnel(s))', fk_ver.version, length(wt));
					}
				}
				push(checks, {
					id: 'forkop',
					name: 'Forkop Integration',
					status: fk_status,
					detail: fk_detail,
					advice: fk_advice
				});

				return { checks: checks };
			}
		},

		get_presets: {
			call: function() {
				let data = read_json_file(PRESETS_PATH) || { presets: [] };
				let c = uci.cursor();
				let templates = [];
				c.foreach('warpscout', 'template', function(s) {
					push(templates, {
						id: s['.name'],
						name: s.name || s['.name'],
						description: s.description || '',
						command: s.command || 'scan',
						args: s.args || ''
					});
				});
				return {
					presets: data.presets || [],
					templates: templates
				};
			}
		},

		validate: {
			args: { command: 'scan', args: [], args_str: '' },
			call: function(req) {
				try {
					let raw = (length(req.args.args || []) > 0 || !req.args.args_str)
						? (req.args.args || [])
						: req.args.args_str;
					app_log('debug', sprintf('RPC validate: command=%s args=%J', req.args.command || 'scan', raw));
					let res = validate_args(req.args.command || 'scan', raw);
					if (!res.valid)
						app_log('warn', sprintf('Validation failed for %s: %J', req.args.command || 'scan', res.errors));
					return res;
				} catch (e) {
					app_log('error', 'Exception in validate: ' + (e.message || e));
					return { valid: false, argv: [], command: '', errors: [{ field: 'args', code: 'INTERNAL_ERROR', message: '' + (e.message || e) }], warnings: [] };
				}
			}
		},

		start: {
			args: { command: 'scan', args: [], args_str: '', preset_id: '', timeout: 0, gomemlimit: '' },
			call: function(req) {
				try {
					app_log('info', sprintf('RPC start: command=%s preset=%s args=%J', req.args.command || 'scan', req.args.preset_id || '', req.args.args));
					let cfg = get_uci_settings();
					let active = get_active_job();
					if (active) {
						app_log('warn', 'start rejected: active job ' + active.job_id);
						return { ok: false, error: 'Another job is already running: ' + active.job_id, code: 'LOCKED' };
					}

					let ver = get_warpscout_version(cfg.binary_path);
					if (!ver) {
						app_log('error', 'start rejected: binary not found at ' + cfg.binary_path);
						return { ok: false, error: 'warpscout binary not found at ' + cfg.binary_path, code: 'NO_BINARY' };
					}
					if (!version_gte(ver, MIN_WARPSCOUT_VERSION)) {
						app_log('error', 'start rejected: binary too old: ' + ver);
						return { ok: false, error: 'warpscout version ' + ver + ' is older than ' + MIN_WARPSCOUT_VERSION, code: 'OLD_BINARY' };
					}

					let command = req.args.command || 'scan';
					let raw = (length(req.args.args || []) > 0 || !req.args.args_str)
						? (req.args.args || [])
						: req.args.args_str;
					let val = validate_args(command, raw);
					if (!val.valid) {
						app_log('warn', sprintf('start rejected: validation failed: %J', val.errors));
						return { ok: false, error: 'Validation failed', code: 'VALIDATION_ERROR', errors: val.errors };
					}

					// Check account requirements
					let acc = read_json_file(cfg.account_path);
					if (command != 'register') {
						if (!acc) {
							app_log('warn', 'start rejected: account missing at ' + cfg.account_path);
							return { ok: false, error: 'WARP account not found at ' + cfg.account_path, code: 'NO_ACCOUNT' };
						}
						if ((val.proto == 'masque' || val.proto == 'masque-h2') && !acc.masque)
							return { ok: false, error: 'Account holds no MASQUE device; re-register account', code: 'NO_MASQUE' };
						if (index(val.command, '-through') >= 0 && !acc.outer && !acc.wg)
							return { ok: false, error: 'Account missing outer WG credentials for -through', code: 'NO_OUTER' };
					}

					let tmp_kb = get_df_kb('/tmp');
					if (tmp_kb != null && tmp_kb < 10240)
						return { ok: false, error: 'Insufficient free space in /tmp (< 10 MB)', code: 'NO_SPACE' };

					ensure_dir('/etc/warpscout', 0o700);
					ensure_dir('/tmp/warpscout', 0o700);
					ensure_dir(JOBS_DIR, 0o700);

					// Enforce history limit before creating new job
					let existing = list_dir_safe(JOBS_DIR);
					sort(existing);
					while (length(existing) >= cfg.history_limit) {
						let oldest = shift(existing);
						if (safe_id(oldest))
							system(['rm', '-rf', JOBS_DIR + '/' + oldest]);
					}

					job_seq = (job_seq + 1) % 9000;
					let job_id = sprintf('%d_%d', time(), 1000 + job_seq);
					let jdir = JOBS_DIR + '/' + job_id;
					if (!ensure_dir(jdir, 0o700))
						return { ok: false, error: 'Failed to create job directory', code: 'IO_ERROR' };

					// Build service flags
					let final_argv = [command, '-a', cfg.account_path];
					let stdout_file = jdir + '/stdout.log';
					let conf_file = null;

					if (command == 'scan') {
						let conf_name = get_conf_filename(val.proto, val.conf_type);
						conf_file = jdir + '/' + conf_name;
						stdout_file = jdir + '/stdout.ndjson';
						push(final_argv, '-stream-json', '-conf', conf_file, '-o', jdir + '/report.txt');
					} else if (command == 'register' || command == 'find-junk' || command == 'find-sni') {
						push(final_argv, '-plain');
					}

					for (let a in val.argv)
						push(final_argv, a);

					// Determine timeout
					let timeout = int(req.args.timeout || 0);
					if (timeout <= 0) {
						if (command == 'register') timeout = cfg.timeout_register;
						else if (command == 'find-junk') timeout = cfg.timeout_find_junk;
						else if (command == 'find-sni') timeout = cfg.timeout_find_sni;
						else if (command == 'socks') timeout = cfg.timeout_socks;
						else if (val.is_long) timeout = cfg.timeout_scan_long;
						else timeout = cfg.timeout_scan;
					}

					let gomem = (req.args.gomemlimit && match(req.args.gomemlimit, /^[0-9]+(MiB|GiB|KiB)$/))
						? req.args.gomemlimit : cfg.gomemlimit;

					let meta = {
						job_id: job_id,
						type: command,
						preset_id: req.args.preset_id || '',
						proto: val.proto,
						conf_type: val.conf_type,
						conf_file: conf_file ? fs.basename(conf_file) : null,
						command: val.command,
						argv: final_argv,
						created_at: time()
					};
					write_file_atomic(jdir + '/meta.json', sprintf('%J\n', meta), 0o600);
					write_file_atomic(jdir + '/status.json', sprintf('%J\n', {
						state: 'queued',
						exit_code: null,
						started_at: time(),
						finished_at: null
					}), 0o600);

					fs.writefile(jdir + '/argv.list', join('\n', final_argv) + '\n');
					let env_str = sprintf("BIN='%s'\nJOB_TYPE='%s'\nTIMEOUT=%d\nGOMEMLIMIT='%s'\nLOG_LIMIT_KB=%d\nLOCK_FILE='%s'\nSTDOUT_FILE='%s'\n",
						cfg.binary_path, command, timeout, gomem, cfg.log_limit_kb, LOCK_FILE, stdout_file);
					fs.writefile(jdir + '/job.env', env_str);

					write_file_atomic(LOCK_FILE, job_id + '\n' + jdir + '\n', 0o600);

					// Launch via procd if available, fallback to background
					let conn = ubus.connect();
					let launched = false;
					if (conn) {
						let res = conn.call('service', 'add', {
							name: 'warpscout_job',
							instances: {
								main: {
									command: [RUNNER_PATH, jdir]
								}
							}
						});
						conn.disconnect();
						if (res != null)
							launched = true;
					}
					if (!launched) {
						app_log('debug', 'procd launch fallback for job ' + job_id);
						system(['sh', '-c', RUNNER_PATH + ' "$1" >/dev/null 2>&1 &', '_', jdir]);
					}

					app_log('info', sprintf('Started job %s (%s, procd=%s)', job_id, command, launched ? 'yes' : 'no'));
					return { ok: true, job_id: job_id };
				} catch (e) {
					app_log('error', 'Exception in start: ' + (e.message || e));
					return { ok: false, error: 'Internal error: ' + (e.message || e), code: 'INTERNAL_ERROR' };
				}
			}
		},

		stop: {
			args: { job_id: '' },
			call: function(req) {
				let job_id = req.args.job_id;
				if (!job_id) {
					let active = get_active_job();
					if (!active)
						return { ok: false, error: 'No active job' };
					job_id = active.job_id;
				}
				if (!safe_id(job_id))
					return { ok: false, error: 'Invalid job_id' };
				let jdir = JOBS_DIR + '/' + job_id;
				let meta = read_json_file(jdir + '/meta.json');
				if (!meta)
					return { ok: false, error: 'Job not found' };
				fs.writefile(jdir + '/stop.flag', '1');
				system(['sh', '-c', STOP_PATH + ' "$1" "$2" >/dev/null 2>&1 &', '_', jdir, meta.type || 'scan']);
				return { ok: true, job_id: job_id };
			}
		},

		get_job: {
			args: { job_id: '', offset: 0 },
			call: function(req) {
				let job_id = req.args.job_id;
				if (!safe_id(job_id))
					return { ok: false, error: 'Invalid job_id' };
				let j = reconcile_job(job_id);
				if (!j)
					return { ok: false, error: 'Job not found' };
				let jdir = JOBS_DIR + '/' + job_id;
				let out_path = j.meta.type == 'scan' ? (jdir + '/stdout.ndjson') : (jdir + '/stdout.log');
				let offset = int(req.args.offset || 0);
				if (offset < 0) offset = 0;

				let data = '';
				let next_offset = offset;
				let eof = true;
				let st = fs.stat(out_path);
				if (st && st.size > offset) {
					let f = fs.open(out_path, 'r');
					if (f) {
						f.seek(offset);
						data = f.read(CHUNK_LIMIT) || '';
						next_offset = offset + length(data);
						eof = next_offset >= st.size;
						f.close();
					}
				}

				let stderr_tail = '';
				let est = fs.stat(jdir + '/stderr.log');
				if (est && est.size > 0) {
					let ef = fs.open(jdir + '/stderr.log', 'r');
					if (ef) {
						if (est.size > 8192) ef.seek(est.size - 8192);
						stderr_tail = ef.read(8192) || '';
						ef.close();
					}
				}

				let hints = (j.status.state == 'failed' || j.status.state == 'no_result' || j.status.state == 'timeout')
					? match_error_hints(stderr_tail, j.status.exit_code) : [];

				return {
					ok: true,
					meta: j.meta,
					status: j.status,
					data: data,
					next_offset: next_offset,
					eof: eof,
					stderr_tail: stderr_tail,
					error_hints: hints
				};
			}
		},

		get_job_result: {
			args: { job_id: '' },
			call: function(req) {
				try {
					let job_id = req.args.job_id;
					if (!safe_id(job_id))
						return { ok: false, error: 'Invalid job_id' };
					let j = reconcile_job(job_id);
					if (!j)
						return { ok: false, error: 'Job not found' };
					let jdir = JOBS_DIR + '/' + job_id;
					let nd_path = jdir + '/stdout.ndjson';

					let done_result = null;
					let live_endpoints = [];
					let f = fs.open(nd_path, 'r');
					if (f) {
						for (let line = f.read('line'); length(line); line = f.read('line')) {
							let s = trim(line);
							if (length(s) < 2 || substr(s, 0, 1) != '{')
								continue;
							if (index(s, '"progress"') >= 0 && index(s, '"done"') < 0 && index(s, '"endpoint"') < 0)
								continue;
							try {
								let ev = json(s);
								if (ev && ev.event == 'done' && ev.result) {
									done_result = ev.result;
								} else if (ev && ev.event == 'endpoint' && ev.endpoint) {
									push(live_endpoints, ev.endpoint);
								}
							} catch (e) {}
						}
						f.close();
					}

					if (!done_result) {
						let working = [];
						let torn = [];
						for (let ep in live_endpoints) {
							if (ep.torn) push(torn, ep);
							else push(working, ep);
						}
						done_result = {
							proto: j.meta.proto || 'wg',
							total: length(live_endpoints),
							working_count: length(working),
							best: length(working) > 0 ? working[0].endpoint : null,
							picks: [],
							working: working,
							torn: torn
						};
					}

					let stderr_tail = '';
					let est = fs.stat(jdir + '/stderr.log');
					if (est && est.size > 0) {
						let ef = fs.open(jdir + '/stderr.log', 'r');
						if (ef) {
							if (est.size > 8192) ef.seek(est.size - 8192);
							stderr_tail = ef.read(8192) || '';
							ef.close();
						}
					}

					let hints = (j.status.state == 'failed' || j.status.state == 'no_result' || j.status.state == 'timeout')
						? match_error_hints(stderr_tail, j.status.exit_code) : [];

					return {
						ok: true,
						meta: j.meta,
						status: j.status,
						result: done_result,
						stderr_tail: stderr_tail,
						error_hints: hints
					};
				} catch (e) {
					app_log('error', 'Exception in get_job_result: ' + (e.message || e));
					return { ok: false, error: 'Internal error: ' + (e.message || e) };
				}
			}
		},

		list_jobs: {
			call: function() {
				let dirs = list_dir_safe(JOBS_DIR);
				let jobs = [];
				for (let id in dirs) {
					let j = reconcile_job(id);
					if (j) {
						push(jobs, {
							job_id: id,
							type: j.meta.type,
							preset_id: j.meta.preset_id,
							proto: j.meta.proto,
							created_at: j.meta.created_at,
							state: j.status.state,
							exit_code: j.status.exit_code
						});
					}
				}
				sort(jobs, function(a, b) { return b.created_at - a.created_at; });
				return { jobs: jobs };
			}
		},

		get_artifact: {
			args: { job_id: '', name: '', offset: 0 },
			call: function(req) {
				let job_id = req.args.job_id;
				let name = req.args.name;
				if (!safe_id(job_id) || !safe_id(name))
					return { ok: false, error: 'Invalid parameters' };
				if (!(name in ['best.conf', 'config.json', 'best.yaml', 'best.json', 'report.txt', 'stderr.log', 'stdout.log', 'stdout.ndjson']))
					return { ok: false, error: 'Artifact not allowed' };

				let path = JOBS_DIR + '/' + job_id + '/' + name;
				let st = fs.stat(path);
				if (!st || st.type != 'file')
					return { ok: false, error: 'Artifact not found' };

				let offset = int(req.args.offset || 0);
				if (offset < 0) offset = 0;
				let f = fs.open(path, 'r');
				if (!f)
					return { ok: false, error: 'Cannot open artifact' };
				f.seek(offset);
				let content = f.read(CHUNK_LIMIT) || '';
				f.close();
				let next_offset = offset + length(content);
				return {
					ok: true,
					name: name,
					content: content,
					size: st.size,
					next_offset: next_offset,
					eof: next_offset >= st.size
				};
			}
		},

		save_config: {
			args: { job_id: '', artifact: '', name: '' },
			call: function(req) {
				let job_id = req.args.job_id;
				let artifact = req.args.artifact;
				let name = req.args.name;
				if (!safe_id(job_id) || !safe_id(artifact) || !safe_id(name))
					return { ok: false, error: 'Invalid name' };
				if (!(artifact in ['best.conf', 'config.json', 'best.yaml', 'best.json']))
					return { ok: false, error: 'Invalid config artifact' };
				let src = JOBS_DIR + '/' + job_id + '/' + artifact;
				let content = fs.readfile(src);
				if (content == null)
					return { ok: false, error: 'Source config not found' };
				ensure_dir(CONFIGS_DIR, 0o700);
				if (!write_file_atomic(CONFIGS_DIR + '/' + name, content, 0o600))
					return { ok: false, error: 'Failed to save config' };
				return { ok: true, name: name };
			}
		},

		list_configs: {
			call: function() {
				let files = list_dir_safe(CONFIGS_DIR);
				let res = [];
				for (let f in files) {
					let st = fs.stat(CONFIGS_DIR + '/' + f);
					if (st && st.type == 'file')
						push(res, { name: f, size: st.size, mtime: st.mtime });
				}
				return { configs: res };
			}
		},

		delete_config: {
			args: { name: '' },
			call: function(req) {
				if (!safe_id(req.args.name))
					return { ok: false, error: 'Invalid name' };
				let ok = fs.unlink(CONFIGS_DIR + '/' + req.args.name);
				return { ok: ok ? true : false };
			}
		},

		save_template: {
			args: { id: '', name: '', description: '', command: 'scan', args: '' },
			call: function(req) {
				let id = req.args.id;
				if (!id || !match(id, /^[A-Za-z0-9_]+$/))
					return { ok: false, error: 'Invalid template id (use A-Za-z0-9_)' };
				let val = validate_args(req.args.command || 'scan', req.args.args || '');
				if (!val.valid)
					return { ok: false, error: 'Invalid template arguments', errors: val.errors };
				let c = uci.cursor();
				c.set('warpscout', id, 'template');
				c.set('warpscout', id, 'name', req.args.name || id);
				c.set('warpscout', id, 'description', req.args.description || '');
				c.set('warpscout', id, 'command', req.args.command || 'scan');
				c.set('warpscout', id, 'args', req.args.args || '');
				c.commit('warpscout');
				return { ok: true, id: id };
			}
		},

		delete_template: {
			args: { id: '' },
			call: function(req) {
				if (!req.args.id || !match(req.args.id, /^[A-Za-z0-9_]+$/))
					return { ok: false, error: 'Invalid template id' };
				let c = uci.cursor();
				c.delete('warpscout', req.args.id);
				c.commit('warpscout');
				return { ok: true };
			}
		},

		account_info: {
			call: function() {
				let cfg = get_uci_settings();
				let st = fs.stat(cfg.account_path);
				let cli_st = fs.stat('/root/warpscout-account.json');
				if (!st || st.type != 'file') {
					return {
						exists: false,
						cli_account_found: cli_st != null && cli_st.type == 'file'
					};
				}
				let acc = read_json_file(cfg.account_path) || {};
				return {
					exists: true,
					mtime: st.mtime,
					has_masque: acc.masque != null,
					has_outer: (acc.outer != null || acc.wg != null),
					cli_account_found: cli_st != null && cli_st.type == 'file'
				};
			}
		},

		account_backup: {
			call: function() {
				let cfg = get_uci_settings();
				let content = fs.readfile(cfg.account_path);
				if (content == null)
					return { ok: false, error: 'Account file not found' };
				return { ok: true, content: content };
			}
		},

		account_restore: {
			args: { content: '' },
			call: function(req) {
				let cfg = get_uci_settings();
				let parsed = null;
				try {
					parsed = json(req.args.content || '');
				} catch (e) {
					return { ok: false, error: 'Invalid JSON' };
				}
				if (type(parsed) != 'object')
					return { ok: false, error: 'Account must be a JSON object' };
				ensure_dir('/etc/warpscout', 0o700);
				if (!write_file_atomic(cfg.account_path, req.args.content, 0o600))
					return { ok: false, error: 'Failed to write account file' };
				return { ok: true };
			}
		},

		account_import: {
			call: function() {
				let cfg = get_uci_settings();
				let content = fs.readfile('/root/warpscout-account.json');
				if (content == null)
					return { ok: false, error: '/root/warpscout-account.json not found' };
				let parsed = null;
				try {
					parsed = json(content);
				} catch (e) {
					return { ok: false, error: 'Invalid JSON in /root/warpscout-account.json' };
				}
				if (type(parsed) != 'object')
					return { ok: false, error: 'Invalid account format' };
				ensure_dir('/etc/warpscout', 0o700);
				if (!write_file_atomic(cfg.account_path, content, 0o600))
					return { ok: false, error: 'Failed to write account file' };
				return { ok: true };
			}
		},

		cleanup_preview: {
			call: function() {
				let cfg = get_uci_settings();
				let active = get_active_job();
				let active_id = active ? active.job_id : null;
				let cats = {
					job_logs: { count: 0, bytes: 0, items: [] },
					job_reports: { count: 0, bytes: 0, items: [] },
					job_configs: { count: 0, bytes: 0, items: [] },
					version_cache: { count: 0, bytes: 0, items: [] },
					cli_reports: { count: 0, bytes: 0, items: [] },
					saved_configs: { count: 0, bytes: 0, items: [] },
					templates: { count: 0, bytes: 0, items: [] },
					account: { count: 0, bytes: 0, items: [] }
				};

				for (let jid in list_dir_safe(JOBS_DIR)) {
					if (jid == active_id) continue;
					let jdir = JOBS_DIR + '/' + jid;
					for (let f in list_dir_safe(jdir)) {
						let full = jdir + '/' + f;
						let st = fs.stat(full);
						if (!st) continue;
						let sz = int(st.size || 0);
						if (f == 'report.txt') {
							cats.job_reports.count++; cats.job_reports.bytes += sz; push(cats.job_reports.items, full);
						} else if (f in ['best.conf', 'config.json', 'best.yaml', 'best.json']) {
							cats.job_configs.count++; cats.job_configs.bytes += sz; push(cats.job_configs.items, full);
						} else {
							cats.job_logs.count++; cats.job_logs.bytes += sz; push(cats.job_logs.items, full);
						}
					}
				}

				let tmp_files = list_dir_safe('/tmp');
				for (let tf in tmp_files) {
					if (match(tf, /^warpscout-latest-version-/)) {
						let full = '/tmp/' + tf;
						let st = fs.stat(full);
						if (st) { cats.version_cache.count++; cats.version_cache.bytes += int(st.size || 0); push(cats.version_cache.items, full); }
					} else if (match(tf, /^warpscout-report-.*\.txt$/)) {
						let full = '/tmp/' + tf;
						let st = fs.stat(full);
						if (st) { cats.cli_reports.count++; cats.cli_reports.bytes += int(st.size || 0); push(cats.cli_reports.items, full); }
					}
				}
				for (let rf in list_dir_safe('/root')) {
					if (match(rf, /^warpscout-report-.*\.txt$/)) {
						let full = '/root/' + rf;
						let st = fs.stat(full);
						if (st) { cats.cli_reports.count++; cats.cli_reports.bytes += int(st.size || 0); push(cats.cli_reports.items, full); }
					}
				}

				let sc = dir_stats(CONFIGS_DIR);
				cats.saved_configs = sc;

				let c = uci.cursor();
				c.foreach('warpscout', 'template', function(s) {
					cats.templates.count++;
					push(cats.templates.items, s['.name']);
				});

				let ast = fs.stat(cfg.account_path);
				if (ast && ast.type == 'file') {
					cats.account.count = 1;
					cats.account.bytes = int(ast.size || 0);
					cats.account.items = [cfg.account_path];
				}

				return { categories: cats };
			}
		},

		cleanup: {
			args: { categories: [], confirm_account: false },
			call: function(req) {
				let selected = req.args.categories || [];
				let cfg = get_uci_settings();
				let active = get_active_job();
				let active_id = active ? active.job_id : null;
				let deleted = 0;

				let has_cat = function(name) {
					for (let s in selected) if (s == name) return true;
					return false;
				};

				if (has_cat('job_logs') || has_cat('job_reports') || has_cat('job_configs')) {
					for (let jid in list_dir_safe(JOBS_DIR)) {
						if (jid == active_id) continue;
						let jdir = JOBS_DIR + '/' + jid;
						for (let f in list_dir_safe(jdir)) {
							let full = jdir + '/' + f;
							let is_rep = (f == 'report.txt');
							let is_cfg = (f in ['best.conf', 'config.json', 'best.yaml', 'best.json']);
							if ((is_rep && has_cat('job_reports')) ||
							    (is_cfg && has_cat('job_configs')) ||
							    (!is_rep && !is_cfg && has_cat('job_logs'))) {
								if (fs.unlink(full)) deleted++;
							}
						}
						if (length(list_dir_safe(jdir)) == 0)
							fs.rmdir(jdir);
					}
				}

				if (has_cat('version_cache')) {
					for (let tf in list_dir_safe('/tmp')) {
						if (match(tf, /^warpscout-latest-version-/)) {
							if (fs.unlink('/tmp/' + tf)) deleted++;
						}
					}
				}

				if (has_cat('cli_reports')) {
					for (let tf in list_dir_safe('/tmp')) {
						if (match(tf, /^warpscout-report-.*\.txt$/)) {
							if (fs.unlink('/tmp/' + tf)) deleted++;
						}
					}
					for (let rf in list_dir_safe('/root')) {
						if (match(rf, /^warpscout-report-.*\.txt$/)) {
							if (fs.unlink('/root/' + rf)) deleted++;
						}
					}
				}

				if (has_cat('saved_configs')) {
					for (let f in list_dir_safe(CONFIGS_DIR)) {
						if (fs.unlink(CONFIGS_DIR + '/' + f)) deleted++;
					}
				}

				if (has_cat('templates')) {
					let c = uci.cursor();
					let ids = [];
					c.foreach('warpscout', 'template', function(s) { push(ids, s['.name']); });
					for (let id in ids) {
						c.delete('warpscout', id);
						deleted++;
					}
					c.commit('warpscout');
				}

				if (has_cat('account') && req.args.confirm_account) {
					if (fs.unlink(cfg.account_path)) deleted++;
				}

				return { ok: true, deleted: deleted };
			}
		},

		socks_test: {
			args: { port: 1080 },
			call: function(req) {
				let port = int(req.args.port || 1080);
				if (port < 1 || port > 65535)
					return { ok: false, error: 'Invalid port' };
				let curl_exists = fs.stat('/usr/bin/curl') != null;
				if (!curl_exists)
					return { ok: false, error: 'curl is not installed', missing_curl: true };
				let cmd = sprintf('curl -sS -m 10 -x socks5h://127.0.0.1:%d https://ifconfig.co/json 2>&1', port);
				let p = fs.popen(cmd, 'r');
				if (!p)
					return { ok: false, error: 'Failed to run curl' };
				let out = p.read('all') || '';
				let rc = p.close();
				return { ok: rc == 0, exit_code: rc, output: out };
			}
		},

		install_warpscout: {
			args: { version: '' },
			call: function(req) {
				let ver = req.args.version || '';
				if (length(ver) > 0 && !match(ver, /^v?[0-9]+\.[0-9]+\.[0-9]+$/))
					return { ok: false, error: 'Invalid version format' };
				let inst = '/usr/libexec/warpscout/install-bin.sh';
				if (!fs.stat(inst))
					return { ok: false, error: 'Installer helper not found' };
				let cmd = length(ver) > 0 ? (inst + ' ' + ver + ' 2>&1') : (inst + ' 2>&1');
				let p = fs.popen(cmd, 'r');
				if (!p)
					return { ok: false, error: 'Failed to execute installer' };
				let out = p.read('all') || '';
				let rc = p.close();
				return { ok: rc == 0, exit_code: rc, output: out };
			}
		},

		forkop_info: {
			args: { ubus_rpc_session: '' },
			call: function(req) {
				let ver = get_forkop_version();
				let perms = get_forkop_permissions();
				let uncommitted = check_forkop_uncommitted(req.args.ubus_rpc_session || '');
				let tunnels = (ver.supported && perms.config_read) ? list_forkop_warp_tunnels() : [];
				let can_apply = ver.installed && ver.executable && ver.supported &&
					perms.config_read && perms.config_write && !uncommitted.has_changes;
				return {
					ok: true,
					installed: ver.installed,
					executable: ver.executable,
					version: ver.version,
					supported: ver.supported,
					supported_version: FORKOP_SUPPORTED_VERSION,
					permissions: perms,
					uncommitted: uncommitted,
					can_apply: can_apply,
					tunnels: tunnels
				};
			}
		},

		forkop_preview: {
			args: { job_id: '', artifact: '', endpoint: '' },
			call: function(req) {
				let job_id = req.args.job_id || '';
				let artifact = req.args.artifact || 'best.conf';
				let override_ep = trim('' + (req.args.endpoint || ''));
				if (!safe_id(job_id) || !safe_id(artifact))
					return { ok: false, error: 'Invalid parameters' };
				if (!(artifact in ['best.conf', 'best.json', 'best.yaml']))
					return { ok: false, error: 'Unsupported config format for Forkop WARP' };

				let jdir = JOBS_DIR + '/' + job_id;
				let meta = read_json_file(jdir + '/meta.json');
				if (!meta)
					return { ok: false, error: 'Job not found' };
				if (!is_job_awg31(meta))
					return { ok: false, error: 'Only awg31 scan results can be applied to Forkop WARP tunnels' };

				let content = fs.readfile(jdir + '/' + artifact);
				if (content == null)
					return { ok: false, error: 'Generated config artifact not found: ' + artifact };

				let parsed = parse_awg31_config(content, meta.conf_type || 'native');
				if (!parsed.ok)
					return parsed;

				let data = parsed.data;
				if (length(override_ep) > 0) {
					let ep = split_endpoint_addr_port(override_ep);
					if (!ep)
						return { ok: false, error: 'Invalid override endpoint: ' + override_ep };
					data.address = ep.address;
					data.port = ep.port;
				}

				let verr = validate_forkop_awg31_data(data);
				if (verr)
					return { ok: false, error: verr };

				return {
					ok: true,
					address: data.address,
					port: data.port,
					keepalive: data.keepalive,
					amnezia: data.amnezia,
					has_chain: index(content, '# --- inner:') >= 0
				};
			}
		},

		forkop_apply: {
			args: { job_id: '', artifact: '', tunnel_id: '', endpoint: '', reload: true, ubus_rpc_session: '' },
			call: function(req) {
				let ver = get_forkop_version();
				if (!ver.installed || !ver.executable)
					return { ok: false, code: 'FORKOP_MISSING', error: 'Forkop binary is not installed or not executable at ' + FORKOP_BIN };
				if (!ver.supported)
					return { ok: false, code: 'FORKOP_UNSUPPORTED', error: 'Forkop version ' + (ver.version || 'unknown') + ' is not supported (requires ' + FORKOP_SUPPORTED_VERSION + ')' };

				let perms = get_forkop_permissions();
				if (!perms.config_exists || !perms.config_read || !perms.config_write)
					return { ok: false, code: 'PERMISSION_DENIED', error: 'Insufficient read/write permissions for ' + FORKOP_CONFIG };

				let do_reload = req.args.reload != false;
				if (do_reload && !perms.init_exec)
					return { ok: false, code: 'PERMISSION_DENIED', error: 'Init script ' + FORKOP_INIT + ' is missing or not executable' };

				let uncommitted = check_forkop_uncommitted(req.args.ubus_rpc_session || '');
				if (uncommitted.has_changes)
					return { ok: false, code: 'UNCOMMITTED_CHANGES', error: 'Uncommitted UCI changes exist in Forkop; apply or revert them first', sources: uncommitted.sources };

				let job_id = req.args.job_id || '';
				let artifact = req.args.artifact || 'best.conf';
				let tunnel_id = req.args.tunnel_id || '';
				let override_ep = trim('' + (req.args.endpoint || ''));

				if (!safe_id(job_id) || !safe_id(artifact) || !match(tunnel_id, /^[A-Za-z0-9_]+$/))
					return { ok: false, code: 'INVALID_ARGS', error: 'Invalid job_id, artifact, or tunnel_id' };
				if (!(artifact in ['best.conf', 'best.json', 'best.yaml']))
					return { ok: false, code: 'UNSUPPORTED_FORMAT', error: 'Unsupported config artifact: ' + artifact };

				let jdir = JOBS_DIR + '/' + job_id;
				let meta = read_json_file(jdir + '/meta.json');
				if (!meta)
					return { ok: false, code: 'JOB_NOT_FOUND', error: 'Job not found' };
				if (!is_job_awg31(meta))
					return { ok: false, code: 'NOT_AWG31', error: 'Only awg31 scan results can be applied to Forkop WARP tunnels' };

				let content = fs.readfile(jdir + '/' + artifact);
				if (content == null)
					return { ok: false, code: 'ARTIFACT_NOT_FOUND', error: 'Generated config artifact not found: ' + artifact };

				let parsed = parse_awg31_config(content, meta.conf_type || 'native');
				if (!parsed.ok)
					return { ok: false, code: 'PARSE_ERROR', error: parsed.error };

				let data = parsed.data;
				if (length(override_ep) > 0) {
					let ep = split_endpoint_addr_port(override_ep);
					if (!ep)
						return { ok: false, code: 'INVALID_ENDPOINT', error: 'Invalid endpoint: ' + override_ep };
					data.address = ep.address;
					data.port = ep.port;
				}

				let verr = validate_forkop_awg31_data(data);
				if (verr)
					return { ok: false, code: 'VALIDATION_ERROR', error: verr };

				let c = uci.cursor();
				c.load('forkop');
				let t = c.get_all('forkop', tunnel_id);
				if (!t || t['.type'] != 'tunnel')
					return { ok: false, code: 'TUNNEL_NOT_FOUND', error: 'Forkop tunnel section not found: ' + tunnel_id };
				if (lc(trim('' + (t.kind || ''))) != 'warp')
					return { ok: false, code: 'NOT_WARP_TUNNEL', error: 'Selected tunnel is not a Cloudflare WARP tunnel' };
				let sec_id = trim('' + (t.section || ''));
				let parent_sec = length(sec_id) > 0 ? c.get_all('forkop', sec_id) : null;
				if (!parent_sec || parent_sec['.type'] != 'section')
					return { ok: false, code: 'SECTION_NOT_FOUND', error: 'Tunnel does not belong to a configured Forkop section' };

				// Snapshot only endpoint + awg31 options for rollback; auth options are never touched
				let snapshot = {};
				let managed_keys = ['warp_address', 'warp_port', 'warp_keepalive'];
				for (let k in FORKOP_AMNEZIA_ALL_KEYS)
					push(managed_keys, 'amnezia_' + k);
				for (let mk in managed_keys)
					snapshot[mk] = t[mk];

				c.set('forkop', tunnel_id, 'warp_address', data.address);
				c.set('forkop', tunnel_id, 'warp_port', sprintf('%d', data.port));
				if (length(data.keepalive) > 0)
					c.set('forkop', tunnel_id, 'warp_keepalive', data.keepalive);

				let applied_keys = [];
				let cleared_keys = [];
				for (let k in FORKOP_AMNEZIA_ALL_KEYS) {
					let opt = 'amnezia_' + k;
					if ((k in FORKOP_AMNEZIA_ONE_SIDED_KEYS) && data.amnezia[k] != null && length('' + data.amnezia[k]) > 0) {
						c.set('forkop', tunnel_id, opt, '' + data.amnezia[k]);
						push(applied_keys, opt);
					} else if (t[opt] != null) {
						c.delete('forkop', tunnel_id, opt);
						push(cleared_keys, opt);
					}
				}

				if (c.commit('forkop') == false)
					return { ok: false, code: 'UCI_COMMIT_FAILED', error: 'Failed to commit /etc/config/forkop' };

				let reloaded = false;
				let reload_output = '';
				if (do_reload) {
					let rp = fs.popen(FORKOP_INIT + ' reload 2>&1', 'r');
					if (!rp) {
						// Rollback
						for (let mk in managed_keys) {
							if (snapshot[mk] != null) c.set('forkop', tunnel_id, mk, snapshot[mk]);
							else c.delete('forkop', tunnel_id, mk);
						}
						c.commit('forkop');
						return { ok: false, code: 'RELOAD_FAILED', error: 'Failed to execute ' + FORKOP_INIT + ' reload; previous settings restored' };
					}
					reload_output = trim(rp.read('all') || '');
					let rrc = rp.close();
					if (rrc != 0) {
						for (let mk in managed_keys) {
							if (snapshot[mk] != null) c.set('forkop', tunnel_id, mk, snapshot[mk]);
							else c.delete('forkop', tunnel_id, mk);
						}
						c.commit('forkop');
						return {
							ok: false,
							code: 'RELOAD_FAILED',
							error: 'Forkop reload failed (exit ' + rrc + '); previous settings restored',
							output: reload_output
						};
					}
					reloaded = true;
				}

				// Best-effort refresh of Forkop state service over ubus
				let conn = ubus.connect();
				if (conn) {
					try { conn.call('forkop', 'refresh', {}); } catch (e) {}
					conn.disconnect();
				}

				app_log('info', sprintf('Applied awg31 settings to Forkop tunnel %s (%s:%d, reloaded=%s)',
					tunnel_id, data.address, data.port, reloaded ? 'yes' : 'no'));

				return {
					ok: true,
					tunnel_id: tunnel_id,
					address: data.address,
					port: data.port,
					applied_keys: applied_keys,
					cleared_keys: cleared_keys,
					reloaded: reloaded,
					reload_output: reload_output
				};
			}
		},

		get_app_log: {
			args: { tail_bytes: 32768 },
			call: function(req) {
				let cfg = get_uci_settings();
				let st = fs.stat(APP_LOG_PATH);
				let max_bytes = int(req.args.tail_bytes || 32768);
				if (max_bytes < 1024 || max_bytes > 131072) max_bytes = 32768;
				let content = '';
				let size = st ? int(st.size || 0) : 0;
				if (st && size > 0) {
					let f = fs.open(APP_LOG_PATH, 'r');
					if (f) {
						if (size > max_bytes) f.seek(size - max_bytes);
						content = f.read(max_bytes) || '';
						f.close();
					}
				}
				return {
					ok: true,
					log_level: cfg.log_level,
					path: APP_LOG_PATH,
					size: size,
					content: content
				};
			}
		},

		clear_app_log: {
			call: function() {
				fs.unlink(APP_LOG_PATH);
				return { ok: true };
			}
		},

		update_app: {
			call: function() {
				try {
					let upd = '/usr/libexec/warpscout/update-app.sh';
					if (!fs.stat(upd))
						return { ok: false, error: 'App updater helper not found' };
					app_log('info', 'Checking for luci-app-warpscout updates (current v' + APP_VERSION + ')');
					let p = fs.popen(upd + ' prepare ' + APP_VERSION + ' 2>&1', 'r');
					if (!p)
						return { ok: false, error: 'Failed to run updater helper' };
					let out = trim(p.read('all') || '');
					let rc = p.close();
					if (rc != 0) {
						app_log('error', 'App update prepare failed: ' + out);
						return { ok: false, error: out || 'Update check/download failed' };
					}
					let m_up = match(out, /UP_TO_DATE:([0-9]+\.[0-9]+\.[0-9]+)/);
					if (m_up) {
						app_log('info', 'luci-app-warpscout is already up to date (v' + m_up[1] + ')');
						return { ok: true, up_to_date: true, version: m_up[1] };
					}
					let m_rd = match(out, /READY:([0-9]+\.[0-9]+\.[0-9]+)/);
					if (!m_rd) {
						app_log('error', 'Unexpected updater output: ' + out);
						return { ok: false, error: out || 'Unexpected updater output' };
					}
					let target_ver = m_rd[1];
					fs.unlink('/tmp/warpscout/app-update.status');
					app_log('info', 'Applying luci-app-warpscout update to v' + target_ver);
					system(['sh', '-c', 'sleep 1; ' + upd + ' apply "$1" >/tmp/warpscout/app-update.log 2>&1 &', '_', target_ver]);
					return { ok: true, updating: true, version: target_ver, current_version: APP_VERSION };
				} catch (e) {
					app_log('error', 'Exception in update_app: ' + (e.message || e));
					return { ok: false, error: 'Internal error: ' + (e.message || e) };
				}
			}
		},

		update_app_status: {
			call: function() {
				let raw = fs.readfile('/tmp/warpscout/app-update.status');
				if (raw == null) {
					return { ok: true, state: 'pending', current_version: APP_VERSION };
				}
				let s = trim(raw);
				if (substr(s, 0, 3) == 'OK:') {
					return { ok: true, state: 'ok', version: substr(s, 3), current_version: APP_VERSION };
				}
				if (substr(s, 0, 4) == 'ERR:') {
					return { ok: true, state: 'error', error: substr(s, 4), current_version: APP_VERSION };
				}
				return { ok: true, state: 'pending', current_version: APP_VERSION };
			}
		}
	}
};
