'use strict';
'require baseclass';
'require ui';

return baseclass.extend({
	copy: function(text, label) {
		var self = this;
		if (window.isSecureContext && navigator.clipboard && navigator.clipboard.writeText) {
			return navigator.clipboard.writeText(text).then(function() {
				ui.addNotification(null, E('p', {}, _('Copied to clipboard') + (label ? ': ' + label : '')), 'info');
				return true;
			}).catch(function() {
				return self._fallbackCopy(text, label);
			});
		}
		return Promise.resolve(this._fallbackCopy(text, label));
	},

	_fallbackCopy: function(text, label) {
		var ta = document.createElement('textarea');
		ta.value = text;
		ta.setAttribute('readonly', '');
		ta.style.position = 'fixed';
		ta.style.top = '-9999px';
		ta.style.left = '-9999px';
		document.body.appendChild(ta);
		ta.select();
		ta.setSelectionRange(0, text.length);
		var ok = false;
		try {
			ok = document.execCommand('copy');
		} catch (e) {
			ok = false;
		}
		document.body.removeChild(ta);
		if (ok) {
			ui.addNotification(null, E('p', {}, _('Copied to clipboard') + (label ? ': ' + label : '')), 'info');
			return true;
		}
		this._showCopyModal(text, label);
		return false;
	},

	_showCopyModal: function(text, label) {
		var ta = E('textarea', {
			'class': 'cbi-input-textarea',
			'readonly': 'readonly',
			'rows': '10',
			'style': 'width:100%; font-family:monospace;'
		}, text);

		ui.showModal(label || _('Copy text'), [
			E('p', {}, _('Automatic clipboard copy is unavailable over HTTP in this browser. Press Ctrl+C (Cmd+C) to copy:')),
			ta,
			E('div', { 'class': 'right' }, [
				E('button', {
					'class': 'btn cbi-button-neutral',
					'click': ui.hideModal
				}, _('Close'))
			])
		]);
		setTimeout(function() {
			ta.focus();
			ta.select();
		}, 50);
	}
});
