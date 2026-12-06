include $(TOPDIR)/rules.mk

LUCI_TITLE:=LuCI support for WARPSCOUT
LUCI_DEPENDS:=+luci-base +rpcd-mod-ucode +ucode-mod-fs +ucode-mod-uci +ucode-mod-ubus +ca-bundle
LUCI_PKGARCH:=all

PKG_NAME:=luci-app-warpscout
PKG_VERSION:=0.1.2
PKG_RELEASE:=1
PKG_LICENSE:=MIT

define Package/luci-app-warpscout/conffiles
/etc/config/warpscout
endef

define Package/luci-app-warpscout/postinst
#!/bin/sh
[ -n "$${IPKG_INSTROOT}" ] && exit 0
chmod 755 /usr/libexec/warpscout/*.sh 2>/dev/null || true
rm -rf /tmp/luci-indexcache* /tmp/luci-modulecache 2>/dev/null || true
/etc/init.d/rpcd restart 2>/dev/null || true
exit 0
endef

define Package/luci-app-warpscout/prerm
#!/bin/sh
[ -n "$${IPKG_INSTROOT}" ] && exit 0
if [ -f /tmp/warpscout/lock ]; then
	job_dir="$$(sed -n '2p' /tmp/warpscout/lock 2>/dev/null || true)"
	if [ -n "$$job_dir" ] && [ -x /usr/libexec/warpscout/stop.sh ]; then
		: >"$$job_dir/stop.flag"
		/usr/libexec/warpscout/stop.sh "$$job_dir" scan || true
	fi
fi
exit 0
endef

include $(TOPDIR)/feeds/luci/luci.mk

# call BuildPackage - OpenWrt buildroot signature
