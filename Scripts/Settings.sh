#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 VIKINGYFY

if [[ "$WRT_CONFIG" == "IPQ60XX-WIFI-NO" ]]; then
	WRT_THEME=argon
	# GENERAL.txt 后合并，在这里关闭有线版不需要的多机型选项和额外软件包。
	sed -i -E \
		-e 's/^(CONFIG_TARGET_(MULTI_PROFILE|PER_DEVICE_ROOTFS))=y$/\1=n/' \
		-e 's/^(CONFIG_PACKAGE_luci-app-(homeproxy|gecoosac|diskmanager|samba4|natmapt|wolultra))=y$/\1=n/' \
		-e 's/^(CONFIG_PACKAGE_(stuntman-client|kmod-wireguard))=[ym]$/\1=n/' .config
	# 移除设备定义中默认附带的无线板级数据和固件。
	sed -i -E '/^[[:space:]]*DEVICE_PACKAGES[[:space:]]/s/[[:space:]]+(ipq-wifi-|ath11k-firmware-|kmod-ath11k)[^[:space:]]*//g' \
		./target/linux/qualcommax/image/ipq60xx.mk
fi

# x86 主路由首次初始化时使用现有的四口 LAN/WAN 分配。
if [[ "$WRT_CONFIG" == "X86" ]]; then
	cat > ./target/linux/x86/base-files/etc/board.d/03_cnction_network <<'BOARD_EOF'
#!/bin/sh
. /lib/functions/system.sh
. /lib/functions/uci-defaults.sh

[ "$(board_name)" = 'cnction-j4125-4l-i225' ] || exit 0
board_config_update
ucidef_set_interface_lan 'eth0 eth2 eth3'
ucidef_set_interface_wan 'eth1' 'pppoe'
board_config_flush
BOARD_EOF
	chmod 755 ./target/linux/x86/base-files/etc/board.d/03_cnction_network
fi

#移除luci-app-attendedsysupgrade
find ./feeds/luci/collections/ -type f -name "Makefile" -exec sed -i "/attendedsysupgrade/d" {} +
#修改默认主题
find ./feeds/luci/collections/ -type f -name "Makefile" -exec sed -i "s/luci-theme-bootstrap/luci-theme-$WRT_THEME/g" {} +
#修改immortalwrt.lan关联IP
find ./feeds/luci/modules/luci-mod-system/ -type f -name "flash.js" -exec sed -i "s/192\.168\.[0-9]*\.[0-9]*/$WRT_IP/g" {} +
#添加编译日期标识
find ./feeds/luci/modules/luci-mod-status/ -type f -name "10_system.js" -exec sed -i "s/(\(luciversion || ''\))/(\1) + (' \/ $WRT_MARK-$WRT_DATE')/g" {} +
#将编译日期拼入LuCI静态资源?v=参数，升级固件后自动失效浏览器旧JS缓存
find ./feeds/luci/modules/luci-base/ -type f -name "dispatcher.uc" -exec sed -i "s/let res = { luciname, luciversion };/let res = { luciname, luciversion: luciversion + '-$WRT_DATE' };/g" {} +

#修改默认WIFI账号密码
WIFI_UC="./package/network/config/wifi-scripts/files/lib/wifi/mac80211.uc"
ROUTER_TOOL="./package/emortal/luci-app-router-tool/root/etc/config/router-tool"
for file in "$ROUTER_TOOL" "$WIFI_UC"; do
	[ -f "$file" ] && sed -i "s/ssid '.*'/ssid '$WRT_SSID'/g; s/key '.*'/key '$WRT_WORD'/g" "$file"
done

CFG_FILE="./package/base-files/files/bin/config_generate"
#修改默认IP地址
sed -i "s/192\.168\.[0-9]*\.[0-9]*/$WRT_IP/g" $CFG_FILE
#修改默认主机名
sed -i "s/hostname='.*'/hostname='$WRT_NAME'/g" $CFG_FILE

#配置文件修改
echo "CONFIG_PACKAGE_luci=y" >> ./.config
echo "CONFIG_LUCI_LANG_zh_Hans=y" >> ./.config
echo "CONFIG_PACKAGE_luci-theme-$WRT_THEME=y" >> ./.config
echo "CONFIG_PACKAGE_luci-app-$WRT_THEME=y" >> ./.config
echo "CONFIG_PACKAGE_luci-app-$WRT_THEME-config=y" >> ./.config

#引入私有扩展配置
if [ -f "$GITHUB_WORKSPACE/Config/PRIVATE.txt" ]; then
	echo "Applying private configurations from PRIVATE.txt..."
	cat $GITHUB_WORKSPACE/Config/PRIVATE.txt >> ./.config
fi

#手动调整的插件
if [ -n "$WRT_PACKAGE" ]; then
	echo -e "$WRT_PACKAGE" >> ./.config
fi

#高通平台调整
DTS_PATH="./target/linux/qualcommax/dts/"
if [[ "${WRT_TARGET^^}" == *"QUALCOMMAX"* ]]; then
	#无WIFI配置调整Q6大小
	if [[ "$WRT_WIFI" == "WIFI-NO" ]]; then
		find $DTS_PATH -type f ! -iname '*nowifi*' -exec sed -i -E 's/ipq(6018|8074)\.dtsi/ipq\1-nowifi.dtsi/g' {} +
		echo "qualcommax set up nowifi successfully!"
	fi
fi
