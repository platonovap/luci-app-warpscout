'use strict';
'require view';
'require ui';
'require warpscout.common as ws';
'require warpscout.clipboard as clip';

return view.extend({
	load: function() {
		return ws.rpc.listJobs();
	},

	render: function(data) {
		ws.injectStyles();
		var jobs = ((data && data.jobs) || []).filter(function(j) { return j.type === 'scan'; });

		var container = E('div', { 'class': 'cbi-map' }, [
			E('h2', {}, _('Warpscout — Results')),
			E('div', { 'class': 'cbi-map-descr' }, _('Inspect scan results, filter by exit region (seen_as), copy or download configs.'))
		]);

		if (jobs.length === 0) {
			container.appendChild(E('div', { 'class': 'alert-message info' }, _('No scan jobs found yet. Run a scan from Overview.')));
			return container;
		}

		var lastId = sessionStorage.getItem('warpscout_last_job');
		var selectedId = jobs[0].job_id;
		for (var i = 0; i < jobs.length; i++) {
			if (jobs[i].job_id === lastId) {
				selectedId = lastId;
				break;
			}
		}

		var jobSelect = E('select', { 'class': 'cbi-input-select' }, jobs.map(function(j) {
			var dt = new Date((j.created_at || 0) * 1000).toLocaleString();
			return E('option', { 'value': j.job_id, 'selected': j.job_id === selectedId ? 'selected' : null },
				dt + ' — ' + (j.preset_id || j.proto || 'scan') + ' (' + ws.translateState(j.state) + ')');
		}));

		var contentArea = E('div', { 'style': 'margin-top:12px;' });
		container.appendChild(E('div', { 'class': 'cbi-section' }, [
			E('div', { 'class': 'cbi-value' }, [
				E('label', { 'class': 'cbi-value-title' }, _('Select Scan Job')),
				E('div', { 'class': 'cbi-value-field' }, jobSelect)
			])
		]));
		container.appendChild(contentArea);

		var loadSeq = 0;
		var cachedForkopInfo = null;

		function loadJobResults(jobId) {
			var mySeq = ++loadSeq;
			contentArea.innerHTML = '<p>' + _('Loading results...') + '</p>';
			ws.rpc.getJobResult(jobId).then(function(jobInfo) {
				if (mySeq !== loadSeq) return;
				if (!jobInfo || !jobInfo.ok) {
					contentArea.innerHTML = '';
					contentArea.appendChild(E('div', { 'class': 'alert-message warning' },
						(jobInfo && jobInfo.error) || _('Failed to load job results.')));
					return;
				}
				var meta = jobInfo.meta || {};
				var status = jobInfo.status || {};
				var doneResult = jobInfo.result || {
					proto: meta.proto || 'wg',
					total: 0,
					working_count: 0,
					best: null,
					picks: [],
					working: [],
					torn: []
				};
				var isAwg31 = (doneResult.proto === 'awg31' || meta.proto === 'awg31' ||
					/(?:^|\s)-(?:p|proto)\s+awg31(?:\s|$)/.test(meta.command || ''));
				var hasWorking = !!(doneResult.best || (doneResult.working && doneResult.working.length > 0));

				renderResultView(jobId, meta, status, doneResult, jobInfo.error_hints || [], cachedForkopInfo);

				if (isAwg31 && hasWorking && cachedForkopInfo === null) {
					ws.rpc.forkopInfo().then(function(fk) {
						cachedForkopInfo = fk || null;
						if (mySeq === loadSeq && fk && fk.installed) {
							renderResultView(jobId, meta, status, doneResult, jobInfo.error_hints || [], cachedForkopInfo);
						}
					}).catch(function() {});
				}
			}).catch(function(err) {
				if (mySeq !== loadSeq) return;
				contentArea.innerHTML = '';
				contentArea.appendChild(E('div', { 'class': 'alert-message error' },
					_('RPC error: ') + (err && err.message ? err.message : String(err))));
			});
		}

		function openForkopApplyModal(jobId, confName, overrideEndpoint) {
			ui.showModal(_('Apply AWG 3.1 Settings to Forkop'), [
				E('p', {}, _('Checking Forkop status, permissions, and WARP tunnels...')),
				E('div', { 'class': 'right' }, [
					E('button', { 'class': 'btn cbi-button-neutral', 'click': ui.hideModal }, _('Cancel'))
				])
			]);

			Promise.all([
				ws.rpc.forkopInfo(),
				ws.rpc.forkopPreview(jobId, confName, overrideEndpoint || '')
			]).then(function(res) {
				var fk = res[0] || {};
				var prev = res[1] || {};
				var hasWritePerm = (typeof L.hasViewPermission === 'function') ? L.hasViewPermission() : true;
				var blockReason = null;

				if (!hasWritePerm) {
					blockReason = _('Read-only LuCI session: write permission is required to modify Forkop.');
				} else if (!fk.installed) {
					blockReason = _('Forkop is not installed (/usr/bin/forkop not found).');
				} else if (!fk.executable) {
					blockReason = _('Forkop binary (/usr/bin/forkop) is not executable.');
				} else if (!fk.supported) {
					blockReason = _('Detected Forkop v%s, but version 2.0.0 is required.').format(fk.version || '?');
				} else if (!fk.permissions || !fk.permissions.config_read || !fk.permissions.config_write) {
					blockReason = _('Insufficient permissions to read/write /etc/config/forkop.');
				} else if (fk.uncommitted && fk.uncommitted.has_changes) {
					blockReason = _('Uncommitted UCI changes detected in Forkop. Apply or revert pending changes in Forkop first.');
				} else if (!fk.tunnels || fk.tunnels.length === 0) {
					blockReason = _('No Cloudflare WARP tunnels found in Forkop configured sections.');
				} else if (!prev.ok) {
					blockReason = prev.error || _('Failed to parse awg31 config.');
				}

				if (blockReason) {
					ui.showModal(_('Apply AWG 3.1 Settings to Forkop'), [
						E('div', { 'class': 'alert-message warning' }, E('p', {}, blockReason)),
						E('div', { 'class': 'right', 'style': 'margin-top:8px;' }, [
							E('button', { 'class': 'btn cbi-button-neutral', 'click': ui.hideModal }, _('Close'))
						])
					]);
					return;
				}

				var tunnelSel = E('select', { 'class': 'cbi-input-select', 'style': 'width:100%;' }, fk.tunnels.map(function(t) {
					var cur = t.warp_address ? (' — ' + t.warp_address + (t.warp_port ? ':' + t.warp_port : '')) : '';
					var dis = !t.section_enabled ? (' [' + _('disabled') + ']') : '';
					return E('option', { 'value': t.id }, t.section_label + ' / ' + t.name + cur + dis);
				}));

				var amz = prev.amnezia || {};
				var amzKeys = Object.keys(amz);
				var previewLines = [
					'warp_address = ' + prev.address,
					'warp_port = ' + prev.port
				];
				if (prev.keepalive) previewLines.push('warp_keepalive = ' + prev.keepalive);
				for (var ak = 0; ak < amzKeys.length; ak++) {
					previewLines.push('amnezia_' + amzKeys[ak] + ' = ' + amz[amzKeys[ak]]);
				}

				var canReload = fk.permissions && fk.permissions.init_exec;
				var reloadCb = E('input', {
					'type': 'checkbox',
					'checked': canReload ? 'checked' : null,
					'disabled': canReload ? null : true
				});

				var applyBtn = E('button', {
					'class': 'btn cbi-button-apply',
					'click': function() {
						applyBtn.disabled = true;
						applyBtn.textContent = _('Applying...');
						ws.rpc.forkopApply(jobId, confName, tunnelSel.value, overrideEndpoint || '', !!reloadCb.checked).then(function(r) {
							if (r && r.ok) {
								ui.hideModal();
								var msg = _('Applied settings to Forkop tunnel (%s:%s).').format(r.address, r.port);
								if (r.reloaded)
									msg += ' ' + (r.reload_output || _('Forkop reloaded.'));
								ui.addNotification(null, E('p', {}, msg), 'info');
							} else {
								applyBtn.disabled = false;
								applyBtn.textContent = _('Apply to Forkop');
								var errMsg = (r && r.error) || _('Failed to apply settings to Forkop.');
								if (r && r.output) errMsg += ' (' + r.output + ')';
								ui.addNotification(null, E('p', {}, errMsg), 'error');
							}
						}).catch(function(e) {
							applyBtn.disabled = false;
							applyBtn.textContent = _('Apply to Forkop');
							ui.addNotification(null, E('p', {}, (e && e.message) || _('RPC error')), 'error');
						});
					}
				}, _('Apply to Forkop'));

				var body = [
					prev.has_chain ? E('div', { 'class': 'alert-message warning' }, _('WARP-in-WARP config detected: inner tunnel parameters will be applied.')) : null,
					E('div', { 'class': 'cbi-value' }, [
						E('label', { 'class': 'cbi-value-title' }, _('Target WARP Tunnel')),
						E('div', { 'class': 'cbi-value-field' }, tunnelSel)
					]),
					E('div', { 'style': 'margin:8px 0;' }, [
						E('strong', {}, _('Parameters to apply:')),
						E('pre', { 'class': 'ws-log', 'style': 'margin-top:4px;' }, previewLines.join('\n'))
					]),
					E('div', { 'class': 'alert-message info' },
						_('Authentication settings (Profile ID, Auth Token, Private Key, License Key) will not be modified. Extra or stale AmneziaWG parameters on the selected tunnel will be cleared.')),
					E('label', { 'style': 'display:flex; align-items:center; gap:6px; margin-top:8px;' }, [
						reloadCb,
						E('span', {}, _('Reload Forkop service after applying') + (canReload ? '' : (' (' + _('/etc/init.d/forkop not executable') + ')')))
					]),
					E('div', { 'class': 'right', 'style': 'margin-top:12px;' }, [
						E('button', { 'class': 'btn cbi-button-neutral', 'click': ui.hideModal }, _('Cancel')),
						' ',
						applyBtn
					])
				].filter(Boolean);

				ui.showModal(_('Apply AWG 3.1 Settings to Forkop'), body);
			}).catch(function(e) {
				ui.showModal(_('Apply AWG 3.1 Settings to Forkop'), [
					E('div', { 'class': 'alert-message warning' }, E('p', {}, (e && e.message) || _('Failed to inspect Forkop.'))),
					E('div', { 'class': 'right', 'style': 'margin-top:8px;' }, [
						E('button', { 'class': 'btn cbi-button-neutral', 'click': ui.hideModal }, _('Close'))
					])
				]);
			});
		}

		function renderResultView(jobId, meta, status, result, errorHints, forkopInfo) {
			contentArea.innerHTML = '';
			var isMasque = (result.proto === 'masque' || result.proto === 'masque-h2');
			var isAwg31 = (result.proto === 'awg31' || meta.proto === 'awg31' ||
				/(?:^|\s)-(?:p|proto)\s+awg31(?:\s|$)/.test(meta.command || ''));
			var hasWorking = !!(result.best || (result.working && result.working.length > 0));
			var forkopReady = !!(forkopInfo && forkopInfo.installed && forkopInfo.supported);

			if (errorHints && errorHints.length > 0) {
				for (var hi = 0; hi < errorHints.length; hi++) {
					contentArea.appendChild(E('div', { 'class': 'alert-message warning' },
						E('p', {}, _(errorHints[hi].message))));
				}
			} else if (status && status.state && status.state !== 'success' && status.state !== 'no_result') {
				contentArea.appendChild(E('div', { 'class': 'alert-message warning' },
					E('p', {}, _('Task state: %s').format(status.state))));
			}

			// Summary Cards
			var summary = E('div', { 'class': 'ws-kv' }, [
				E('div', { 'class': 'ws-card' }, [
					E('div', { 'class': 'ws-card-title' }, _('Best Endpoint')),
					E('div', { 'class': 'ws-cmd' }, result.best || '-')
				]),
				E('div', { 'class': 'ws-card' }, [
					E('div', { 'class': 'ws-card-title' }, _('Working / Total')),
					E('div', { 'style': 'font-size:1.1em; font-weight:600;' }, (result.working_count || 0) + ' / ' + (result.total || 0))
				]),
				E('div', { 'class': 'ws-card' }, [
					E('div', { 'class': 'ws-card-title' }, _('Protocol')),
					E('span', { 'class': 'ws-badge ws-badge-info' }, result.proto || meta.proto || '-')
				])
			]);
			contentArea.appendChild(summary);

			if (isMasque) {
				var firstEp = (result.working && result.working[0]) || (result.picks && result.picks[0]);
				var ruWarn = firstEp && (firstEp.node_country === 'RU' || firstEp.seen_as === 'RU');
				contentArea.appendChild(E('div', { 'class': 'alert-message ' + (ruWarn ? 'warning' : 'info') }, [
					E('p', {}, _('MASQUE uses a single exit node per run; country filtering is not supported by warpscout.') +
						(firstEp ? (' ' + _('Node country: %s, Seen as: %s').format(firstEp.node_country || '-', firstEp.seen_as || '-')) : '')),
					ruWarn ? E('strong', {}, _('Warning: MASQUE exit or node is RU.')) : null
				].filter(Boolean)));

				var sni = 'consumer-masque.cloudflareclient.com';
				var argv = meta.argv || [];
				for (var ai = 0; ai < argv.length - 1; ai++) {
					if (argv[ai] === '-masque-sni') sni = argv[ai + 1];
				}
				var usqueCmd = 'usque socks -c config.json -P 1080 -s ' + sni + (result.proto === 'masque-h2' ? ' --http2' : '');
				contentArea.appendChild(E('div', { 'class': 'cbi-section' }, [
					E('h4', {}, _('usque Command (Native MASQUE)')),
					E('div', { 'class': 'ws-cmd' }, usqueCmd)
				]));
			}

			if ((meta.command || '').indexOf('-through') >= 0 && (meta.conf_type || 'native') === 'native') {
				contentArea.appendChild(E('div', { 'class': 'alert-message warning' },
					_('WARP-in-WARP native config contains two interfaces in one file; you must split them before importing into a client.')));
			}

			// Global Copy / Download / Save Config actions
			var confName = meta.conf_file || 'best.conf';
			var exportButtons = [
					E('button', {
						'class': 'btn cbi-button-apply',
						'click': function() {
							ws.fetchFullArtifact(jobId, confName).then(function(txt) {
								var revealed = false;
								var pre = E('pre', { 'class': 'ws-log' }, ws.maskPrivateKeys(txt));
								ui.showModal(_('Config: ') + confName, [
									pre,
									E('div', { 'class': 'ws-actions' }, [
										E('button', {
											'class': 'btn cbi-button-neutral',
											'click': function(ev) {
												revealed = !revealed;
												pre.textContent = revealed ? txt : ws.maskPrivateKeys(txt);
												ev.target.textContent = revealed ? _('Hide keys') : _('Show keys');
											}
										}, _('Show keys')),
										E('button', {
											'class': 'btn cbi-button-apply',
											'click': function() { clip.copy(txt, confName); }
										}, _('Copy full config')),
										E('button', {
											'class': 'btn cbi-button-neutral',
											'click': function() { ws.downloadBlob(confName, txt); }
										}, _('Download'))
									]),
									E('div', { 'class': 'right', 'style': 'margin-top:8px;' }, [
										E('button', { 'class': 'btn cbi-button-neutral', 'click': ui.hideModal }, _('Close'))
									])
								]);
							}).catch(function(e) {
								ui.addNotification(null, E('p', {}, e.message), 'error');
							});
						}
					}, _('View / Copy Config')),
					E('button', {
						'class': 'btn cbi-button-action',
						'click': function() {
							var saveName = prompt(_('Enter filename to save in /etc/warpscout/configs/:'), jobId + '_' + confName);
							if (!saveName) return;
							ws.rpc.saveConfig(jobId, confName, saveName).then(function(r) {
								if (r && r.ok) ui.addNotification(null, E('p', {}, _('Saved as ') + r.name), 'info');
								else ui.addNotification(null, E('p', {}, _('Error: ') + ((r && r.error) || 'failed')), 'error');
							});
						}
					}, _('Save Config')),
					E('button', {
						'class': 'btn cbi-button-neutral',
						'click': function() {
							ws.fetchFullArtifact(jobId, 'report.txt').then(function(txt) {
								ws.downloadBlob('report-' + jobId + '.txt', txt);
							}).catch(function(e) { ui.addNotification(null, E('p', {}, e.message), 'error'); });
						}
					}, _('Download Report')),
					E('button', {
						'class': 'btn cbi-button-neutral',
						'click': function() { ws.downloadBlob('result-' + jobId + '.json', JSON.stringify(result, null, 2)); }
					}, _('Download JSON')),
					E('button', {
						'class': 'btn cbi-button-neutral',
						'click': function() { clip.copy(meta.command || '', _('Launch Command')); }
					}, _('Copy Command')),
					E('button', {
						'class': 'btn cbi-button-neutral',
						'click': function() {
							ws.fetchFullArtifact(jobId, 'stderr.log').then(function(txt) {
								clip.copy(txt || _('(empty)'), 'stderr.log');
							});
						}
					}, _('Copy Log'))
			];
			var forkopNote = null;
			if (isAwg31 && hasWorking) {
				exportButtons.push(E('button', {
					'class': 'btn cbi-button-apply',
					'click': function() { openForkopApplyModal(jobId, confName, ''); }
				}, _('Apply Config to Forkop')));
				if (forkopInfo && forkopInfo.installed && !forkopInfo.supported) {
					forkopNote = E('div', { 'class': 'alert-message warning', 'style': 'margin-top:8px;' },
						_('Forkop v%s detected; version 2.0.0 is required to apply WARP configs.').format(forkopInfo.version || '?'));
				} else if (forkopReady && forkopInfo.uncommitted && forkopInfo.uncommitted.has_changes) {
					forkopNote = E('div', { 'class': 'alert-message warning', 'style': 'margin-top:8px;' },
						_('Forkop has uncommitted UCI changes. Apply or revert them in Forkop before syncing WARP settings.'));
				}
			}
			var actionRow = E('div', { 'class': 'cbi-section' }, [
				E('h3', {}, _('Artifacts & Export')),
				E('div', { 'class': 'ws-actions' }, exportButtons),
				forkopNote
			].filter(Boolean));
			contentArea.appendChild(actionRow);

			// Table Section with Tabs (working / picks / torn), client-side seen_as filter, search, sort, pagination
			var activeTab = 'working';
			var searchQuery = '';
			var seenFilter = '';
			var sortField = 'default';
			var sortAsc = true;
			var page = 0;
			var pageSize = 50;

			var tabButtons = E('div', { 'class': 'ws-actions', 'style': 'margin-bottom:8px;' });
			var searchInput = E('input', { 'type': 'text', 'class': 'cbi-input-text', 'placeholder': _('Search IP, node, city...') });
			var seenInput = E('input', { 'type': 'text', 'class': 'cbi-input-text', 'placeholder': _('Display filter: seen_as (e.g. NL, DE)'), 'style': 'width:220px;' });
			var tsvBtn = E('button', { 'class': 'btn cbi-button-neutral' }, _('Copy Table (TSV)'));
			var tableWrap = E('div', { 'class': 'ws-table-wrap' });
			var pagerEl = E('div', { 'class': 'ws-actions', 'style': 'margin-top:8px;' });

			function getRows() {
				var list = (result[activeTab] || []).slice();
				if (seenFilter) {
					var sf = seenFilter.toUpperCase();
					list = list.filter(function(r) { return (r.seen_as || '').toUpperCase().indexOf(sf) >= 0; });
				}
				if (searchQuery) {
					var q = searchQuery.toLowerCase();
					list = list.filter(function(r) {
						return (r.endpoint || '').toLowerCase().indexOf(q) >= 0 ||
							(r.node || '').toLowerCase().indexOf(q) >= 0 ||
							(r.node_city || '').toLowerCase().indexOf(q) >= 0 ||
							(r.node_country || '').toLowerCase().indexOf(q) >= 0;
					});
				}
				if (sortField !== 'default') {
					list.sort(function(a, b) {
						var va = a[sortField], vb = b[sortField];
						if (va == null && vb == null) return 0;
						if (va == null) return 1;
						if (vb == null) return -1;
						if (typeof va === 'number') return sortAsc ? (va - vb) : (vb - va);
						return sortAsc ? String(va).localeCompare(String(vb)) : String(vb).localeCompare(String(va));
					});
				}
				return list;
			}

			tsvBtn.addEventListener('click', function() {
				var rows = getRows();
				var lines = ['ENDPOINT\tSEEN AS\tNODE\tNODE LOCATION\tENDPOINT PING\tTUN PING\tLOSS\tSPEED'];
				for (var i = 0; i < rows.length; i++) {
					var r = rows[i];
					lines.push([
						r.endpoint,
						r.seen_as || '-',
						r.node || '-',
						[r.node_city, r.node_country].filter(Boolean).join(', ') || '-',
						r.ping_ms != null ? r.ping_ms : '?',
						r.tun_ping_ms != null ? r.tun_ping_ms : '-',
						r.loss_pct != null ? r.loss_pct + '%' : '-',
						r.speed_mbps != null ? r.speed_mbps : '-'
					].join('\t'));
				}
				clip.copy(lines.join('\n'), _('Table TSV'));
			});

			function renderTable() {
				tabButtons.innerHTML = '';
				[['working', _('Working') + ' (' + (result.working ? result.working.length : 0) + ')'],
				 ['picks', _('Best per Node') + ' (' + (result.picks ? result.picks.length : 0) + ')'],
				 ['torn', _('Torn Down') + ' (' + (result.torn ? result.torn.length : 0) + ')']].forEach(function(t) {
					tabButtons.appendChild(E('button', {
						'class': 'btn ' + (activeTab === t[0] ? 'cbi-button-action' : 'cbi-button-neutral'),
						'click': function() { activeTab = t[0]; page = 0; renderTable(); }
					}, t[1]));
				});

				var rows = getRows();
				var totalPages = Math.max(1, Math.ceil(rows.length / pageSize));
				if (page >= totalPages) page = totalPages - 1;
				var slice = rows.slice(page * pageSize, (page + 1) * pageSize);

				var cols = [
					['endpoint', 'ENDPOINT'],
					['seen_as', 'SEEN AS'],
					['node', 'NODE'],
					['node_country', 'NODE LOCATION'],
					['ping_ms', 'ENDPOINT PING'],
					['tun_ping_ms', 'TUN PING'],
					['loss_pct', 'LOSS'],
					['speed_mbps', 'SPEED']
				];

				var thead = E('tr', { 'class': 'tr table-titles' }, cols.map(function(c) {
					return E('th', {
						'class': 'th',
						'style': 'cursor:pointer;',
						'click': function() {
							if (sortField === c[0]) sortAsc = !sortAsc;
							else { sortField = c[0]; sortAsc = true; }
							renderTable();
						}
					}, c[1] + (sortField === c[0] ? (sortAsc ? ' ▲' : ' ▼') : ''));
				}).concat([E('th', { 'class': 'th' }, _('Actions'))]));

				var tbodyRows = slice.map(function(r) {
					var loc = [r.node_city, r.node_country].filter(Boolean).join(', ') || '-';
					var acts = [
						E('button', {
							'class': 'btn cbi-button-neutral',
							'title': _('Copy ip:port'),
							'click': function() { clip.copy(r.endpoint, 'Endpoint'); }
						}, _('Copy')),
						E('button', {
							'class': 'btn cbi-button-action',
							'title': _('Verify endpoint'),
							'click': function() {
								ws.rpc.start('scan', ['-p', result.proto || 'awg', '-P', '-target', r.ip, '-port', String(r.port)], 'verify', 0, '').then(function(res) {
									if (res && res.ok) window.location.href = L.url('admin/services/warpscout/overview');
									else ui.addNotification(null, E('p', {}, (res && res.error) || 'failed'), 'error');
								});
							}
						}, _('Verify')),
						E('button', {
							'class': 'btn cbi-button-neutral',
							'click': function() {
								sessionStorage.setItem('warpscout_socks_prefill', JSON.stringify({ endpoint: r.endpoint, proto: result.proto || 'awg' }));
								window.location.href = L.url('admin/services/warpscout/socks');
							}
						}, 'SOCKS')
					];
					if (!isMasque) {
						acts.push(E('button', {
							'class': 'btn cbi-button-neutral',
							'click': function() {
								sessionStorage.setItem('warpscout_clone', JSON.stringify({
									command: 'scan',
									proto: result.proto || 'awg',
									params: { through: r.endpoint, 'tun-ping': true }
								}));
								window.location.href = L.url('admin/services/warpscout/custom');
							}
						}, 'WARP-in-WARP'));
					}
					if (isAwg31 && forkopReady && !r.torn) {
						acts.push(E('button', {
							'class': 'btn cbi-button-apply',
							'title': _('Apply this endpoint and AWG 3.1 parameters to a Forkop WARP tunnel'),
							'click': function() { openForkopApplyModal(jobId, confName, r.endpoint); }
						}, _('Apply to Forkop')));
					}

					return E('tr', { 'class': 'tr' }, [
						E('td', { 'class': 'td', 'style': 'font-family:monospace;' }, r.endpoint),
						E('td', { 'class': 'td' }, r.seen_as || '-'),
						E('td', { 'class': 'td' }, r.node || '-'),
						E('td', { 'class': 'td' }, loc),
						E('td', { 'class': 'td' }, r.ping_ms != null ? r.ping_ms.toFixed(1) + ' ms' : '?'),
						E('td', { 'class': 'td' }, r.tun_ping_ms != null ? r.tun_ping_ms.toFixed(1) + ' ms' : '-'),
						E('td', { 'class': 'td' }, r.loss_pct != null ? r.loss_pct + '%' : '-'),
						E('td', { 'class': 'td' }, r.speed_mbps != null ? r.speed_mbps.toFixed(2) + ' Mbps' : '-'),
						E('td', { 'class': 'td' }, E('div', { 'class': 'ws-actions' }, acts))
					]);
				});

				tableWrap.innerHTML = '';
				tableWrap.appendChild(E('table', { 'class': 'table' }, [thead].concat(tbodyRows)));

				pagerEl.innerHTML = '';
				pagerEl.appendChild(E('span', {}, _('Page %d of %d (%d rows)').format(page + 1, totalPages, rows.length)));
				if (page > 0) {
					pagerEl.appendChild(E('button', { 'class': 'btn cbi-button-neutral', 'click': function() { page--; renderTable(); } }, _('Prev')));
				}
				if (page + 1 < totalPages) {
					pagerEl.appendChild(E('button', { 'class': 'btn cbi-button-neutral', 'click': function() { page++; renderTable(); } }, _('Next')));
				}
			}

			searchInput.addEventListener('input', function() { searchQuery = searchInput.value.trim(); page = 0; renderTable(); });
			seenInput.addEventListener('input', function() { seenFilter = seenInput.value.trim(); page = 0; renderTable(); });

			contentArea.appendChild(E('div', { 'class': 'cbi-section' }, [
				tabButtons,
				E('div', { 'class': 'ws-actions', 'style': 'margin-bottom:8px;' }, [searchInput, seenInput, tsvBtn]),
				tableWrap,
				pagerEl
			]));
			renderTable();
		}

		jobSelect.addEventListener('change', function() {
			loadJobResults(jobSelect.value);
		});
		loadJobResults(selectedId);

		return container;
	},

	handleSaveApply: null,
	handleSave: null,
	handleReset: null
});
