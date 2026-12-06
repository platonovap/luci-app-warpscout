'use strict';
'require view';
'require ui';
'require uci';
'require warpscout.common as ws';
'require warpscout.clipboard as clip';

return view.extend({
	load: function() {
		return Promise.all([
			ws.rpc.getStatus(),
			ws.rpc.accountInfo(),
			ws.rpc.listConfigs(),
			uci.load('warpscout')
		]);
	},

	render: function(data) {
		ws.injectStyles();
		var status = data[0] || {};
		var acc = data[1] || {};
		var configs = (data[2] && data[2].configs) || [];

		var container = E('div', { 'class': 'cbi-map' }, [
			E('h2', {}, _('Warpscout — Account, Settings & Diagnostics')),
			E('div', { 'class': 'cbi-map-descr' }, _('Manage WARP account, saved configs, runtime limits, binary updates, and system diagnostics.'))
		]);

		// 1. Account Section
		var proxyIn = E('input', { 'type': 'text', 'class': 'cbi-input-text', 'placeholder': 'socks5://127.0.0.1:1080' });
		var relayIn = E('input', { 'type': 'text', 'class': 'cbi-input-text', 'placeholder': 'https://... or none' });
		var genI1Sel = E('select', { 'class': 'cbi-input-select' }, ['', 'quic', 'dns', 'sip', 'stun', 'random'].map(function(x) {
			return E('option', { 'value': x }, x || _('(none)'));
		}));

		function runRegister(fresh) {
			var args = [];
			if (fresh) args.push('-fresh');
			if (proxyIn.value.trim()) args.push('-proxy', proxyIn.value.trim());
			if (relayIn.value.trim()) args.push('-relay', relayIn.value.trim());
			if (genI1Sel.value) args.push('-gen-i1', genI1Sel.value);
			ws.rpc.start('register', args, 'register', 0, '').then(function(res) {
				if (res && res.ok) window.location.href = L.url('admin/services/warpscout/overview');
				else ui.addNotification(null, E('p', {}, (res && res.error) || 'Registration failed to start'), 'error');
			});
		}

		var accActs = [
			E('button', { 'class': 'btn cbi-button-apply', 'click': function() { runRegister(false); } }, acc.exists ? _('Rotate Keys (register)') : _('Register Account')),
			E('button', {
				'class': 'btn cbi-button-negative',
				'click': function() {
					ui.showModal(_('Confirm New Account (-fresh)'), [
						E('p', {}, _('This will overwrite the existing WARP account with a brand new one. Continue?')),
						E('div', { 'class': 'right' }, [
							E('button', { 'class': 'btn cbi-button-neutral', 'click': ui.hideModal }, _('Cancel')),
							' ',
							E('button', { 'class': 'btn cbi-button-negative', 'click': function() { ui.hideModal(); runRegister(true); } }, _('Create New Account'))
						])
					]);
				}
			}, _('New Account (-fresh)')),
			E('button', {
				'class': 'btn cbi-button-neutral',
				'disabled': acc.exists ? null : true,
				'click': function() {
					ui.showModal(_('Backup Account (Secrets!)'), [
						E('p', {}, _('The account file contains private keys and tokens. Keep it secure.')),
						E('div', { 'class': 'right' }, [
							E('button', { 'class': 'btn cbi-button-neutral', 'click': ui.hideModal }, _('Cancel')),
							' ',
							E('button', {
								'class': 'btn cbi-button-apply',
								'click': function() {
									ws.rpc.accountBackup().then(function(r) {
										ui.hideModal();
										if (r && r.ok) ws.downloadBlob('warpscout-account.json', r.content);
									});
								}
							}, _('Download JSON'))
						])
					]);
				}
			}, _('Backup')),
			E('button', {
				'class': 'btn cbi-button-neutral',
				'click': function() {
					var ta = E('textarea', { 'class': 'cbi-input-textarea', 'rows': '6', 'style': 'width:100%; font-family:monospace;' });
					ui.showModal(_('Restore Account JSON'), [
						E('p', {}, _('Paste contents of warpscout-account.json:')),
						ta,
						E('div', { 'class': 'right' }, [
							E('button', { 'class': 'btn cbi-button-neutral', 'click': ui.hideModal }, _('Cancel')),
							' ',
							E('button', {
								'class': 'btn cbi-button-apply',
								'click': function() {
									ws.rpc.accountRestore(ta.value).then(function(r) {
										ui.hideModal();
										if (r && r.ok) { ui.addNotification(null, E('p', {}, _('Account restored.')), 'info'); window.location.reload(); }
										else ui.addNotification(null, E('p', {}, (r && r.error) || 'Restore failed'), 'error');
									});
								}
							}, _('Restore'))
						])
					]);
				}
			}, _('Restore'))
		];

		if (acc.cli_account_found) {
			accActs.push(E('button', {
				'class': 'btn cbi-button-action',
				'click': function() {
					ws.rpc.accountImport().then(function(r) {
						if (r && r.ok) { ui.addNotification(null, E('p', {}, _('Imported /root/warpscout-account.json')), 'info'); window.location.reload(); }
						else ui.addNotification(null, E('p', {}, (r && r.error) || 'Import failed'), 'error');
					});
				}
			}, _('Import /root/warpscout-account.json')));
		}

		container.appendChild(E('div', { 'class': 'cbi-section' }, [
			E('h3', {}, _('WARP Account')),
			E('p', {}, acc.exists
				? _('Registered (MASQUE: %s, Outer: %s)').format(acc.has_masque ? _('yes') : _('no'), acc.has_outer ? _('yes') : _('no'))
				: _('No account registered.')),
			E('div', { 'class': 'cbi-value' }, [E('label', { 'class': 'cbi-value-title' }, '-proxy'), E('div', { 'class': 'cbi-value-field' }, proxyIn)]),
			E('div', { 'class': 'cbi-value' }, [
				E('label', { 'class': 'cbi-value-title' }, '-relay'),
				E('div', { 'class': 'cbi-value-field' }, [
					relayIn,
					E('div', { 'class': 'cbi-value-description' }, _('Default relay is a third-party service; set "none" to disable.'))
				])
			]),
			E('div', { 'class': 'cbi-value' }, [E('label', { 'class': 'cbi-value-title' }, '-gen-i1'), E('div', { 'class': 'cbi-value-field' }, genI1Sel)]),
			E('div', { 'class': 'ws-actions' }, accActs)
		]));

		// 2. Saved Configs
		var cfgSection = E('div', { 'class': 'cbi-section' }, [E('h3', {}, _('Saved Configs (/etc/warpscout/configs/)'))]);
		if (configs.length === 0) {
			cfgSection.appendChild(E('p', {}, _('No saved configs.')));
		} else {
			var cfgTable = E('table', { 'class': 'table' }, [
				E('tr', { 'class': 'tr table-titles' }, [E('th', { 'class': 'th' }, _('Name')), E('th', { 'class': 'th' }, _('Size')), E('th', { 'class': 'th' }, _('Actions'))])
			].concat(configs.map(function(c) {
				return E('tr', { 'class': 'tr' }, [
					E('td', { 'class': 'td' }, c.name),
					E('td', { 'class': 'td' }, ws.formatBytes(c.size)),
					E('td', { 'class': 'td' }, E('button', {
						'class': 'btn cbi-button-negative',
						'click': function() { ws.rpc.deleteConfig(c.name).then(function() { window.location.reload(); }); }
					}, _('Delete')))
				]);
			})));
			cfgSection.appendChild(cfgTable);
		}
		container.appendChild(cfgSection);

		// 3. Runtime Settings & Binary Update
		var gomemIn = E('input', { 'type': 'text', 'class': 'cbi-input-text', 'value': uci.get('warpscout', 'main', 'gomemlimit') || '32MiB' });
		var histIn = E('input', { 'type': 'text', 'class': 'cbi-input-text', 'value': uci.get('warpscout', 'main', 'history_limit') || '10' });
		var logKbIn = E('input', { 'type': 'text', 'class': 'cbi-input-text', 'value': uci.get('warpscout', 'main', 'log_limit_kb') || '2048' });
		var tScanIn = E('input', { 'type': 'text', 'class': 'cbi-input-text', 'value': uci.get('warpscout', 'main', 'timeout_scan') || '900' });
		var curLogLvl = uci.get('warpscout', 'main', 'log_level') || 'info';
		var logLvlSel = E('select', { 'class': 'cbi-input-select' }, [
			['off', _('Off (disabled)')],
			['error', 'error'],
			['warn', 'warn'],
			['info', 'info'],
			['debug', 'debug']
		].map(function(pair) {
			return E('option', { 'value': pair[0], 'selected': curLogLvl === pair[0] ? 'selected' : null }, pair[1]);
		}));

		container.appendChild(E('div', { 'class': 'cbi-section' }, [
			E('h3', {}, _('Runtime Limits & Binary Update')),
			E('div', { 'class': 'cbi-value' }, [E('label', { 'class': 'cbi-value-title' }, 'GOMEMLIMIT'), E('div', { 'class': 'cbi-value-field' }, gomemIn)]),
			E('div', { 'class': 'cbi-value' }, [E('label', { 'class': 'cbi-value-title' }, _('History Limit (jobs)')), E('div', { 'class': 'cbi-value-field' }, histIn)]),
			E('div', { 'class': 'cbi-value' }, [E('label', { 'class': 'cbi-value-title' }, _('Log Limit (KB)')), E('div', { 'class': 'cbi-value-field' }, logKbIn)]),
			E('div', { 'class': 'cbi-value' }, [E('label', { 'class': 'cbi-value-title' }, _('Scan Timeout (sec)')), E('div', { 'class': 'cbi-value-field' }, tScanIn)]),
			E('div', { 'class': 'cbi-value' }, [
				E('label', { 'class': 'cbi-value-title' }, _('App Log Level')),
				E('div', { 'class': 'cbi-value-field' }, [
					logLvlSel,
					E('div', { 'class': 'cbi-value-description' }, _('Controls logging to /tmp/warpscout/app.log (set "off" to disable).'))
				])
			]),
			E('div', { 'class': 'ws-actions' }, [
				E('button', {
					'class': 'btn cbi-button-apply',
					'click': function() {
						uci.set('warpscout', 'main', 'gomemlimit', gomemIn.value.trim());
						uci.set('warpscout', 'main', 'history_limit', histIn.value.trim());
						uci.set('warpscout', 'main', 'log_limit_kb', logKbIn.value.trim());
						uci.set('warpscout', 'main', 'timeout_scan', tScanIn.value.trim());
						uci.set('warpscout', 'main', 'log_level', logLvlSel.value);
						uci.save().then(function() { return uci.apply(); }).then(function() {
							ui.addNotification(null, E('p', {}, _('Settings saved.')), 'info');
						});
					}
				}, _('Save Settings')),
				E('button', {
					'class': 'btn cbi-button-action',
					'click': function(ev) {
						ev.target.disabled = true;
						ev.target.textContent = _('Updating...');
						ws.rpc.installWarpscout('').then(function(r) {
							ev.target.disabled = false;
							ev.target.textContent = _('Update warpscout');
							if (r && r.ok) { ui.addNotification(null, E('p', {}, _('warpscout updated.')), 'info'); window.location.reload(); }
							else ui.addNotification(null, E('p', {}, (r && (r.output || r.error)) || 'Update failed'), 'error');
						});
					}
				}, _('Update warpscout') + (status.warpscout_version ? ' (v' + status.warpscout_version + ')' : '')),
				E('button', {
					'class': 'btn cbi-button-action',
					'click': function(ev) {
						var btn = ev.target;
						var origLabel = _('Update luci-app-warpscout') + (status.app_version ? ' (v' + status.app_version + ')' : '');
						btn.disabled = true;
						btn.textContent = _('Checking for updates...');
						ws.rpc.updateApp().then(function(r) {
							if (!r || !r.ok) {
								btn.disabled = false;
								btn.textContent = origLabel;
								ui.addNotification(null, E('p', {}, _('App update failed: ') + ((r && r.error) || 'unknown')), 'error');
								return;
							}
							if (r.up_to_date) {
								btn.disabled = false;
								btn.textContent = origLabel;
								ui.addNotification(null, E('p', {}, _('luci-app-warpscout is already up to date (v%s).').format(r.version)), 'info');
								return;
							}
							var targetVer = r.version;
							btn.textContent = _('Installing v%s...').format(targetVer);
							var tries = 0;
							function pollUpdate() {
								tries++;
								setTimeout(function() {
									ws.rpc.updateAppStatus().then(function(st) {
										if (st && (st.state === 'ok' || (targetVer && st.current_version === targetVer))) {
											ui.showModal(_('Update Complete'), [
												E('p', {}, _('luci-app-warpscout updated to v%s. You will be logged out of LuCI now; please log in again.').format(targetVer)),
												E('div', { 'class': 'right' }, [
													E('button', {
														'class': 'btn cbi-button-apply',
														'click': function() { window.location.href = L.url('admin/logout'); }
													}, _('Log out now'))
												])
											]);
											setTimeout(function() { window.location.href = L.url('admin/logout'); }, 2000);
											return;
										}
										if (st && st.state === 'error') {
											btn.disabled = false;
											btn.textContent = origLabel;
											ui.addNotification(null, E('p', {}, _('App update failed: ') + (st.error || 'unknown')), 'error');
											return;
										}
										if (tries < 20) pollUpdate();
										else {
											btn.disabled = false;
											btn.textContent = origLabel;
											ui.addNotification(null, E('p', {}, _('Timed out waiting for app update completion.')), 'warning');
										}
									}).catch(function() {
										// rpcd restarts briefly during postinst
										if (tries < 20) pollUpdate();
										else {
											btn.disabled = false;
											btn.textContent = origLabel;
											ui.addNotification(null, E('p', {}, _('Connection lost while restarting rpcd. Reload the page and log in again.')), 'warning');
										}
									});
								}, 2000);
							}
							pollUpdate();
						}).catch(function(err) {
							btn.disabled = false;
							btn.textContent = origLabel;
							ui.addNotification(null, E('p', {}, _('RPC error: ') + (err && err.message ? err.message : String(err))), 'error');
						});
					}
				}, _('Update luci-app-warpscout') + (status.app_version ? ' (v' + status.app_version + ')' : ''))
			])
		]));

		// 4. System Diagnostics
		var diagOut = E('div', { 'style': 'margin-top:10px;' });
		var lastDiagText = '';
		var copyDiagBtn = E('button', {
			'class': 'btn cbi-button-neutral',
			'style': 'display:none;',
			'click': function() { clip.copy(lastDiagText, _('Diagnostics Report')); }
		}, _('Copy Diagnostics Report'));

		container.appendChild(E('div', { 'class': 'cbi-section' }, [
			E('h3', {}, _('System Diagnostics')),
			E('div', { 'class': 'ws-actions' }, [
				E('button', {
					'class': 'btn cbi-button-action',
					'click': function() {
						diagOut.innerHTML = '<p>' + _('Running diagnostics...') + '</p>';
						ws.rpc.diagnose().then(function(res) {
							var checks = (res && res.checks) || [];
							var lines = [];
							var rows = checks.map(function(c) {
								lines.push('[' + c.status.toUpperCase() + '] ' + c.name + ': ' + c.detail + (c.advice ? ' | ' + c.advice : ''));
								var cls = c.status === 'ok' ? 'ws-badge-ok' : (c.status === 'warn' ? 'ws-badge-warn' : 'ws-badge-err');
								return E('tr', { 'class': 'tr' }, [
									E('td', { 'class': 'td' }, _(c.name)),
									E('td', { 'class': 'td' }, E('span', { 'class': 'ws-badge ' + cls }, c.status.toUpperCase())),
									E('td', { 'class': 'td' }, c.detail),
									E('td', { 'class': 'td' }, _(c.advice || ''))
								]);
							});
							lastDiagText = lines.join('\n');
							copyDiagBtn.style.display = '';
							diagOut.innerHTML = '';
							diagOut.appendChild(E('table', { 'class': 'table' }, [
								E('tr', { 'class': 'tr table-titles' }, [
									E('th', { 'class': 'th' }, _('Check')),
									E('th', { 'class': 'th' }, _('Status')),
									E('th', { 'class': 'th' }, _('Detail')),
									E('th', { 'class': 'th' }, _('Advice'))
								])
							].concat(rows)));
						});
					}
				}, _('Check System')),
				copyDiagBtn
			]),
			diagOut
		]));

		// 5. Application Log
		var appLogPre = E('pre', { 'class': 'ws-log', 'style': 'margin-top:10px; display:none;' });
		var appLogMeta = E('div', { 'style': 'font-size:0.9em; opacity:0.85; margin-top:6px;' });
		function loadAppLog() {
			ws.rpc.getAppLog(32768).then(function(res) {
				if (!res || !res.ok) return;
				appLogMeta.textContent = (res.path || '/tmp/warpscout/app.log') + ' (' + ws.formatBytes(res.size || 0) + ', ' + _('level') + ': ' + (res.log_level || 'info') + ')';
				appLogPre.style.display = '';
				appLogPre.textContent = res.content || _('(empty)');
			});
		}

		container.appendChild(E('div', { 'class': 'cbi-section' }, [
			E('h3', {}, _('Application Log')),
			E('div', { 'class': 'ws-actions' }, [
				E('button', { 'class': 'btn cbi-button-action', 'click': loadAppLog }, _('Refresh Log')),
				E('button', {
					'class': 'btn cbi-button-neutral',
					'click': function() { clip.copy(appLogPre.textContent || '', _('Application Log')); }
				}, _('Copy Log')),
				E('button', {
					'class': 'btn cbi-button-negative',
					'click': function() {
						ws.rpc.clearAppLog().then(function() {
							appLogPre.textContent = _('(empty)');
							loadAppLog();
						});
					}
				}, _('Clear Log'))
			]),
			appLogMeta,
			appLogPre
		]));

		return container;
	},

	handleSaveApply: null,
	handleSave: null,
	handleReset: null
});
