		// Move only the visible links. Keep LuCI routes, ACLs and plugin callbacks intact.
		var root = document.querySelector('#topmenu');
		if (root) {
			var groups = Array.from(root.querySelectorAll('li > ul.dropdown-menu'));
			var vpn = groups.find(function(list) {
				return list.parentElement.querySelector('a').textContent.trim().toLowerCase() === 'vpn';
			});
			if (vpn) {
				var names = ['rehomeproxy', 'homeproxy', 'fullcomboshark', 'fchomo', 'honk', 'openclash', 'nikkirs', 'daede', 'daed', 'dae'];
				root.querySelectorAll('a[href*="/admin/services/"]').forEach(function(link) {
					var slug = link.getAttribute('href').split('/admin/services/')[1].split(/[/?#]/)[0];
					var key = function(s) { return s.toLowerCase().replace(/[^a-z0-9]/g, ''); };
					if (names.includes(key(slug)) || names.includes(key(link.textContent)))
						vpn.appendChild(link.parentElement);
				});
				// Sort translated labels by character count, keeping ties in menu order.
				var items = Array.from(vpn.children);
				var lengthOf = function(item) {
					return Array.from(item.querySelector('a').textContent.trim()).length;
				};
				items.sort(function(a, b) { return lengthOf(a) - lengthOf(b); });
				items.forEach(function(item) { vpn.appendChild(item); });
			}
		}
