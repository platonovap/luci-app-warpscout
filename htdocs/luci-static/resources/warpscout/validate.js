'use strict';
'require baseclass';

return baseclass.extend({
	tokenize: function(str) {
		if (typeof str !== 'string')
			return { error: _('Command must be a string') };
		if (/[\r\n\0]/.test(str))
			return { error: _('Control characters and newlines are not allowed') };
		var tokens = [];
		var cur = '';
		var inSq = false;
		var inDq = false;
		var hasToken = false;
		for (var i = 0; i < str.length; i++) {
			var ch = str.charAt(i);
			if (inSq) {
				if (ch === "'") inSq = false;
				else cur += ch;
			} else if (inDq) {
				if (ch === '"') inDq = false;
				else if (ch === '\\' && i + 1 < str.length) cur += str.charAt(++i);
				else cur += ch;
			} else {
				if (ch === ' ' || ch === '\t') {
					if (hasToken) {
						tokens.push(cur);
						cur = '';
						hasToken = false;
					}
				} else if (ch === "'") {
					inSq = true;
					hasToken = true;
				} else if (ch === '"') {
					inDq = true;
					hasToken = true;
				} else if (ch === '\\' && i + 1 < str.length) {
					cur += str.charAt(++i);
					hasToken = true;
				} else {
					cur += ch;
					hasToken = true;
				}
			}
		}
		if (inSq || inDq)
			return { error: _('Unterminated quote in command') };
		if (hasToken)
			tokens.push(cur);
		return { tokens: tokens };
	},

	isValidIPv4: function(ip) {
		var m = /^([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})$/.exec(ip);
		if (!m) return false;
		for (var i = 1; i <= 4; i++) {
			if (parseInt(m[i], 10) > 255) return false;
		}
		return true;
	},

	isValidIPv6: function(ip) {
		return ip.indexOf(':') >= 0 && /^[0-9a-fA-F:]+$/.test(ip);
	},

	isValidIP: function(ip) {
		return this.isValidIPv4(ip) || this.isValidIPv6(ip);
	},

	isValidHostname: function(h) {
		if (typeof h !== 'string' || h.length === 0 || h.length > 253) return false;
		if (h.charAt(0) === '-') return false;
		return /^[A-Za-z0-9._-]+$/.test(h) && h.indexOf('..') < 0;
	},

	validateParams: function(command, p) {
		var errors = [];
		var proto = p.proto || (command === 'find-sni' ? 'masque' : 'wg');
		var innerProto = p['inner-proto'] || 'wg';
		var isMasque = (proto === 'masque' || proto === 'masque-h2');
		var isAwg = (proto === 'awg' || proto === 'awg31');
		var isAwg31 = (proto === 'awg31' || innerProto === 'awg31');

		if (isMasque) {
			if (p.node || p.country || p['exclude-node'] || p['exclude-country'])
				errors.push(_('Node and country filters are not supported with MASQUE'));
			if (p['sweep-ports'])
				errors.push(_('-sweep-ports is not allowed with MASQUE'));
			if (p.through)
				errors.push(_('-through is not allowed with MASQUE'));
		}

		if (p['sweep-ports'] && p.port)
			errors.push(_('-sweep-ports cannot be used together with -port'));

		if (p['i1-sni'] && !p['gen-i1'])
			errors.push(_('-i1-sni requires -gen-i1'));
		if (p['gen-i1'] && p.i1)
			errors.push(_('-gen-i1 and -i1 cannot be used together'));

		if (p.jc !== undefined && p.jc !== '' && (parseInt(p.jc, 10) < 1 || parseInt(p.jc, 10) > 128))
			errors.push(_('-jc must be between 1 and 128'));
		if (p.jmin !== undefined && p.jmin !== '' && parseInt(p.jmin, 10) > 1280)
			errors.push(_('-jmin must be <= 1280'));
		if (p.jmax !== undefined && p.jmax !== '' && parseInt(p.jmax, 10) > 1280)
			errors.push(_('-jmax must be <= 1280'));
		if (p.jmin !== undefined && p.jmin !== '' && p.jmax !== undefined && p.jmax !== '' && parseInt(p.jmin, 10) > parseInt(p.jmax, 10))
			errors.push(_('-jmin must be <= -jmax'));

		if (p['tun-ping-count'] !== undefined && p['tun-ping-count'] !== '' && parseInt(p['tun-ping-count'], 10) < 5)
			errors.push(_('-tun-ping-count must be >= 5'));
		if (p['ping-target'] && !p['tun-ping'] && !p['tun-ping-count'])
			errors.push(_('-ping-target requires -P (-tun-ping)'));

		if (p.mtu !== undefined && p.mtu !== '' && (parseInt(p.mtu, 10) < 576 || parseInt(p.mtu, 10) > 1500))
			errors.push(_('-mtu must be between 576 and 1500'));
		if (p.port !== undefined && p.port !== '' && (parseInt(p.port, 10) < 0 || parseInt(p.port, 10) > 65535))
			errors.push(_('-port must be between 0 and 65535'));

		if (p['table-off'] && (p['conf-type'] === 'mihomo' || p['conf-type'] === 'mihomo-json'))
			errors.push(_('-table-off is incompatible with mihomo / mihomo-json'));

		if (p.dns && p['no-dns'])
			errors.push(_('-dns and -no-dns cannot be used together'));
		if (p.dns) {
			var ips = String(p.dns).split(',');
			for (var i = 0; i < ips.length; i++) {
				if (!this.isValidIP(ips[i].trim())) {
					errors.push(_('-dns must contain valid IP addresses only'));
					break;
				}
			}
		}

		if (p['inner-proto'] && !p.through)
			errors.push(_('-inner-proto requires -through'));

		if (p.target) {
			var items = String(p.target).split(',');
			var hasV4 = false, hasV6 = false;
			for (var j = 0; j < items.length; j++) {
				var s = items[j].trim();
				var parts = s.split('/');
				if (this.isValidIPv4(parts[0])) {
					hasV4 = true;
					if (parts.length === 2) {
						var prefix = parseInt(parts[1], 10);
						if (isNaN(prefix) || prefix < 20 || prefix > 32)
							errors.push(_('IPv4 CIDR in -target must be /20../32'));
					}
				} else if (this.isValidIPv6(parts[0])) {
					hasV6 = true;
				} else {
					errors.push(_('Invalid IP/CIDR in -target: ') + s);
				}
			}
			if (hasV4 && hasV6)
				errors.push(_('Cannot mix IPv4 and IPv6 in -target'));
		}

		if (isAwg31 && p.padding && !/^[0-9]+(-[0-9]+)?$/.test(p.padding))
			errors.push(_('-padding must be N or MIN-MAX'));

		if (command === 'scan' && !isAwg && (p['gen-junk'] || p['gen-i1']))
			errors.push(_('-gen-junk and -gen-i1 are only valid for awg / awg31'));

		return errors;
	}
});
