#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 VIKINGYFY

FEEDS_PATH="./feeds"
PACKAGE_PATH="./package"

#修补命令统一入口：FIX <名称> <守卫目录> <命令...>
#守卫目录不存在时直接跳过，保证在 bash -e 下不中断
FIX() {
	local NAME=$1
	local GUARD=$2
	shift 2

	[ -d "$GUARD" ] || [ -f "$GUARD" ] || return 0

	echo " "
	if "$@"; then
		echo "$NAME has been fixed!"
	else
		echo "$NAME fix failed; continuing!"
	fi
}

#关闭GnuTLS的TPM2自动探测，避免引入未声明的TSS2依赖
GNUTLS_FILE="$FEEDS_PATH/packages/libs/gnutls/Makefile"
FIX "gnutls" "$GNUTLS_FILE" sed -i '/package.mk/a CONFIGURE_ARGS += --without-tpm2' "$GNUTLS_FILE"

#修改argon主题字体和颜色
ARGON_FILE="$PACKAGE_PATH/luci-theme-argon/luci-app-argon-config/root/etc/config/argon"
FIX "theme-argon" "$ARGON_FILE" sed -i "s/primary '.*'/primary '#31a1a1'/g; s/'0.2'/'0.5'/g; s/'none'/'bing'/g; s/'600'/'normal'/g" "$ARGON_FILE"

#修改aurora菜单式样
AURORA_PATH="$PACKAGE_PATH/luci-app-aurora-config/root/usr/share/aurora"
FIX "theme-aurora" "$AURORA_PATH" find "$AURORA_PATH" -type f -name '*.template' -exec sed -i \
	"s/nav_type '.*'/nav_type 'dropdown'/g; s/struct_radius_base '.*'/struct_radius_base '0.125rem'/g" {} +

#修改natmapt菜单位置
NATMAPT_FILE="$PACKAGE_PATH/luci-app-natmapt/root/usr/share/luci/menu.d/luci-app-natmap.json"
FIX "natmapt" "$NATMAPT_FILE" sed -i "s/network/services/g" "$NATMAPT_FILE"

#修复ttyd 1.7.7在libwebsockets 5.1.0下启动后立即退出的问题（openwrt/packages#31418）
fix_ttyd() {
	local TTYD_DIR=$1
	local PATCH_DIR="$TTYD_DIR/patches"
	local PATCH_FILE="$PATCH_DIR/999-fix-libwebsockets-5.1-uv-loop.patch"

	if ! grep -Eq '^PKG_VERSION:=1\.7\.7[[:space:]]*$' "$TTYD_DIR/Makefile"; then
		echo "ttyd version is not 1.7.7; skipping patch."
		return 0
	fi
	if [ -d "$PATCH_DIR" ] && grep -rq 'uv_run' "$PATCH_DIR"; then
		echo "ttyd libuv loop patch already present; skipping."
		return 0
	fi

	mkdir -p "$PATCH_DIR"
	cat <<'EOF' > "$PATCH_FILE"
--- a/src/server.c
+++ b/src/server.c
@@ -610,7 +610,7 @@ int main(int argc, char **argv) {
     uv_signal_start(&signals[i], signal_cb, sig_nums[i]);
   }
 
-  lws_service(context, 0);
+  uv_run(server->loop, UV_RUN_DEFAULT);
 
   for (int i = 0; i < sig_count; i++) {
     uv_signal_stop(&signals[i]);
EOF
}
TTYD_DIR="$FEEDS_PATH/packages/utils/ttyd"
FIX "ttyd" "$TTYD_DIR/Makefile" fix_ttyd "$TTYD_DIR"
