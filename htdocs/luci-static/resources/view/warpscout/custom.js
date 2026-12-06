'use strict';
'require view';
'require ui';
'require network';
'require warpscout.common as ws';
'require warpscout.validate as val';
'require warpscout.clipboard as clip';

return view.extend({
	load: function() {
		return network.getDevices().catch(function() { return []; });
	},

	render: function(devices) {
		ws.injectStyles();
		var ifaces = (devices || []).map(function(d) { return d.getName ? d.getName() : d.name; }).filter(Boolean);

		var state = {
			command: 'scan',
			proto: 'awg',
			jt: '',
			n: '',
			f: false,
			'tun-ping': true,
			'ping-target': '',
			'tun-ping-count': '',
			speed: false,
			port: '',
			'sweep-ports': '',
			node: '',
			country: '',
			'exclude-node': '',
			'exclude-country': '',
			'best-by': '',
			'gen-junk': false,
			'gen-i1': '',
			'i1-sni': '',
			jc: '',
			jmin: '',
			jmax: '',
			i1: '',
			padding: '',
			'rekey-after': '',
			'rekey-timeout': '',
			'reject-after': '',
			'keepalive-timeout': '',
			'max-handshakes': '',
			'disable-cookies': false,
			'random-trailers': true,
			'masque-sni': '',
			'masque-attempts': '',
			through: '',
			'inner-proto': '',
			'conf-type': 'native',
			'table-off': false,
			mtu: '',
			dns: '',
			'no-dns': false,
			t: '',
			'6': false,
			target: '',
			I: '',
			threshold: '',
			gomemlimit: '',
			timeout: '',
			advancedMode: false,
			rawArgs: ''
		};

		// Restore cloned state if present
		var cloneRaw = sessionStorage.getItem('warpscout_clone');
		if (cloneRaw) {
			sessionStorage.removeItem('warpscout_clone');
			try {
				var c = JSON.parse(cloneRaw);
				if (c.command) state.command = c.command;
				if (c.proto) state.proto = c.proto;
				if (c.params) {
					for (var pk in c.params) state[pk] = c.params[pk];
				}
				if (c.args) {
					var tok = val.tokenize(c.args);
					if (tok.tokens) {
						for (var ti = 0; ti < tok.tokens.length; ti++) {
							var tk = tok.tokens[ti];
							if (tk === '-p' || tk === '-proto') state.proto = tok.tokens[++ti] || state.proto;
							else if (tk === '-P' || tk === '-tun-ping') state['tun-ping'] = true;
							else if (tk === '-f' || tk === '-full') state.f = true;
							else if (tk === '-6' || tk === '-ipv6') state['6'] = true;
							else if (tk === '-speed') state.speed = true;
							else if (tk === '-gen-junk') state['gen-junk'] = true;
							else if (tk === '-disable-cookies') state['disable-cookies'] = true;
							else if (tk === '-random-trailers=false') state['random-trailers'] = false;
							else if (tk === '-table-off') state['table-off'] = true;
							else if (tk === '-no-dns') state['no-dns'] = true;
							else if (tk.charAt(0) === '-') {
								var fn = tk.replace(/^--?/, '');
								if (ti + 1 < tok.tokens.length) state[fn] = tok.tokens[++ti];
							}
						}
					}
				}
			} catch (e) {}
		}

		var container = E('div', { 'class': 'cbi-map' }, [
			E('h2', {}, _('Warpscout — Custom Template')),
			E('div', { 'class': 'cbi-map-descr' }, _('Build a custom warpscout command with live validation, save as template, or export/import JSON.'))
		]);

		// Datalists
		var dlNodes = E('datalist', { 'id': 'ws-nodes-list' }, ['DME', 'FRA', 'ARN', 'HEL', 'AMS'].map(function(x) { return E('option', { 'value': x }); }));
		var dlCountries = E('datalist', { 'id': 'ws-countries-list' }, ['RU', 'DE', 'NL', 'SE', 'FI'].map(function(x) { return E('option', { 'value': x }); }));
		var dlIfaces = E('datalist', { 'id': 'ws-ifaces-list' }, ifaces.map(function(x) { return E('option', { 'value': x }); }));
		var dlSni = E('datalist', { 'id': 'ws-sni-list' }, ['www.apple.com', 'cloudflare.com', 'www.microsoft.com', 'cdn.cloudflare.net'].map(function(x) { return E('option', { 'value': x }); }));
		container.appendChild(dlNodes);
		container.appendChild(dlCountries);
		container.appendChild(dlIfaces);
		container.appendChild(dlSni);

		var previewEl = E('div', { 'class': 'ws-cmd', 'style': 'margin:10px 0;' });
		var errorsEl = E('div', { 'class': 'alert-message warning', 'style': 'display:none;' });
		var fieldControls = {};

		function buildArgsArray() {
			if (state.advancedMode) {
				var tok = val.tokenize(state.rawArgs || '');
				return tok.tokens || [];
			}
			var args = [];
			if (state.command === 'scan' || state.command === 'find-sni') {
				args.push('-p', state.proto);
			}
			if (state.command === 'scan') {
				if (state['tun-ping']) args.push('-P');
				if (state['ping-target']) args.push('-ping-target', state['ping-target']);
				if (state['tun-ping-count']) args.push('-tun-ping-count', state['tun-ping-count']);
				if (state.speed) args.push('-speed');
				if (state.f) args.push('-f');
				if (state.jt) args.push('-jt', state.jt);
				if (state.n) args.push('-n', state.n);
				if (state.port) args.push('-port', state.port);
				if (state['sweep-ports']) args.push('-sweep-ports', state['sweep-ports']);
				if (state.node) args.push('-node', state.node);
				if (state.country) args.push('-country', state.country);
				if (state['exclude-node']) args.push('-exclude-node', state['exclude-node']);
				if (state['exclude-country']) args.push('-exclude-country', state['exclude-country']);
				if (state['best-by']) args.push('-best-by', state['best-by']);
				if (state['conf-type'] && state['conf-type'] !== 'native') args.push('-conf-type', state['conf-type']);
				if (state['table-off']) args.push('-table-off');
				if (state.mtu) args.push('-mtu', state.mtu);
				if (state.dns) args.push('-dns', state.dns);
				if (state['no-dns']) args.push('-no-dns');
				if (state.through) args.push('-through', state.through);
				if (state['inner-proto']) args.push('-inner-proto', state['inner-proto']);
			}
			if (state.command === 'find-junk' || state.command === 'find-sni') {
				if (state.jt) args.push('-jt', state.jt);
				if (state.threshold) args.push('-threshold', state.threshold);
			}
			if (state.command === 'find-junk' && state.n) args.push('-n', state.n);
			if (state.command === 'find-sni' && state['masque-attempts']) args.push('-masque-attempts', state['masque-attempts']);

			var isAwg = (state.proto === 'awg' || state.proto === 'awg31');
			var isAwg31 = (state.proto === 'awg31' || state['inner-proto'] === 'awg31');
			var isMasque = (state.proto === 'masque' || state.proto === 'masque-h2');

			if ((state.command === 'scan' && isAwg) || state.command === 'find-junk') {
				if (state.command === 'scan' && state['gen-junk']) args.push('-gen-junk');
				if (state['gen-i1']) args.push('-gen-i1', state['gen-i1']);
				if (state['i1-sni']) args.push('-i1-sni', state['i1-sni']);
				if (state.i1) args.push('-i1', state.i1);
			}
			if (state.command === 'scan' && isAwg) {
				if (state.jc) args.push('-jc', state.jc);
				if (state.jmin) args.push('-jmin', state.jmin);
				if (state.jmax) args.push('-jmax', state.jmax);
			}
			if (state.command === 'scan' && isAwg31) {
				if (state.padding) args.push('-padding', state.padding);
				if (state['rekey-after']) args.push('-rekey-after', state['rekey-after']);
				if (state['rekey-timeout']) args.push('-rekey-timeout', state['rekey-timeout']);
				if (state['reject-after']) args.push('-reject-after', state['reject-after']);
				if (state['keepalive-timeout']) args.push('-keepalive-timeout', state['keepalive-timeout']);
				if (state['max-handshakes']) args.push('-max-handshakes', state['max-handshakes']);
				if (state['disable-cookies']) args.push('-disable-cookies');
				if (state['random-trailers'] === false) args.push('-random-trailers=false');
			}
			if ((state.command === 'scan' && isMasque) || state.command === 'find-sni') {
				if (state.command === 'scan' && state['masque-sni']) args.push('-masque-sni', state['masque-sni']);
				if (state['masque-attempts']) args.push('-masque-attempts', state['masque-attempts']);
			}

			// Network flags
			if (state.t) args.push('-t', state.t);
			if (state['6']) args.push('-6');
			if (state.target) args.push('-target', state.target);
			if (state.I) args.push('-I', state.I);

			return args;
		}

		function refreshUI() {
			var isScan = state.command === 'scan';
			var isMasque = (state.proto === 'masque' || state.proto === 'masque-h2');
			var isAwg = (state.proto === 'awg' || state.proto === 'awg31');
			var isAwg31 = (state.proto === 'awg31' || state['inner-proto'] === 'awg31');

			function setDisabled(key, dis, reason) {
				var el = fieldControls[key];
				if (!el) return;
				el.input.disabled = !!dis;
				el.row.style.opacity = dis ? '0.55' : '1';
				if (el.reason) el.reason.textContent = dis && reason ? reason : '';
			}

			setDisabled('node', !isScan || isMasque, _('Not supported for MASQUE'));
			setDisabled('country', !isScan || isMasque, _('Not supported for MASQUE'));
			setDisabled('exclude-node', !isScan || isMasque, _('Not supported for MASQUE'));
			setDisabled('exclude-country', !isScan || isMasque, _('Not supported for MASQUE'));
			setDisabled('sweep-ports', !isScan || isMasque || !!state.port, isMasque ? _('Not allowed with MASQUE') : _('Conflicts with -port'));
			setDisabled('through', !isScan || isMasque, _('Not allowed with MASQUE'));
			setDisabled('inner-proto', !isScan || isMasque || !state.through, _('Requires -through'));

			setDisabled('gen-junk', !isScan || !isAwg, _('Only for awg / awg31'));
			setDisabled('gen-i1', (!isScan && state.command !== 'find-junk') || (!isAwg && isScan) || !!state.i1, state.i1 ? _('Conflicts with -i1') : _('Only for awg / awg31'));
			setDisabled('i1-sni', !state['gen-i1'], _('Requires -gen-i1'));
			setDisabled('i1', (!isScan && state.command !== 'find-junk') || (!isAwg && isScan) || !!state['gen-i1'], state['gen-i1'] ? _('Conflicts with -gen-i1') : _('Only for awg / awg31'));
			setDisabled('jc', !isScan || !isAwg, _('Only for awg / awg31'));
			setDisabled('jmin', !isScan || !isAwg, _('Only for awg / awg31'));
			setDisabled('jmax', !isScan || !isAwg, _('Only for awg / awg31'));

			['padding', 'rekey-after', 'rekey-timeout', 'reject-after', 'keepalive-timeout', 'max-handshakes', 'disable-cookies', 'random-trailers'].forEach(function(k) {
				setDisabled(k, !isScan || !isAwg31, _('Only for awg31'));
			});

			setDisabled('masque-sni', !isScan || !isMasque, _('Only for MASQUE'));
			setDisabled('masque-attempts', (!isScan || !isMasque) && state.command !== 'find-sni', _('Only for MASQUE'));
			setDisabled('ping-target', !isScan || (!state['tun-ping'] && !state['tun-ping-count']), _('Requires -P (-tun-ping)'));
			setDisabled('table-off', !isScan || state['conf-type'] === 'mihomo' || state['conf-type'] === 'mihomo-json', _('Incompatible with mihomo'));
			setDisabled('dns', !isScan || state['no-dns'], _('Conflicts with -no-dns'));
			setDisabled('no-dns', !isScan || !!state.dns, _('Conflicts with -dns'));
			setDisabled('threshold', state.command !== 'find-junk' && state.command !== 'find-sni', _('Only for find-junk / find-sni'));

			var args = buildArgsArray();
			previewEl.textContent = 'warpscout ' + state.command + (args.length ? ' ' + args.join(' ') : '');

			var errs = state.advancedMode ? [] : val.validateParams(state.command, state);
			if (errs.length > 0) {
				errorsEl.style.display = '';
				errorsEl.innerHTML = errs.map(function(e) { return '<div>' + e + '</div>'; }).join('');
			} else {
				errorsEl.style.display = 'none';
			}
		}

		function makeField(key, label, type, opts) {
			opts = opts || {};
			var input;
			if (type === 'select') {
				input = E('select', { 'class': 'cbi-input-select' }, (opts.options || []).map(function(o) {
					return E('option', { 'value': o.value, 'selected': state[key] === o.value ? 'selected' : null }, o.label);
				}));
				input.addEventListener('change', function() { state[key] = input.value; refreshUI(); });
			} else if (type === 'checkbox') {
				input = E('input', { 'type': 'checkbox', 'checked': state[key] ? 'checked' : null });
				input.addEventListener('change', function() { state[key] = input.checked; refreshUI(); });
			} else {
				input = E('input', {
					'type': 'text',
					'class': 'cbi-input-text',
					'value': state[key] || '',
					'placeholder': opts.placeholder || '',
					'list': opts.list || null
				});
				input.addEventListener('input', function() { state[key] = input.value.trim(); refreshUI(); });
			}
			var reasonEl = E('div', { 'style': 'color:#dc3545; font-size:0.85em;' });
			var row = E('div', { 'class': 'cbi-value' }, [
				E('label', { 'class': 'cbi-value-title' }, label),
				E('div', { 'class': 'cbi-value-field' }, [
					input,
					opts.help ? E('div', { 'class': 'cbi-value-description' }, opts.help) : null,
					reasonEl
				].filter(Boolean))
			]);
			fieldControls[key] = { row: row, input: input, reason: reasonEl };
			return row;
		}

		function makeGroup(title, rows) {
			return E('div', { 'class': 'cbi-section' }, [E('h3', {}, title)].concat(rows));
		}

		// Preview & Actions Bar
		var actionBar = E('div', { 'class': 'cbi-section' }, [
			E('h3', {}, _('Command Preview')),
			previewEl,
			errorsEl,
			E('div', { 'class': 'ws-actions' }, [
				E('button', {
					'class': 'btn cbi-button-action',
					'click': function() {
						ws.rpc.validate(state.command, buildArgsArray()).then(function(res) {
							if (res && res.valid) {
								ui.addNotification(null, E('p', {}, _('Validation passed.')), 'info');
							} else {
								var msg = (res && res.errors || []).map(function(e) { return e.message; }).join('; ');
								ui.addNotification(null, E('p', {}, _('Validation failed: ') + msg), 'error');
							}
						}).catch(function(err) {
							ui.addNotification(null, E('p', {}, _('RPC error: ') + (err && err.message ? err.message : String(err))), 'error');
						});
					}
				}, _('Validate')),
				E('button', {
					'class': 'btn cbi-button-apply',
					'click': function() {
						ws.rpc.start(state.command, buildArgsArray(), 'custom', parseInt(state.timeout || 0, 10), state.gomemlimit || '').then(function(res) {
							if (res && res.ok) {
								window.location.href = L.url('admin/services/warpscout/overview');
							} else {
								ui.addNotification(null, E('p', {}, _('Failed to start: ') + ((res && res.error) || 'unknown')), 'error');
							}
						}).catch(function(err) {
							ui.addNotification(null, E('p', {}, _('RPC error: ') + (err && err.message ? err.message : String(err))), 'error');
						});
					}
				}, _('Run')),
				E('button', {
					'class': 'btn cbi-button-neutral',
					'click': function() { clip.copy(previewEl.textContent, _('Command')); }
				}, _('Copy')),
				E('button', {
					'class': 'btn cbi-button-neutral',
					'click': function() {
						var nameIn = E('input', { 'type': 'text', 'class': 'cbi-input-text', 'placeholder': _('My Template') });
						var descIn = E('input', { 'type': 'text', 'class': 'cbi-input-text', 'placeholder': _('Optional description') });
						ui.showModal(_('Save Template'), [
							E('div', { 'class': 'cbi-value' }, [E('label', { 'class': 'cbi-value-title' }, _('Name')), E('div', { 'class': 'cbi-value-field' }, nameIn)]),
							E('div', { 'class': 'cbi-value' }, [E('label', { 'class': 'cbi-value-title' }, _('Description')), E('div', { 'class': 'cbi-value-field' }, descIn)]),
							E('div', { 'class': 'right' }, [
								E('button', { 'class': 'btn cbi-button-neutral', 'click': ui.hideModal }, _('Cancel')),
								' ',
								E('button', {
									'class': 'btn cbi-button-apply',
									'click': function() {
										var id = 'tpl_' + Date.now();
										ws.rpc.saveTemplate(id, nameIn.value || id, descIn.value || '', state.command, buildArgsArray().join(' ')).then(function(r) {
											ui.hideModal();
											if (r && r.ok) ui.addNotification(null, E('p', {}, _('Template saved.')), 'info');
											else ui.addNotification(null, E('p', {}, _('Error: ') + ((r && r.error) || 'failed')), 'error');
										});
									}
								}, _('Save'))
							])
						]);
					}
				}, _('Save Template')),
				E('button', {
					'class': 'btn cbi-button-neutral',
					'click': function() {
						ws.downloadBlob('warpscout-template.json', JSON.stringify({ command: state.command, args: buildArgsArray() }, null, 2));
					}
				}, _('Export JSON')),
				E('button', {
					'class': 'btn cbi-button-neutral',
					'click': function() {
						var ta = E('textarea', { 'class': 'cbi-input-textarea', 'rows': '6', 'style': 'width:100%; font-family:monospace;' });
						ui.showModal(_('Import Template JSON'), [
							ta,
							E('div', { 'class': 'right' }, [
								E('button', { 'class': 'btn cbi-button-neutral', 'click': ui.hideModal }, _('Cancel')),
								' ',
								E('button', {
									'class': 'btn cbi-button-apply',
									'click': function() {
										try {
											var obj = JSON.parse(ta.value);
											sessionStorage.setItem('warpscout_clone', JSON.stringify({ command: obj.command || 'scan', args: Array.isArray(obj.args) ? obj.args.join(' ') : (obj.args || '') }));
											window.location.reload();
										} catch (e) {
											ui.addNotification(null, E('p', {}, _('Invalid JSON')), 'error');
										}
									}
								}, _('Import'))
							])
						]);
					}
				}, _('Import JSON')),
				E('button', {
					'class': 'btn cbi-button-reset',
					'click': function() { window.location.reload(); }
				}, _('Reset to defaults'))
			])
		]);
		container.appendChild(actionBar);

		container.appendChild(makeGroup(_('Command & Protocol'), [
			makeField('command', _('Subcommand'), 'select', {
				options: [
					{ value: 'scan', label: 'scan' },
					{ value: 'find-junk', label: 'find-junk' },
					{ value: 'find-sni', label: 'find-sni' }
				]
			}),
			makeField('proto', '-p / -proto', 'select', {
				options: [
					{ value: 'wg', label: 'wg (WireGuard)' },
					{ value: 'awg', label: 'awg (AmneziaWG)' },
					{ value: 'awg31', label: 'awg31 (AmneziaWG 3.1)' },
					{ value: 'masque', label: 'masque (QUIC)' },
					{ value: 'masque-h2', label: 'masque-h2 (TCP)' }
				],
				help: _('Default: wg. Note: awg31 requires client support (e.g. mihomo >= 1.19.34).')
			})
		]));

		container.appendChild(makeGroup(_('Tuning'), [
			makeField('tun-ping', '-P / -tun-ping', 'checkbox', { help: _('Measure in-tunnel RTT & packet loss; catches mid-stream DPI teardown.') }),
			makeField('ping-target', '-ping-target', 'text', { placeholder: '1.1.1.1', help: _('IP or hostname without port/URL. Requires -P.') }),
			makeField('tun-ping-count', '-tun-ping-count', 'text', { placeholder: '5', help: _('Echoes per durability burst (>= 5, implies -P).') }),
			makeField('speed', '-speed', 'checkbox', { help: _('Download speed test on picked endpoints (slow; does not change ranking).') }),
			makeField('jt', '-jt / -tunnel-jobs', 'text', { placeholder: '10', help: _('Concurrent tunnel workers (default 10; use 4 on low-RAM routers).') }),
			makeField('n', '-n / -sample', 'text', { placeholder: '5', help: _('Addresses to sample per subnet (>= 1, default 5).') }),
			makeField('f', '-f / -full', 'checkbox', { help: _('Scan all 256 addresses per subnet (slow).') }),
			makeField('port', '-port', 'text', { placeholder: '2408', help: _('Probe only this port (0..65535).') }),
			makeField('sweep-ports', '-sweep-ports', 'select', { options: [{ value: '', label: _('(default)') }, { value: 'open', label: 'open' }, { value: 'all', label: 'all' }], help: _('Not allowed with MASQUE or -port.') }),
			makeField('threshold', '-threshold', 'text', { placeholder: '95', help: _('Success threshold 1..100 for find-junk / find-sni.') })
		]));

		container.appendChild(makeGroup(_('Filters (node-level)'), [
			makeField('node', '-node', 'text', { placeholder: 'FRA,AMS', list: 'ws-nodes-list', help: _('Include only these IATA node codes.') }),
			makeField('country', '-country', 'text', { placeholder: 'DE,NL', list: 'ws-countries-list', help: _('Include only nodes in these countries (filters node_country, not seen_as).') }),
			makeField('exclude-node', '-exclude-node', 'text', { placeholder: 'DME', list: 'ws-nodes-list', help: _('Exclude these IATA node codes.') }),
			makeField('exclude-country', '-exclude-country', 'text', { placeholder: 'RU', list: 'ws-countries-list', help: _('Exclude nodes in these countries (unknown nodes are kept).') }),
			makeField('best-by', '-best-by', 'select', { options: [{ value: '', label: 'ping (default)' }, { value: 'speed', label: 'speed' }], help: _('Ranking metric for -best.') })
		]));

		container.appendChild(makeGroup('AmneziaWG', [
			makeField('gen-junk', '-gen-junk', 'checkbox', { help: _('Generate random junk parameters.') }),
			makeField('gen-i1', '-gen-i1', 'select', { options: [{ value: '', label: _('(none)') }, { value: 'quic', label: 'quic' }, { value: 'dns', label: 'dns' }, { value: 'sip', label: 'sip' }, { value: 'stun', label: 'stun' }, { value: 'random', label: 'random' }] }),
			makeField('i1-sni', '-i1-sni', 'text', { placeholder: 'www.apple.com', list: 'ws-sni-list', help: _('SNI hostname for -gen-i1.') }),
			makeField('i1', '-i1', 'text', { placeholder: '<b 0x...> or none', help: _('Explicit I1 signature packet (incompatible with -gen-i1).') }),
			makeField('jc', '-jc', 'text', { placeholder: '6', help: _('Junk packet count (1..128).') }),
			makeField('jmin', '-jmin', 'text', { placeholder: '10', help: _('Min junk packet size (<= jmax <= 1280).') }),
			makeField('jmax', '-jmax', 'text', { placeholder: '50', help: _('Max junk packet size (<= 1280).') })
		]));

		container.appendChild(makeGroup('AmneziaWG 3.1', [
			makeField('padding', '-padding', 'text', { placeholder: '16-128', help: _('N or MIN-MAX (recommended up to 128).') }),
			makeField('rekey-after', '-rekey-after', 'text', { placeholder: '120', help: _('N or MIN-MAX seconds.') }),
			makeField('rekey-timeout', '-rekey-timeout', 'text', { placeholder: '5', help: _('N or MIN-MAX seconds.') }),
			makeField('reject-after', '-reject-after', 'text', { placeholder: '180', help: _('N or MIN-MAX seconds (>= rekey-after).') }),
			makeField('keepalive-timeout', '-keepalive-timeout', 'text', { placeholder: '10', help: _('N or MIN-MAX seconds.') }),
			makeField('max-handshakes', '-max-handshakes', 'text', { placeholder: '10', help: _('N or MIN-MAX.') }),
			makeField('disable-cookies', '-disable-cookies', 'checkbox'),
			makeField('random-trailers', '-random-trailers', 'checkbox', { help: _('Enabled by default in awg31; uncheck to pass -random-trailers=false.') })
		]));

		container.appendChild(makeGroup('MASQUE & WARP-in-WARP', [
			makeField('masque-sni', '-masque-sni', 'text', { placeholder: 'consumer-masque.cloudflareclient.com', list: 'ws-sni-list' }),
			makeField('masque-attempts', '-masque-attempts', 'text', { placeholder: '3', help: _('Attempts >= 1.') }),
			makeField('through', '-through', 'text', { placeholder: '162.159.192.1:2408', help: _('Outer endpoint IP or ip:port for WARP-in-WARP.') }),
			makeField('inner-proto', '-inner-proto', 'select', { options: [{ value: '', label: '(wg)' }, { value: 'wg', label: 'wg' }, { value: 'awg', label: 'awg' }, { value: 'awg31', label: 'awg31' }] })
		]));

		container.appendChild(makeGroup(_('Config Output, Network & Advanced'), [
			makeField('conf-type', '-conf-type', 'select', { options: [{ value: 'native', label: 'native' }, { value: 'mihomo', label: 'mihomo' }, { value: 'mihomo-json', label: 'mihomo-json' }] }),
			makeField('table-off', '-table-off', 'checkbox', { help: _('Add Table = off in native config.') }),
			makeField('mtu', '-mtu', 'text', { placeholder: '1280', help: _('576..1500.') }),
			makeField('dns', '-dns', 'text', { placeholder: '1.1.1.1,8.8.8.8', help: _('Comma-separated IP addresses.') }),
			makeField('no-dns', '-no-dns', 'checkbox'),
			makeField('t', '-t / -timeout', 'text', { placeholder: '2', help: _('Per-request timeout in seconds.') }),
			makeField('6', '-6 / -ipv6', 'checkbox', { help: _('Use IPv6 endpoint pools.') }),
			makeField('target', '-target', 'text', { placeholder: '162.159.192.0/24', help: _('IPs or CIDRs (IPv4 >= /20, do not mix IPv4 & IPv6).') }),
			makeField('I', '-I / -interface', 'text', { placeholder: 'eth0', list: 'ws-ifaces-list', help: _('Bind to specific network interface.') }),
			makeField('gomemlimit', 'GOMEMLIMIT', 'text', { placeholder: '32MiB', help: _('Override Go memory limit (e.g. 16MiB, 32MiB).') }),
			makeField('timeout', _('Task Timeout (sec)'), 'text', { placeholder: '900', help: _('Override max execution time (0 = default).') }),
			makeField('advancedMode', _('Advanced Mode (raw args)'), 'checkbox', { help: _('Enter raw CLI arguments directly (same validation applies, no shell).') }),
			makeField('rawArgs', _('Raw Arguments'), 'text', { placeholder: '-p awg -P -exclude-country RU' })
		]));

		refreshUI();
		return container;
	},

	handleSaveApply: null,
	handleSave: null,
	handleReset: null
});
