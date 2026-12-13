#!/bin/bash
#
# Copyright (c) 2019-2020 P3TERX <https://p3terx.com>
#
# This is free software, licensed under the MIT License.
# See /LICENSE for more information.
#
# https://github.com/P3TERX/Actions-OpenWrt
# File name: diy-part2.sh
# Description: OpenWrt DIY script part 2 (After Update feeds)
#
# Customized for CMCC RAX3000M (NAND) as a wired AP + switch behind the
# main router 192.168.0.1. This device itself is 192.168.0.2.
# Wired-mesh roaming with the main router's alizhi-5G: same SSID,
# WPA2/WPA3 mixed, channel 149/HE80 (main is on 36), 802.11k on,
# 802.11r off (closed driver has no mobility-domain setting). No usteer: the closed mtwifi AP is not hostapd-managed, so
# usteer would see no BSS/STA data on this side. WiFi key below is a
# TEMPORARY password - change it to the main router's alizhi-5G
# password right after first login.

# Pure-AP slimming: drop download/storage/router plugins that belong
# on the main router or a NAS, not on an AP+switch. Kept: mtwifi-cfg,
# turboacc-mtk, ttyd, firewall, package-manager and small tools
# (htop/nano/tcpdump/ethtool/openssh-sftp). Dependencies that nothing
# else needs fall away at defconfig.
for p in \
    luci-app-aria2 luci-i18n-aria2-zh-cn aria2 aria2-openssl \
    luci-app-openlist2 luci-i18n-openlist2-zh-cn openlist2 \
    luci-app-lucky luci-i18n-lucky-zh-cn lucky \
    luci-app-diskman luci-i18n-diskman-zh-cn \
    luci-app-diskman_INCLUDE_btrfs_progs luci-app-diskman_INCLUDE_lsblk \
    btrfs-progs lsblk blkid parted smartmontools e2fsprogs ntfs3-mount \
    luci-app-ksmbd luci-i18n-ksmbd-zh-cn ksmbd-server \
    luci-app-hd-idle luci-i18n-hd-idle-zh-cn hd-idle \
    luci-app-upnp luci-i18n-upnp-zh-cn miniupnpd-nftables \
    luci-app-eqos-mtk luci-i18n-eqos-mtk-zh-cn \
    luci-app-wrtbwmon luci-i18n-wrtbwmon-zh-cn \
    luci-app-autoreboot luci-i18n-autoreboot-zh-cn \
    block-mount blockd \
    kmod-usb-storage kmod-usb-storage-extras kmod-usb-storage-uas \
    kmod-fs-autofs4 kmod-fs-btrfs kmod-fs-exfat kmod-fs-ext4 \
    kmod-fs-ksmbd kmod-fs-msdos kmod-fs-netfs kmod-fs-ntfs3 \
    kmod-fs-smbfs-common kmod-fs-vfat
do
    sed -i "s/^CONFIG_PACKAGE_${p}=y/# CONFIG_PACKAGE_${p} is not set/" .config
done
echo "Slimmed .config; remaining LuCI apps:"
grep -E '^CONFIG_PACKAGE_luci-app-[a-z0-9_-]+=y' .config || true

# --- AP + switch preset, applied on first boot (clean config only) ---
mkdir -p files/etc/uci-defaults
cat > files/etc/uci-defaults/99zz-ap-switch <<'EOF'
#!/bin/sh
# RAX3000M as AP + switch: management 192.168.0.2/24, gateway/DNS
# 192.168.0.1 (main router). WAN port is merged into br-lan so all
# four ports work as switch ports; uplink may use any port.
# DHCP/RA/DHCPv6 server off - clients get addresses from main router.
[ -n "$IPKG_INSTROOT" ] && exit 0

WANDEV="$(uci -q get network.wan.device)"
for d in $(uci show network | sed -n 's/^network\.\(@device\[[0-9]*\]\)=device$/\1/p'); do
    if [ "$(uci -q get "network.$d.name")" = 'br-lan' ] && [ -n "$WANDEV" ]; then
        case " $(uci -q get "network.$d.ports") " in
            *" $WANDEV "*) ;;
            *) uci add_list "network.$d.ports=$WANDEV" ;;
        esac
    fi
done

uci set network.lan.proto='static'
uci set network.lan.ipaddr='192.168.0.2'
uci set network.lan.netmask='255.255.255.0'
uci set network.lan.gateway='192.168.0.1'
uci -q delete network.lan.dns
uci add_list network.lan.dns='192.168.0.1'
uci -q delete network.lan.ip6assign
uci -q delete network.globals.ula_prefix
uci -q delete network.wan
uci -q delete network.wan6
uci set network.lan.delegate='0'
uci set network.lan.ipv6='0'
uci commit network

uci set dhcp.lan.ignore='1'
uci set dhcp.lan.ra='disabled'
uci set dhcp.lan.dhcpv6='disabled'
uci set dhcp.lan.ndp='disabled'
uci set 'dhcp.@dnsmasq[0].noresolv=1'
uci -q delete 'dhcp.@dnsmasq[0].server'
uci add_list 'dhcp.@dnsmasq[0].server=192.168.0.1'
uci commit dhcp

# Drop the now-unused WAN firewall zone and its forwardings.
i=$(uci show firewall | grep -c '^firewall\.@zone\[[0-9]*\]=zone$')
while [ "$i" -gt 0 ]; do
    i=$((i - 1))
    [ "$(uci -q get "firewall.@zone[$i].name")" = 'wan' ] && uci delete "firewall.@zone[$i]"
done
i=$(uci show firewall | grep -c '^firewall\.@forwarding\[[0-9]*\]=forwarding$')
while [ "$i" -gt 0 ]; do
    i=$((i - 1))
    if [ "$(uci -q get "firewall.@forwarding[$i].dest")" = 'wan' ] || \
       [ "$(uci -q get "firewall.@forwarding[$i].src")" = 'wan' ]; then
        uci delete "firewall.@forwarding[$i]"
    fi
done
uci set 'firewall.@defaults[0].forward=ACCEPT'
uci set 'firewall.@defaults[0].flow_offloading=0'
uci set 'firewall.@defaults[0].flow_offloading_hw=0'
uci commit firewall

uci set 'system.@system[0].hostname=RAX3000M-AP'
uci set 'system.@system[0].timezone=CST-8'
uci set 'system.@system[0].zonename=Asia/Shanghai'
uci commit system

uci set luci.main.lang='zh_cn'
uci commit luci

/etc/init.d/odhcpd disable 2>/dev/null
exit 0
EOF
chmod 0755 files/etc/uci-defaults/99zz-ap-switch
echo "AP+switch preset installed: files/etc/uci-defaults/99zz-ap-switch"

# --- Wired-mesh roaming preset ---
# Wireless config is generated by mtwifi detect on first boot, possibly
# after uci-defaults run, so apply the WiFi preset from a one-shot
# late init script instead.
mkdir -p files/etc/init.d files/etc/rc.d
cat > files/etc/init.d/zz-ap-mesh <<'EOF'
#!/bin/sh /etc/rc.common
# One-shot wired-mesh preset: mirror main router alizhi-5G on 5G.
# TEMPORARY key Mesh12345 - change to the main router password ASAP.
START=99

apply_mesh() {
    [ -f /etc/.zz-ap-mesh-done ] && return 0
    i=0
    while [ ! -f /etc/config/wireless ] && [ "$i" -lt 15 ]; do
        sleep 1
        i=$((i + 1))
    done
    [ -f /etc/config/wireless ] || return 0

    R5=''
    R2=''
    for d in $(uci show wireless | sed -n 's/^wireless\.\([A-Za-z0-9_]*\)=wifi-device$/\1/p'); do
        case "$(uci -q get "wireless.$d.band")" in
            5g) R5="$d" ;;
            2g) R2="$d" ;;
        esac
    done
    [ -n "$R5" ] || return 0

    uci set "wireless.$R5.country=US"
    uci set "wireless.$R5.channel=149"
    uci set "wireless.$R5.htmode=HE80"
    uci set "wireless.$R5.disabled=0"

    IF5=''
    IF2=''
    for s in $(uci show wireless | sed -n 's/^wireless\.\([A-Za-z0-9_]*\)=wifi-iface$/\1/p'); do
        [ "$(uci -q get "wireless.$s.device")" = "$R5" ] && IF5="$s"
        [ -n "$R2" ] && [ "$(uci -q get "wireless.$s.device")" = "$R2" ] && IF2="$s"
    done
    if [ -z "$IF5" ]; then
        IF5='mesh5g'
        uci set "wireless.$IF5=wifi-iface"
        uci set "wireless.$IF5.device=$R5"
    fi
    uci set "wireless.$IF5.network=lan"
    uci set "wireless.$IF5.mode=ap"
    uci set "wireless.$IF5.ssid=alizhi-5G"
    uci set "wireless.$IF5.encryption=sae-mixed"
    uci set "wireless.$IF5.key=Mesh12345"
    uci set "wireless.$IF5.disabled=0"
    # mtwifi-cfg maps ieee80211k -> RRMEnable. 802.11r stays OFF on
    # both sides: the closed driver exposes FtSupport only, with no
    # mobility-domain (MDID) setting, so FT cannot match the main
    # router. Roaming relies on same SSID + 802.11k/v + client choice.
    uci set "wireless.$IF5.ieee80211k=1"
    uci set "wireless.$IF5.ieee80211r=0"
    uci set "wireless.$IF5.ieee80211v=1"
    uci set "wireless.$IF5.bss_transition=1"

    # Only alizhi-5G joins the mesh; do not leave the default open
    # 2.4G SSID broadcasting into the LAN.
    [ -n "$IF2" ] && uci set "wireless.$IF2.disabled=1"
    uci commit wireless

    touch /etc/.zz-ap-mesh-done
    /etc/init.d/zz-ap-mesh disable 2>/dev/null
    wifi up >/dev/null 2>&1
    return 0
}

boot() { apply_mesh; }
start() { apply_mesh; }
EOF
chmod 0755 files/etc/init.d/zz-ap-mesh
ln -sf ../init.d/zz-ap-mesh files/etc/rc.d/S99zz-ap-mesh
echo "Wired-mesh preset installed: alizhi-5G ch149 HE80, 802.11k on, 802.11r off"
