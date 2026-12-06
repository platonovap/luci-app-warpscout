'use strict';
'require view';
'require ui';
'require poll';
'require warpscout.common as ws';
'require warpscout.validate as val';
'require warpscout.clipboard as clip';

return view.extend({
	load: function() {
		return Promise.all([
			ws.rpc.getStatus(),
			ws.rpc.getPresets(),
			ws.rpc.listJobs()
		]);
	},

	render: function(data) {
		ws.injectStyles();
		var status = data[0] || {};
		var presetsData = data[1] || { presets: [], templates: [] };
		var jobsList = (data[2] && data[2].jobs) || [];

		var container = E('div', { 'class': 'cbi-map' }, [
			E('h2', {}, _('Warpscout — Overview & Run')),
			E('div', { 'class': 'cbi-map-descr' }, _('Run WARP endpoint scans, parameter discovery, and manage active tasks.'))
		]);

		// Status summary
		var statusGrid = E('div', { 'class': 'ws-kv' }, [
			E('div', { 'class': 'ws-card' }, [
				E('div', { 'class': 'ws-card-title' }, _('warpscout Binary')),
				status.warpscout_installed
					? E('span', { 'class': 'ws-badge ws-badge-ok' }, 'v' + status.warpscout_version + ' (' + (status.asset_arch || status.arch) + ')')
					: E('span', { 'class': 'ws-badge ws-badge-err' }, _('Not installed') + ' (' + status.arch + ')')
			]),
			E('div', { 'class': 'ws-card' }, [
				E('div', { 'class': 'ws-card-title' }, _('WARP Account')),
				status.account_exists
					? E('span', { 'class': 'ws-badge ws-badge-ok' }, _('Registered'))
					: E('span', { 'class': 'ws-badge ws-badge-warn' }, _('Not registered'))
			]),
			E('div', { 'class': 'ws-card' }, [
				E('div', { 'class': 'ws-card-title' }, _('System')),
				E('div', {}, _('OpenWrt %s (%s)').format(status.openwrt_version || '?', status.pkg_manager || '?'))
			]),
			E('div', { 'class': 'ws-card' }, [
				E('div', { 'class': 'ws-card-title' }, 'Forkop'),
				status.forkop_installed
					? (status.forkop_supported
						? E('span', { 'class': 'ws-badge ws-badge-ok' }, 'v' + status.forkop_version + ' (' + _('Supported') + ')')
						: E('span', { 'class': 'ws-badge ws-badge-warn' }, 'v' + (status.forkop_version || '?') + ' (' + _('Requires 2.0.0') + ')'))
					: E('span', { 'class': 'ws-badge ws-badge-info' }, _('Not installed'))
			])
		]);
		container.appendChild(statusGrid);

		// First-run wizard
		if (!status.warpscout_installed || !status.account_exists) {
			var wizBody = E('div', { 'class': 'alert-message warning' });
			if (!status.warpscout_installed) {
				wizBody.appendChild(E('h4', {}, _('Step 1: Install warpscout binary')));
				if (!status.supported_arch) {
					wizBody.appendChild(E('p', {}, _('Your architecture (%s) is not supported by upstream warpscout releases.').format(status.arch)));
				} else {
					wizBody.appendChild(E('p', {}, _('warpscout binary is not installed yet. Click below to download and install it.')));
					var instBtn = E('button', {
						'class': 'btn cbi-button-action',
						'click': function(ev) {
							ev.target.disabled = true;
							ev.target.textContent = _('Installing...');
							ws.rpc.installWarpscout('').then(function(res) {
								if (res && res.ok) {
									ui.addNotification(null, E('p', {}, _('warpscout installed successfully.')), 'info');
									window.location.reload();
								} else {
									ev.target.disabled = false;
									ev.target.textContent = _('Install warpscout');
									ui.addNotification(null, E('p', {}, _('Installation failed: ') + ((res && res.output) || (res && res.error) || 'unknown')), 'error');
								}
							});
						}
					}, _('Install warpscout'));
					wizBody.appendChild(instBtn);
				}
			} else if (!status.account_exists) {
				wizBody.appendChild(E('h4', {}, _('Step 2: Register WARP account')));
				wizBody.appendChild(E('p', {}, _('A WARP account is required before running scans.')));
				var regBtn = E('button', {
					'class': 'btn cbi-button-action',
					'click': function() {
						startJob('register', [], 'register');
					}
				}, _('Register Account'));
				wizBody.appendChild(regBtn);
			}
			container.appendChild(wizBody);
		}

		// Active / Last Job Panel
		var jobSection = E('div', { 'class': 'cbi-section', 'style': 'display:none;' });
		var jobTitle = E('h3', {}, _('Active Task'));
		var jobMetaEl = E('div', { 'class': 'ws-task-badges' });
		var jobProgressText = E('div', { 'style': 'margin-top:6px; font-weight:600;' });
		var jobProgressBar = E('div', { 'class': 'ws-progress-bar', 'style': 'width:0%;' });
		var jobProgressWrap = E('div', { 'class': 'ws-progress-wrap' }, jobProgressBar);
		var jobFindResult = E('div', { 'style': 'display:none; margin-top:8px;' });
		var jobHintsEl = E('div', { 'style': 'display:none; margin-top:8px;' });
		var jobLogEl = E('pre', { 'class': 'ws-log' });
		var jobStderrWrap = E('details', { 'style': 'margin-top:8px; display:none;' }, [
			E('summary', {}, _('Raw stderr')),
			E('pre', { 'class': 'ws-log' })
		]);

		var stopBtn = E('button', {
			'class': 'btn cbi-button-negative',
			'click': function() {
				if (!currentJobId) return;
				stopBtn.disabled = true;
				ws.rpc.stop(currentJobId).then(function() {
					ui.addNotification(null, E('p', {}, _('Stop signal sent.')), 'info');
				});
			}
		}, _('Stop'));

		var openResultsBtn = E('a', {
			'class': 'btn cbi-button-apply',
			'href': L.url('admin/services/warpscout/results'),
			'style': 'display:none;'
		}, _('Open Results'));

		var jobHeader = E('div', { 'class': 'ws-task-header' }, [
			jobMetaEl,
			E('div', { 'class': 'ws-actions', 'style': 'margin-top:0;' }, [stopBtn, openResultsBtn])
		]);

		jobSection.appendChild(jobTitle);
		jobSection.appendChild(jobHeader);
		jobSection.appendChild(jobProgressText);
		jobSection.appendChild(jobProgressWrap);
		jobSection.appendChild(jobFindResult);
		jobSection.appendChild(jobHintsEl);
		jobSection.appendChild(jobLogEl);
		jobSection.appendChild(jobStderrWrap);
		container.appendChild(jobSection);

		var allPresets = presetsData.presets || [];
		var presetNameMap = {};
		for (var pi = 0; pi < allPresets.length; pi++) {
			presetNameMap[allPresets[pi].id] = _(allPresets[pi].name);
		}

		var currentJobId = null;
		var currentOffset = 0;
		var ndjsonBuf = '';
		var foundEndpointsCount = 0;
		var lastPhase = '';
		var isPolling = false;

		function stopPolling() {
			if (isPolling) {
				isPolling = false;
				try { poll.remove(updateJobOnce); } catch (e) {}
			}
		}

		function updateJobOnce() {
			if (!currentJobId) return Promise.resolve();
			return ws.rpc.getJob(currentJobId, currentOffset).then(function(res) {
				if (!res || !res.ok) return;
				var st = res.status || {};
				var meta = res.meta || {};
				currentOffset = res.next_offset || currentOffset;

				var elapsed = st.finished_at
					? (st.finished_at - (st.started_at || meta.created_at))
					: (Math.floor(Date.now() / 1000) - (st.started_at || meta.created_at));

				var cmdLabel = ws.translateCommand(meta.type);
				var presetLabel = meta.preset_id ? (presetNameMap[meta.preset_id] || meta.preset_id) : '';
				jobMetaEl.innerHTML = '';
				jobMetaEl.appendChild(E('span', { 'class': 'ws-badge ws-badge-info' }, cmdLabel + (presetLabel ? ' — ' + presetLabel : '')));
				var stClass = st.state === 'success' ? 'ws-badge-ok' : ((st.state === 'running' || st.state === 'queued') ? 'ws-badge-info' : 'ws-badge-err');
				jobMetaEl.appendChild(E('span', { 'class': 'ws-badge ' + stClass }, ws.translateState(st.state)));
				jobMetaEl.appendChild(E('span', { 'style': 'font-size:0.92em; opacity:0.9;' }, _('Elapsed: ') + ws.formatDuration(elapsed)));

				var isRunning = (st.state === 'running' || st.state === 'queued');
				jobTitle.textContent = isRunning ? _('Active Task') : _('Last Task');
				stopBtn.style.display = isRunning ? '' : 'none';
				stopBtn.disabled = false;

				if (meta.type === 'scan') {
					var parsed = ws.parseNdjson(ndjsonBuf, res.data || '', res.eof && !isRunning);
					ndjsonBuf = parsed.remainder;
					for (var i = 0; i < parsed.events.length; i++) {
						var ev = parsed.events[i];
						if (ev.event === 'progress') {
							lastPhase = ev.phase;
							var pct = ev.total > 0 ? Math.min(100, Math.round((ev.done / ev.total) * 100)) : 0;
							jobProgressBar.style.width = pct + '%';
							jobProgressText.textContent = _('Phase: %s (%d / %d, %d%%)').format(ws.translatePhase(ev.phase), ev.done, ev.total, pct);
						} else if (ev.event === 'endpoint') {
							foundEndpointsCount++;
							var ep = ev.endpoint;
							jobLogEl.textContent += (ep.endpoint + '  [' + (ep.node || '-') + ']  ' + (ep.seen_as || '-') + '  ping=' + (ep.ping_ms !== null ? ep.ping_ms + 'ms' : '?') + '\n');
						} else if (ev.event === 'error') {
							jobLogEl.textContent += ('ERROR: ' + ev.error + '\n');
						} else if (ev.event === 'done') {
							jobProgressBar.style.width = '100%';
							var r = ev.result || {};
							jobProgressText.textContent = _('Done: %d working / %d total (best: %s)').format(r.working_count || 0, r.total || 0, r.best || '-');
						}
					}
					if (!isRunning && (st.state === 'success' || st.state === 'no_result')) {
						openResultsBtn.style.display = '';
						sessionStorage.setItem('warpscout_last_job', currentJobId);
					}
				} else {
					if (res.data)
						jobLogEl.textContent += res.data;
					jobProgressWrap.style.display = isRunning ? '' : 'none';
					if (isRunning) {
						jobProgressBar.style.width = '100%';
						jobProgressText.textContent = _('Running %s...').format(ws.translateCommand(meta.type));
					} else {
						jobProgressText.textContent = _('Finished (%s)').format(ws.translateState(st.state));
						if ((meta.type === 'find-junk' || meta.type === 'find-sni') && st.state === 'success') {
							var parsedFind = ws.parseFindOutput(meta.type, jobLogEl.textContent);
							if (parsedFind.raw) {
								jobFindResult.style.display = '';
								jobFindResult.innerHTML = '';
								jobFindResult.appendChild(E('div', { 'class': 'alert-message info' }, [
									E('strong', {}, _('Found parameters: ')),
									E('div', { 'class': 'ws-cmd' }, parsedFind.raw),
									E('div', { 'class': 'ws-actions', 'style': 'margin-top:6px;' }, [
										E('button', {
											'class': 'btn cbi-button-apply',
											'click': function() {
												sessionStorage.setItem('warpscout_clone', JSON.stringify({
													command: 'scan',
													proto: meta.type === 'find-junk' ? 'awg' : (meta.proto || 'masque'),
													params: parsedFind.params
												}));
												window.location.href = L.url('admin/services/warpscout/custom');
											}
										}, _('Apply to template')),
										E('button', {
											'class': 'btn cbi-button-neutral',
											'click': function() { clip.copy(parsedFind.raw, _('Found parameters')); }
										}, _('Copy'))
									])
								]));
							}
						}
					}
				}

				if (res.stderr_tail) {
					jobStderrWrap.style.display = '';
					jobStderrWrap.querySelector('pre').textContent = res.stderr_tail;
				}

				if (res.error_hints && res.error_hints.length > 0) {
					jobHintsEl.style.display = '';
					jobHintsEl.innerHTML = '';
					for (var h = 0; h < res.error_hints.length; h++) {
						var hint = res.error_hints[h];
						var box = E('div', { 'class': 'alert-message warning' }, E('p', {}, _(hint.message)));
						if (hint.code === 'no_account' || hint.code === 'no_masque') {
							box.appendChild(E('button', {
								'class': 'btn cbi-button-action',
								'click': function() { startJob('register', [], 'register'); }
							}, _('Register Account')));
						}
						jobHintsEl.appendChild(box);
					}
				}

				jobLogEl.scrollTop = jobLogEl.scrollHeight;

				if (!isRunning && res.eof) {
					stopPolling();
				}
				return isRunning || !res.eof;
			});
		}

		function attachJob(jobId) {
			stopPolling();
			currentJobId = jobId;
			currentOffset = 0;
			ndjsonBuf = '';
			foundEndpointsCount = 0;
			jobLogEl.textContent = '';
			jobFindResult.style.display = 'none';
			jobHintsEl.style.display = 'none';
			jobStderrWrap.style.display = 'none';
			openResultsBtn.style.display = 'none';
			jobProgressBar.style.width = '0%';
			jobProgressWrap.style.display = '';
			jobSection.style.display = '';

			updateJobOnce().then(function(needMore) {
				if (needMore && !isPolling) {
					isPolling = true;
					poll.add(updateJobOnce, 2);
				}
			});
		}

		function startJob(command, args, presetId) {
			ws.rpc.start(command, args, presetId || '', 0, '').then(function(res) {
				if (!res || !res.ok) {
					ui.addNotification(null, E('p', {}, _('Failed to start task: ') + ((res && res.error) || 'unknown')), 'error');
					return;
				}
				attachJob(res.job_id);
			}).catch(function(err) {
				ui.addNotification(null, E('p', {}, _('RPC error: ') + (err && err.message ? err.message : String(err))), 'error');
			});
		}

		if (status.active_job && status.active_job.job_id) {
			attachJob(status.active_job.job_id);
		} else if (jobsList.length > 0) {
			attachJob(jobsList[0].job_id);
		}

		// Presets section
		var presetsSection = E('div', { 'class': 'cbi-section' }, [
			E('h3', {}, _('Presets'))
		]);
		var grid = E('div', { 'class': 'ws-list' });

		for (var i = 0; i < allPresets.length; i++) {
			(function(p) {
				var endpointInput = null;
				var badges = [];
				if (p.slow)
					badges.push(E('span', { 'class': 'ws-badge ws-badge-warn' }, _('Slow')));

				var descLines = [
					E('span', {}, _(p.description)),
					p.warning ? E('div', { 'class': 'ws-badge ws-badge-warn', 'style': 'white-space:normal; margin-top:4px;' }, _(p.warning)) : null
				].filter(Boolean);

				var cmdStr = 'warpscout ' + p.command + ' ' + (p.args || []).join(' ');
				var cardBody = [
					E('div', { 'class': 'ws-card-title' }, [
						E('span', {}, _(p.name)),
						E('span', {}, badges)
					]),
					E('div', { 'style': 'font-size:0.9em; opacity:0.88;' }, descLines),
					E('div', { 'class': 'ws-cmd' }, cmdStr)
				];

				if (p.requires_endpoint) {
					endpointInput = E('input', {
						'type': 'text',
						'class': 'cbi-input-text',
						'placeholder': '162.159.192.1:2408',
						'style': 'width:100%;'
					});
					cardBody.push(endpointInput);
				}

				var disabledReason = null;
				if (p.requires_ipv6 && !status.has_ipv6)
					disabledReason = _('No global IPv6 route detected');

				var runBtn = E('button', {
					'class': 'btn cbi-button-apply',
					'disabled': disabledReason ? true : null,
					'title': disabledReason || '',
					'click': function() {
						var args = (p.args || []).slice();
						if (p.requires_endpoint) {
							var ep = (endpointInput.value || '').trim();
							if (!ep) {
								ui.addNotification(null, E('p', {}, _('Enter outer endpoint IP:port first.')), 'error');
								return;
							}
							for (var k = 0; k < args.length; k++) {
								if (args[k] === '<ENDPOINT>') args[k] = ep;
							}
						}
						startJob(p.command, args, p.id);
					}
				}, _('Run'));

				var copyBtn = E('button', {
					'class': 'btn cbi-button-neutral',
					'click': function() { clip.copy(cmdStr, _(p.name)); }
				}, _('Copy'));

				var cloneBtn = E('button', {
					'class': 'btn cbi-button-neutral',
					'click': function() {
						sessionStorage.setItem('warpscout_clone', JSON.stringify({
							command: p.command,
							args: (p.args || []).join(' ')
						}));
						window.location.href = L.url('admin/services/warpscout/custom');
					}
				}, _('Clone'));

				var acts = [runBtn, copyBtn, cloneBtn];
				if (p.action_hint === 'find-sni-h2') {
					acts.push(E('button', {
						'class': 'btn cbi-button-action',
						'click': function() { startJob('find-sni', ['-p', 'masque-h2'], 'find-sni-h2'); }
					}, _('Find SNI')));
				}

				cardBody.push(E('div', { 'class': 'ws-actions' }, acts));
				if (disabledReason)
					cardBody.push(E('small', { 'style': 'color:#dc3545;' }, disabledReason));

				grid.appendChild(E('div', { 'class': 'ws-card' }, cardBody.filter(Boolean)));
			})(allPresets[i]);
		}
		presetsSection.appendChild(grid);
		container.appendChild(presetsSection);

		// User Templates section
		var templates = presetsData.templates || [];
		if (templates.length > 0) {
			var tplSection = E('div', { 'class': 'cbi-section' }, [
				E('h3', {}, _('Saved Templates'))
			]);
			var tplGrid = E('div', { 'class': 'ws-grid' });
			for (var t = 0; t < templates.length; t++) {
				(function(tpl) {
					var fullCmd = 'warpscout ' + tpl.command + ' ' + tpl.args;
					tplGrid.appendChild(E('div', { 'class': 'ws-card' }, [
						E('div', { 'class': 'ws-card-title' }, tpl.name),
						tpl.description ? E('div', { 'style': 'font-size:0.9em; opacity:0.85;' }, tpl.description) : E('span'),
						E('div', { 'class': 'ws-cmd' }, fullCmd),
						E('div', { 'class': 'ws-actions' }, [
							E('button', {
								'class': 'btn cbi-button-apply',
								'click': function() {
									var tok = val.tokenize(tpl.args || '');
									startJob(tpl.command, tok.tokens || [], tpl.id);
								}
							}, _('Run')),
							E('button', {
								'class': 'btn cbi-button-neutral',
								'click': function() {
									sessionStorage.setItem('warpscout_clone', JSON.stringify({
										command: tpl.command,
										args: tpl.args
									}));
									window.location.href = L.url('admin/services/warpscout/custom');
								}
							}, _('Edit')),
							E('button', {
								'class': 'btn cbi-button-negative',
								'click': function() {
									ws.rpc.deleteTemplate(tpl.id).then(function() { window.location.reload(); });
								}
							}, _('Delete'))
						])
					]));
				})(templates[t]);
			}
			tplSection.appendChild(tplGrid);
			container.appendChild(tplSection);
		}

		return container;
	},

	handleSaveApply: null,
	handleSave: null,
	handleReset: null
});
