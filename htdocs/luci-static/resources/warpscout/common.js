'use strict';
'require baseclass';
'require rpc';

var callStatus = rpc.declare({ object: 'luci.warpscout', method: 'get_status', expect: {} });
var callDiagnose = rpc.declare({ object: 'luci.warpscout', method: 'diagnose', expect: {} });
var callGetPresets = rpc.declare({ object: 'luci.warpscout', method: 'get_presets', expect: {} });
var callValidate = rpc.declare({ object: 'luci.warpscout', method: 'validate', params: ['command', 'args'], expect: {} });
var callStart = rpc.declare({ object: 'luci.warpscout', method: 'start', params: ['command', 'args', 'preset_id', 'timeout', 'gomemlimit'], expect: {} });
var callStop = rpc.declare({ object: 'luci.warpscout', method: 'stop', params: ['job_id'], expect: {} });
var callGetJob = rpc.declare({ object: 'luci.warpscout', method: 'get_job', params: ['job_id', 'offset'], expect: {} });
var callGetJobResult = rpc.declare({ object: 'luci.warpscout', method: 'get_job_result', params: ['job_id'], expect: {} });
var callListJobs = rpc.declare({ object: 'luci.warpscout', method: 'list_jobs', expect: {} });
var callGetArtifact = rpc.declare({ object: 'luci.warpscout', method: 'get_artifact', params: ['job_id', 'name', 'offset'], expect: {} });
var callSaveConfig = rpc.declare({ object: 'luci.warpscout', method: 'save_config', params: ['job_id', 'artifact', 'name'], expect: {} });
var callListConfigs = rpc.declare({ object: 'luci.warpscout', method: 'list_configs', expect: {} });
var callDeleteConfig = rpc.declare({ object: 'luci.warpscout', method: 'delete_config', params: ['name'], expect: {} });
var callSaveTemplate = rpc.declare({ object: 'luci.warpscout', method: 'save_template', params: ['id', 'name', 'description', 'command', 'args'], expect: {} });
var callDeleteTemplate = rpc.declare({ object: 'luci.warpscout', method: 'delete_template', params: ['id'], expect: {} });
var callCleanupPreview = rpc.declare({ object: 'luci.warpscout', method: 'cleanup_preview', expect: {} });
var callCleanup = rpc.declare({ object: 'luci.warpscout', method: 'cleanup', params: ['categories', 'confirm_account'], expect: {} });
var callAccountInfo = rpc.declare({ object: 'luci.warpscout', method: 'account_info', expect: {} });
var callAccountBackup = rpc.declare({ object: 'luci.warpscout', method: 'account_backup', expect: {} });
var callAccountRestore = rpc.declare({ object: 'luci.warpscout', method: 'account_restore', params: ['content'], expect: {} });
var callAccountImport = rpc.declare({ object: 'luci.warpscout', method: 'account_import', expect: {} });
var callInstallWarpscout = rpc.declare({ object: 'luci.warpscout', method: 'install_warpscout', params: ['version'], expect: {} });
var callSocksTest = rpc.declare({ object: 'luci.warpscout', method: 'socks_test', params: ['port'], expect: {} });
var callForkopInfo = rpc.declare({ object: 'luci.warpscout', method: 'forkop_info', expect: {} });
var callForkopPreview = rpc.declare({ object: 'luci.warpscout', method: 'forkop_preview', params: ['job_id', 'artifact', 'endpoint'], expect: {} });
var callForkopApply = rpc.declare({ object: 'luci.warpscout', method: 'forkop_apply', params: ['job_id', 'artifact', 'tunnel_id', 'endpoint', 'reload'], expect: {} });
var callGetAppLog = rpc.declare({ object: 'luci.warpscout', method: 'get_app_log', params: ['tail_bytes'], expect: {} });
var callClearAppLog = rpc.declare({ object: 'luci.warpscout', method: 'clear_app_log', expect: {} });
var callUpdateApp = rpc.declare({ object: 'luci.warpscout', method: 'update_app', expect: {} });
var callUpdateAppStatus = rpc.declare({ object: 'luci.warpscout', method: 'update_app_status', expect: {} });

return baseclass.extend({
	rpc: {
		getStatus: callStatus,
		diagnose: callDiagnose,
		getPresets: callGetPresets,
		validate: callValidate,
		start: callStart,
		stop: callStop,
		getJob: callGetJob,
		getJobResult: callGetJobResult,
		listJobs: callListJobs,
		getArtifact: callGetArtifact,
		saveConfig: callSaveConfig,
		listConfigs: callListConfigs,
		deleteConfig: callDeleteConfig,
		saveTemplate: callSaveTemplate,
		deleteTemplate: callDeleteTemplate,
		cleanupPreview: callCleanupPreview,
		cleanup: callCleanup,
		accountInfo: callAccountInfo,
		accountBackup: callAccountBackup,
		accountRestore: callAccountRestore,
		accountImport: callAccountImport,
		installWarpscout: callInstallWarpscout,
		socksTest: callSocksTest,
		forkopInfo: callForkopInfo,
		forkopPreview: callForkopPreview,
		forkopApply: callForkopApply,
		getAppLog: callGetAppLog,
		clearAppLog: callClearAppLog,
		updateApp: callUpdateApp,
		updateAppStatus: callUpdateAppStatus
	},

	parseNdjson: function(prevBuf, chunk, isEof) {
		var combined = (prevBuf || '') + (chunk || '');
		var lines = combined.split('\n');
		var remainder = isEof ? '' : lines.pop();
		var events = [];
		for (var i = 0; i < lines.length; i++) {
			var line = lines[i].trim();
			if (!line || line.charAt(0) !== '{')
				continue;
			try {
				events.push(JSON.parse(line));
			} catch (e) {
				// Skip garbled/incomplete line
			}
		}
		if (isEof && remainder && remainder.trim().charAt(0) === '{') {
			try {
				events.push(JSON.parse(remainder.trim()));
				remainder = '';
			} catch (e) {
				// Skip incomplete trailing line
			}
		}
		return { events: events, remainder: remainder };
	},

	parseFindOutput: function(command, stdoutText) {
		var result = { raw: '', params: {} };
		if (!stdoutText) return result;
		var lines = stdoutText.split('\n');
		for (var i = lines.length - 1; i >= 0; i--) {
			var l = lines[i].trim();
			if (l.indexOf('warpscout') >= 0 && l.indexOf('scan') >= 0) {
				result.raw = l;
				break;
			}
		}
		if (!result.raw) return result;

		var flags = ['jc', 'jmin', 'jmax', 'masque-sni'];
		for (var f = 0; f < flags.length; f++) {
			var re = new RegExp('(?:^|\\s)-' + flags[f] + '\\s+([^\\s]+)');
			var m = re.exec(result.raw);
			if (m) result.params[flags[f]] = m[1];
		}
		var i1m = /(?:^|\s)-i1\s+(?:"([^"]+)"|'([^']+)'|([^\s]+))/.exec(result.raw);
		if (i1m) {
			result.params.i1 = i1m[1] || i1m[2] || i1m[3];
		}
		return result;
	},

	maskPrivateKeys: function(text) {
		if (!text) return '';
		return text
			.replace(/(PrivateKey\s*=\s*)([^\r\n]+)/gi, '$1***HIDDEN***')
			.replace(/("private_key"\s*:\s*")([^"]+)(")/gi, '$1***HIDDEN***$3')
			.replace(/(private-key\s*:\s*)([^\r\n]+)/gi, '$1***HIDDEN***');
	},

	formatBytes: function(bytes) {
		var b = Number(bytes || 0);
		if (b < 1024) return b + ' B';
		if (b < 1048576) return (b / 1024).toFixed(1) + ' KB';
		return (b / 1048576).toFixed(2) + ' MB';
	},

	formatDuration: function(sec) {
		var s = Math.max(0, Math.floor(sec || 0));
		var m = Math.floor(s / 60);
		var rem = s % 60;
		return (m > 0 ? m + ' ' + _('m') + ' ' : '') + rem + ' ' + _('s');
	},

	translateState: function(state) {
		var map = {
			'queued': _('Queued'),
			'running': _('Running'),
			'success': _('Success'),
			'no_result': _('No results'),
			'failed': _('Failed'),
			'stopped': _('Stopped'),
			'timeout': _('Timeout'),
			'interrupted': _('Interrupted')
		};
		return map[state] || state || '-';
	},

	translateCommand: function(cmd) {
		var map = {
			'scan': _('Scan'),
			'register': _('Register'),
			'find-junk': _('Find Junk'),
			'find-sni': _('Find SNI'),
			'socks': _('SOCKS')
		};
		return map[cmd] || cmd || '-';
	},

	translatePhase: function(phase) {
		var map = {
			'ports': _('Probing ports'),
			'tunnels': _('Testing tunnels'),
			'speed': _('Measuring speed')
		};
		return map[phase] || phase || '-';
	},

	downloadBlob: function(filename, content) {
		var blob = new Blob([content], { type: 'text/plain;charset=utf-8' });
		var url = URL.createObjectURL(blob);
		var a = document.createElement('a');
		a.href = url;
		a.download = filename;
		document.body.appendChild(a);
		a.click();
		document.body.removeChild(a);
		setTimeout(function() { URL.revokeObjectURL(url); }, 1000);
	},

	fetchFullArtifact: function(jobId, name) {
		var self = this;
		var chunks = [];
		function next(offset) {
			return self.rpc.getArtifact(jobId, name, offset).then(function(res) {
				if (!res || !res.ok)
					throw new Error((res && res.error) || _('Failed to read artifact'));
				chunks.push(res.content || '');
				if (res.eof || !res.content || res.next_offset <= offset)
					return chunks.join('');
				return next(res.next_offset);
			});
		}
		return next(0);
	},

	injectStyles: function() {
		if (document.getElementById('warpscout-styles')) return;
		var style = document.createElement('style');
		style.id = 'warpscout-styles';
		style.textContent = [
			'.ws-grid { display: grid; grid-template-columns: repeat(auto-fill, minmax(280px, 1fr)); gap: 12px; margin-top: 10px; }',
			'.ws-list { display: flex; flex-direction: column; gap: 10px; margin-top: 10px; }',
			'.ws-task-header { display: flex; flex-wrap: wrap; align-items: center; justify-content: space-between; gap: 8px; padding: 10px 12px; border-radius: 6px; border: 1px solid rgba(128,128,128,0.28); background: rgba(128,128,128,0.05); margin-bottom: 8px; }',
			'.ws-task-badges { display: flex; flex-wrap: wrap; align-items: center; gap: 8px; }',
			'.ws-card { border: 1px solid rgba(128,128,128,0.28); border-radius: 6px; padding: 12px; display: flex; flex-direction: column; justify-content: space-between; gap: 8px; background: rgba(128,128,128,0.04); }',
			'.ws-card-title { font-weight: 600; font-size: 1.05em; display: flex; align-items: center; justify-content: space-between; gap: 6px; flex-wrap: wrap; }',
			'.ws-badge { display: inline-block; padding: 2px 7px; border-radius: 4px; font-size: 0.78em; font-weight: 600; }',
			'.ws-badge-ok { background: rgba(40,167,69,0.18); color: #28a745; }',
			'.ws-badge-warn { background: rgba(255,193,7,0.22); color: #b58100; }',
			'.ws-badge-err { background: rgba(220,53,69,0.18); color: #dc3545; }',
			'.ws-badge-info { background: rgba(0,123,255,0.16); color: #007bff; }',
			'.ws-cmd { font-family: monospace; font-size: 0.85em; padding: 6px 8px; border-radius: 4px; background: rgba(128,128,128,0.1); word-break: break-all; }',
			'.ws-actions { display: flex; flex-wrap: wrap; gap: 6px; margin-top: 4px; }',
			'.ws-progress-wrap { width: 100%; height: 10px; border-radius: 5px; background: rgba(128,128,128,0.2); overflow: hidden; margin: 6px 0; }',
			'.ws-progress-bar { height: 100%; background: #007bff; transition: width 0.3s ease; }',
			'.ws-log { font-family: monospace; font-size: 0.84em; max-height: 260px; overflow: auto; padding: 8px; border-radius: 4px; border: 1px solid rgba(128,128,128,0.25); background: rgba(0,0,0,0.06); white-space: pre-wrap; word-break: break-word; }',
			'.ws-table-wrap { overflow-x: auto; width: 100%; }',
			'.ws-kv { display: grid; grid-template-columns: repeat(auto-fit, minmax(180px, 1fr)); gap: 10px; margin-bottom: 12px; }'
		].join('\n');
		document.head.appendChild(style);
	}
});
