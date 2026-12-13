include $(TOPDIR)/rules.mk

PKG_NAME:=ispchoose
PKG_VERSION:=0.1.0
PKG_RELEASE:=1
PKG_LICENSE:=MIT
PKG_LICENSE_FILES:=LICENSE
PKG_MAINTAINER:=jihebube

include $(INCLUDE_DIR)/package.mk

define Package/$(PKG_NAME)
  SECTION:=luci
  CATEGORY:=LuCI
  SUBMENU:=3. Applications
  TITLE:=LuCI device WAN line pinning
  DEPENDS:=+luci-base +rpcd +mwan3
  PKGARCH:=all
endef

define Package/$(PKG_NAME)/description
  Pin LAN devices to a detected mwan3 WAN line by MAC.
endef

define Build/Compile
endef

define Package/$(PKG_NAME)/install
	$(INSTALL_DIR) $(1)/usr/lib/ispchoose
	$(INSTALL_DATA) ./root/usr/lib/ispchoose/apply.sh $(1)/usr/lib/ispchoose/apply.sh
	chmod 0755 $(1)/usr/lib/ispchoose/apply.sh
	$(INSTALL_DIR) $(1)/etc/config $(1)/etc/init.d $(1)/usr/libexec/rpcd
	$(INSTALL_CONF) ./root/etc/config/ispchoose $(1)/etc/config/ispchoose
	$(INSTALL_BIN) ./root/etc/init.d/ispchoose $(1)/etc/init.d/ispchoose
	$(INSTALL_BIN) ./root/usr/libexec/rpcd/luci.ispchoose $(1)/usr/libexec/rpcd/luci.ispchoose
	$(INSTALL_DIR) $(1)/usr/share/luci/menu.d $(1)/usr/share/rpcd/acl.d
	$(INSTALL_DATA) ./root/usr/share/luci/menu.d/ispchoose.json $(1)/usr/share/luci/menu.d/
	$(INSTALL_DATA) ./root/usr/share/rpcd/acl.d/ispchoose.json $(1)/usr/share/rpcd/acl.d/
	$(INSTALL_DIR) $(1)/www/luci-static/resources/view/ispchoose
	$(INSTALL_DATA) ./htdocs/luci-static/resources/view/ispchoose/devices.js $(1)/www/luci-static/resources/view/ispchoose/
	$(INSTALL_DIR) $(1)/etc/rc.d
	$(LN) ../init.d/ispchoose $(1)/etc/rc.d/S99ispchoose
	$(LN) ../init.d/ispchoose $(1)/etc/rc.d/K10ispchoose
endef

define Package/$(PKG_NAME)/conffiles
/etc/config/ispchoose
endef

define Package/$(PKG_NAME)/postinst
#!/bin/sh
[ -n "$${IPKG_INSTROOT}" ] || {
	[ -x /etc/init.d/ispchoose ] && /etc/init.d/ispchoose enable
	[ -x /etc/init.d/ispchoose ] && /etc/init.d/ispchoose start >/dev/null 2>&1 || true
	rm -f /tmp/luci-indexcache.*
	rm -rf /tmp/luci-modulecache/
	/etc/init.d/rpcd reload 2>/dev/null
}
exit 0
endef

define Package/$(PKG_NAME)/prerm
#!/bin/sh
[ -z "$${IPKG_INSTROOT}" ] || exit 0
if [ -x /usr/lib/ispchoose/apply.sh ]; then
	/usr/lib/ispchoose/apply.sh clear || exit 1
elif [ -x /etc/init.d/ispchoose ]; then
	/etc/init.d/ispchoose stop || exit 1
else
	/usr/sbin/nft delete table inet ispchoose || {
		tables=$$(/usr/sbin/nft list tables) || exit 1
		if echo "$$tables" | grep -qx 'table inet ispchoose'; then exit 1; fi
	}
fi
exit 0
endef

$(eval $(call BuildPackage,$(PKG_NAME)))
