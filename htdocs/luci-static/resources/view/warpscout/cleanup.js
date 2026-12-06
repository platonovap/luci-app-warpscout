'use strict';
'require view';
'require ui';
'require warpscout.common as ws';

return view.extend({
	load: function() {
		return ws.rpc.cleanupPreview();
	},

	render: function(data) {
		ws.injectStyles();
		var cats = (data && data.categories) || {};

		var container = E('div', { 'class': 'cbi-map' }, [
			E('h2', {}, _('Warpscout — Cleanup')),
			E('div', { 'class': 'cbi-map-descr' }, _('Remove temporary job files, reports, caches, or stored data. Active job files are never touched.'))
		]);

		var defs = [
			['job_logs', _('Job logs and temporary files'), true],
			['job_reports', _('Job reports (report.txt)'), true],
			['job_configs', _('Temporary job configs'), true],
			['version_cache', _('Version check cache (/tmp/warpscout-latest-version-*)'), true],
			['cli_reports', _('CLI reports (/root/warpscout-report-*, /tmp/warpscout-report-*)'), false],
			['saved_configs', _('Saved configs (/etc/warpscout/configs/)'), false],
			['templates', _('Custom UCI templates'), false],
			['account', _('WARP Account (/etc/warpscout/account.json)'), false]
		];

		var checkboxes = {};
		var rows = defs.map(function(d) {
			var key = d[0], label = d[1], defChecked = d[2];
			var info = cats[key] || { count: 0, bytes: 0, items: [] };
			var cb = E('input', { 'type': 'checkbox', 'checked': defChecked ? 'checked' : null });
			checkboxes[key] = cb;

			var previewList = info.items && info.items.length > 0
				? E('details', {}, [
					E('summary', {}, _('Show files (%d)').format(info.items.length)),
					E('pre', { 'class': 'ws-log' }, info.items.join('\n'))
				])
				: E('span', { 'style': 'opacity:0.6;' }, _('(empty)'));

			return E('tr', { 'class': 'tr' }, [
				E('td', { 'class': 'td' }, cb),
				E('td', { 'class': 'td' }, label),
				E('td', { 'class': 'td' }, String(info.count || 0)),
				E('td', { 'class': 'td' }, ws.formatBytes(info.bytes || 0)),
				E('td', { 'class': 'td' }, previewList)
			]);
		});

		var cleanBtn = E('button', {
			'class': 'btn cbi-button-negative',
			'click': function() {
				var selected = [];
				for (var k in checkboxes) {
					if (checkboxes[k].checked) selected.push(k);
				}
				if (selected.length === 0) {
					ui.addNotification(null, E('p', {}, _('Select at least one category.')), 'info');
					return;
				}
				var hasAcc = selected.indexOf('account') >= 0;
				ui.showModal(_('Confirm Cleanup'), [
					E('p', {}, _('Delete selected categories (%s)?').format(selected.join(', '))),
					hasAcc ? E('p', { 'style': 'color:#dc3545; font-weight:600;' }, _('WARNING: You selected WARP Account deletion! You will need to re-register or restore from backup.')) : null,
					E('div', { 'class': 'right' }, [
						E('button', { 'class': 'btn cbi-button-neutral', 'click': ui.hideModal }, _('Cancel')),
						' ',
						E('button', {
							'class': 'btn cbi-button-negative',
							'click': function() {
								ws.rpc.cleanup(selected, hasAcc).then(function(r) {
									ui.hideModal();
									if (r && r.ok) {
										ui.addNotification(null, E('p', {}, _('Deleted %d items.').format(r.deleted || 0)), 'info');
										window.location.reload();
									} else {
										ui.addNotification(null, E('p', {}, _('Cleanup failed')), 'error');
									}
								});
							}
						}, _('Delete Selected'))
					])
				].filter(Boolean));
			}
		}, _('Clean Selected'));

		container.appendChild(E('div', { 'class': 'cbi-section' }, [
			E('div', { 'class': 'ws-table-wrap' }, [
				E('table', { 'class': 'table' }, [
					E('tr', { 'class': 'tr table-titles' }, [
						E('th', { 'class': 'th' }, ''),
						E('th', { 'class': 'th' }, _('Category')),
						E('th', { 'class': 'th' }, _('Items')),
						E('th', { 'class': 'th' }, _('Size')),
						E('th', { 'class': 'th' }, _('Preview'))
					])
				].concat(rows))
			]),
			E('div', { 'class': 'ws-actions', 'style': 'margin-top:12px;' }, [cleanBtn])
		]));

		return container;
	},

	handleSaveApply: null,
	handleSave: null,
	handleReset: null
});
