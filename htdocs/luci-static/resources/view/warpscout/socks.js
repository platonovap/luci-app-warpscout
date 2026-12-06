'use strict';
'require view';
'require ui';
'require poll';
'require warpscout.common as ws';
'require warpscout.clipboard as clip';

return view.extend({
	load: function() {
		return ws.rpc.getStatus();
	},

	render: function(status) {
		ws.injectStyles();
		var prefill = {};
		try {
			var raw = sessionStorage.getItem('warpscout_socks_prefill');
			if (raw) {
				sessionStorage.removeItem('warpscout_socks_prefill');
				prefill = JSON.parse(raw);
			}
		} catch (e) {}

		var container = E('div', { 'class': 'cbi-map' }, [
			E('h2', {}, _('Warpscout — SOCKS Test')),
			E('div', { 'class': 'cbi-map-descr' }, _('Start a temporary local SOCKS5 proxy through a WARP endpoint and verify exit connectivity.'))
		]);

		var epIn = E('input', { 'type': 'text', 'class': 'cbi-input-text', 'value': prefill.endpoint || '', 'placeholder': '162.159.192.1:2408' });
		var protoSel = E('select', { 'class': 'cbi-input-select' }, ['wg', 'awg', 'awg31', 'masque', 'masque-h2'].map(function(p) {
			return E('option', { 'value': p, 'selected': (prefill.proto || 'awg') === p ? 'selected' : null }, p);
		}));
		var portIn = E('input', { 'type': 'text', 'class': 'cbi-input-text', 'value': '1080' });
		var listenIn = E('input', { 'type': 'text', 'class': 'cbi-input-text', 'value': '127.0.0.1' });
		var genI1Sel = E('select', { 'class': 'cbi-input-select' }, ['', 'quic', 'dns', 'sip', 'stun', 'random'].map(function(x) {
			return E('option', { 'value': x }, x || _('(none)'));
		}));
		var sniIn = E('input', { 'type': 'text', 'class': 'cbi-input-text', 'placeholder': 'consumer-masque.cloudflareclient.com' });

		var logEl = E('pre', { 'class': 'ws-log', 'style': 'display:none; margin-top:10px;' });
		var testResultEl = E('div', { 'style': 'margin-top:10px;' });
		var activeSocksJob = (status && status.active_job && status.active_job.meta && status.active_job.meta.type === 'socks')
			? status.active_job.job_id : null;
		var isPolling = false;
		var offset = 0;

		var startBtn = E('button', { 'class': 'btn cbi-button-apply' }, _('Start SOCKS'));
		var stopBtn = E('button', { 'class': 'btn cbi-button-negative', 'style': 'display:none;' }, _('Stop SOCKS'));
		var testBtn = E('button', { 'class': 'btn cbi-button-action' }, _('Test Exit (ifconfig.co)'));
		var copyAddrBtn = E('button', { 'class': 'btn cbi-button-neutral' }, _('Copy Proxy Address'));

		function pollSocks() {
			if (!activeSocksJob) return Promise.resolve();
			return ws.rpc.getJob(activeSocksJob, offset).then(function(res) {
				if (!res || !res.ok) return;
				offset = res.next_offset || offset;
				if (res.data) {
					logEl.style.display = '';
					logEl.textContent += res.data;
				}
				if (res.stderr_tail && !res.data) {
					logEl.style.display = '';
					logEl.textContent = res.stderr_tail;
				}
				var st = res.status || {};
				var running = (st.state === 'running' || st.state === 'queued');
				startBtn.style.display = running ? 'none' : '';
				stopBtn.style.display = running ? '' : 'none';
				if (!running && isPolling) {
					isPolling = false;
					try { poll.remove(pollSocks); } catch (e) {}
				}
			});
		}

		function doStart() {
			var args = ['-p', protoSel.value, '-P', portIn.value.trim() || '1080', '-l', listenIn.value.trim() || '127.0.0.1'];
			if (epIn.value.trim()) args.push('-e', epIn.value.trim());
			if (genI1Sel.value && (protoSel.value === 'awg' || protoSel.value === 'awg31')) args.push('-gen-i1', genI1Sel.value);
			if (sniIn.value.trim() && (protoSel.value === 'masque' || protoSel.value === 'masque-h2')) args.push('-masque-sni', sniIn.value.trim());

			ws.rpc.start('socks', args, 'socks', 0, '').then(function(res) {
				if (!res || !res.ok) {
					ui.addNotification(null, E('p', {}, (res && res.error) || _('Failed to start SOCKS')), 'error');
					return;
				}
				activeSocksJob = res.job_id;
				offset = 0;
				logEl.textContent = '';
				logEl.style.display = '';
				pollSocks().then(function() {
					if (!isPolling) {
						isPolling = true;
						poll.add(pollSocks, 2);
					}
				});
			}).catch(function(err) {
				ui.addNotification(null, E('p', {}, _('RPC error: ') + (err && err.message ? err.message : String(err))), 'error');
			});
		}

		startBtn.addEventListener('click', function() {
			var listen = listenIn.value.trim() || '127.0.0.1';
			if (listen !== '127.0.0.1' && listen !== '::1') {
				ui.showModal(_('Non-loopback SOCKS warning'), [
					E('p', {}, _('Listening on %s exposes an unauthenticated SOCKS5 proxy. Firewall rules will NOT be modified automatically. Continue?').format(listen)),
					E('div', { 'class': 'right' }, [
						E('button', { 'class': 'btn cbi-button-neutral', 'click': ui.hideModal }, _('Cancel')),
						' ',
						E('button', { 'class': 'btn cbi-button-apply', 'click': function() { ui.hideModal(); doStart(); } }, _('Start anyway'))
					])
				]);
			} else {
				doStart();
			}
		});

		stopBtn.addEventListener('click', function() {
			if (!activeSocksJob) return;
			ws.rpc.stop(activeSocksJob).then(function() {
				ui.addNotification(null, E('p', {}, _('Stopping SOCKS proxy...')), 'info');
			});
		});

		copyAddrBtn.addEventListener('click', function() {
			var addr = 'socks5h://' + (listenIn.value.trim() || '127.0.0.1') + ':' + (portIn.value.trim() || '1080');
			clip.copy(addr, _('Proxy Address'));
		});

		testBtn.addEventListener('click', function() {
			var port = parseInt(portIn.value.trim() || '1080', 10);
			testResultEl.innerHTML = '<p>' + _('Testing...') + '</p>';
			ws.rpc.socksTest(port).then(function(res) {
				testResultEl.innerHTML = '';
				if (res && res.missing_curl) {
					testResultEl.appendChild(E('div', { 'class': 'alert-message warning' }, [
						E('p', {}, _('curl is not installed on the router. Install curl (opkg install curl / apk add curl) or run from a client:')),
						E('div', { 'class': 'ws-cmd' }, 'curl -x socks5h://127.0.0.1:' + port + ' https://ifconfig.co/json')
					]));
				} else if (res && res.ok) {
					testResultEl.appendChild(E('pre', { 'class': 'ws-log' }, res.output));
				} else {
					testResultEl.appendChild(E('div', { 'class': 'alert-message error' }, (res && (res.output || res.error)) || _('Test failed')));
				}
			});
		});

		container.appendChild(E('div', { 'class': 'cbi-section' }, [
			E('div', { 'class': 'cbi-value' }, [E('label', { 'class': 'cbi-value-title' }, _('Endpoint (-e)')), E('div', { 'class': 'cbi-value-field' }, epIn)]),
			E('div', { 'class': 'cbi-value' }, [E('label', { 'class': 'cbi-value-title' }, _('Protocol (-p)')), E('div', { 'class': 'cbi-value-field' }, protoSel)]),
			E('div', { 'class': 'cbi-value' }, [E('label', { 'class': 'cbi-value-title' }, _('Port (-P)')), E('div', { 'class': 'cbi-value-field' }, portIn)]),
			E('div', { 'class': 'cbi-value' }, [E('label', { 'class': 'cbi-value-title' }, _('Listen Address (-l)')), E('div', { 'class': 'cbi-value-field' }, listenIn)]),
			E('div', { 'class': 'cbi-value' }, [E('label', { 'class': 'cbi-value-title' }, '-gen-i1 (AWG)'), E('div', { 'class': 'cbi-value-field' }, genI1Sel)]),
			E('div', { 'class': 'cbi-value' }, [E('label', { 'class': 'cbi-value-title' }, '-masque-sni (MASQUE)'), E('div', { 'class': 'cbi-value-field' }, sniIn)]),
			E('div', { 'class': 'ws-actions', 'style': 'margin-top:10px;' }, [startBtn, stopBtn, testBtn, copyAddrBtn]),
			testResultEl,
			logEl
		]));

		if (activeSocksJob) {
			pollSocks().then(function() {
				if (!isPolling) {
					isPolling = true;
					poll.add(pollSocks, 2);
				}
			});
		}

		return container;
	},

	handleSaveApply: null,
	handleSave: null,
	handleReset: null
});
