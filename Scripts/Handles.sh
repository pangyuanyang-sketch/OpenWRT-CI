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

#保持原版argon默认关闭在线壁纸，不启用bing
ARGON_FILE="$PACKAGE_PATH/luci-theme-argon/root/etc/config/argon"
FIX "theme-argon" "$ARGON_FILE" sed -i "s/online_wallpaper '.*'/online_wallpaper 'none'/g" "$ARGON_FILE"

#修复argon左侧一级菜单悬停背景色过渡闪烁（移除0.15s延迟过渡，与右侧箭头即时同步）
ARGON_ADMIN_CSS="$PACKAGE_PATH/luci-theme-argon/htdocs/luci-static/argon/css/admin.css"
fix_argon_sidebar_hover() {
	local css="$1"
	grep -q 'argon-sidebar-hover-fix' "$css" && return 0
	cat >> "$css" << 'EOF'

/* argon-sidebar-hover-fix: disable sidebar top-level hover transition flicker */
@media (hover: hover) {
  .main-left .nav > li > :is(a, button):first-child,
  .main-left .nav > li > :is(a, button):first-child .menu-icon {
    transition: none !important;
  }
}
EOF
}
FIX "theme-argon-hover" "$ARGON_ADMIN_CSS" fix_argon_sidebar_hover "$ARGON_ADMIN_CSS"

#修改aurora菜单式样
AURORA_PATH="$PACKAGE_PATH/luci-app-aurora-config/root/usr/share/aurora"
FIX "theme-aurora" "$AURORA_PATH" find "$AURORA_PATH" -type f -name '*.template' -exec sed -i \
	"s/nav_type '.*'/nav_type 'dropdown'/g; s/struct_radius_base '.*'/struct_radius_base '0.125rem'/g" {} +

#修改natmapt菜单位置
NATMAPT_FILE="$PACKAGE_PATH/luci-app-natmapt/root/usr/share/luci/menu.d/luci-app-natmap.json"
FIX "natmapt" "$NATMAPT_FILE" sed -i "s/network/services/g" "$NATMAPT_FILE"

#修复momo rpcd并发下system()/popen()被SIGCHLD打断导致版本空白和get_paths返回空对象
MOMO_REPO_DIR="$PACKAGE_PATH/OpenWrt-momo"
fix_momo_rpcd() {
	local momo_rpcd="$1/luci-app-momo/root/usr/share/rpcd/ucode/luci.momo"
	local momo_inc="$1/momo/files/ucode/include.uc"
	python3 - "$momo_rpcd" "$momo_inc" << 'PYEOF'
import os
import re
import sys

momo_rpcd, momo_inc = sys.argv[1], sys.argv[2]

if os.path.isfile(momo_inc):
    with open(momo_inc, "r", encoding="utf-8", newline="") as f:
        src = f.read()
    if "profiles_dir: '/etc/momo/profiles'" not in src:
        pattern = re.compile(r"export function get_paths\(\)\s*\{.*?\n\};", re.DOTALL)
        replacement = (
            "export function get_paths() {\n"
            "\treturn {\n"
            "\t\thome_dir: '/etc/momo',\n"
            "\t\tprofiles_dir: '/etc/momo/profiles',\n"
            "\t\tsubscriptions_dir: '/etc/momo/subscriptions',\n"
            "\t\trun_dir: '/etc/momo/run',\n"
            "\t\trun_profile_path: '/etc/momo/run/config.json',\n"
            "\t\tucode_dir: '/etc/momo/ucode',\n"
            "\t\tinclude_uc: '/etc/momo/ucode/include.uc',\n"
            "\t\thijack_ut: '/etc/momo/ucode/hijack.ut',\n"
            "\t\tsh_dir: '/etc/momo/scripts',\n"
            "\t\tinclude_sh: '/etc/momo/scripts/include.sh',\n"
            "\t\tfirewall_include_sh: '/etc/momo/scripts/firewall_include.sh',\n"
            "\t\tdebug_sh: '/etc/momo/scripts/debug.sh',\n"
            "\t\tfirewall_dir: '/etc/momo/firewall',\n"
            "\t\tgeoip_cn_nft: '/etc/momo/firewall/geoip_cn.nft',\n"
            "\t\tgeoip6_cn_nft: '/etc/momo/firewall/geoip6_cn.nft',\n"
            "\t\tlog_dir: '/var/log/momo',\n"
            "\t\tapp_log_path: '/var/log/momo/app.log',\n"
            "\t\tcore_log_path: '/var/log/momo/core.log',\n"
            "\t\tdebug_log_path: '/var/log/momo/debug.log',\n"
            "\t\ttemp_dir: '/var/run/momo',\n"
            "\t\tpid_file_path: '/var/run/momo/momo.pid',\n"
            "\t\tstarted_flag_path: '/var/run/momo/started.flag',\n"
            "\t\thijacked_flag_path: '/var/run/momo/hijacked.flag',\n"
            "\t\tbridge_nf_call_iptables_flag_path: '/var/run/momo/bridge_nf_call_iptables.flag',\n"
            "\t\tbridge_nf_call_ip6tables_flag_path: '/var/run/momo/bridge_nf_call_ip6tables.flag'\n"
            "\t};\n"
            "};"
        )
        new_src, count = pattern.subn(replacement, src, count=1)
        if count != 1:
            sys.exit("momo include.uc get_paths() pattern not matched")
        with open(momo_inc, "w", encoding="utf-8", newline="") as f:
            f.write(new_src)

if os.path.isfile(momo_rpcd):
    with open(momo_rpcd, "r", encoding="utf-8", newline="") as f:
        src = f.read()
    if "extract_field(" not in src:
        src = src.replace("import { popen } from 'fs';", "import { popen, readfile } from 'fs';", 1)
        pattern = re.compile(r"\tversion:\s*\{.*?\n\t\},(?=\n\tprofile:\s*\{)", re.DOTALL)
        replacement = (
            "\tversion: {\n"
            "\t\tcall: function() {\n"
            "\t\t\tfunction extract_field(buf, header, field) {\n"
            "\t\t\t\tif (!buf)\n"
            "\t\t\t\t\treturn '';\n"
            "\t\t\t\tconst hay = '\\n' + buf + '\\n\\n';\n"
            "\t\t\t\tconst p = index(hay, '\\n' + header + '\\n');\n"
            "\t\t\t\tif (p < 0)\n"
            "\t\t\t\t\treturn '';\n"
            "\t\t\t\tconst block_end = index(hay, '\\n\\n', p + 1);\n"
            "\t\t\t\tconst f = index(hay, '\\n' + field, p);\n"
            "\t\t\t\tif (f < 0 || (block_end >= 0 && f >= block_end))\n"
            "\t\t\t\t\treturn '';\n"
            "\t\t\t\tconst vstart = f + 1 + length(field);\n"
            "\t\t\t\tconst vend = index(hay, '\\n', vstart);\n"
            "\t\t\t\tconst raw = vend >= 0 ? substr(hay, vstart, vend - vstart) : substr(hay, vstart);\n"
            "\t\t\t\treturn replace(trim(raw), /-r[0-9]+$/, '');\n"
            "\t\t\t}\n"
            "\t\t\tconst apk = readfile('/lib/apk/db/installed');\n"
            "\t\t\tconst opkg = apk ? null : readfile('/usr/lib/opkg/status');\n"
            "\t\t\tlet app = apk ? extract_field(apk, 'P:luci-app-momo', 'V:') : extract_field(opkg, 'Package: luci-app-momo', 'Version: ');\n"
            "\t\t\tlet core = apk ? extract_field(apk, 'P:sing-box', 'V:') : extract_field(opkg, 'Package: sing-box', 'Version: ');\n"
            "\t\t\tif (!core) {\n"
            "\t\t\t\tfor (let i = 0; i < 3 && !core; i++) {\n"
            "\t\t\t\t\tconst process = popen('sing-box version | grep sing-box | cut -d \" \" -f 3');\n"
            "\t\t\t\t\tif (process) {\n"
            "\t\t\t\t\t\tcore = trim(process.read('all') || '');\n"
            "\t\t\t\t\t\tprocess.close();\n"
            "\t\t\t\t\t}\n"
            "\t\t\t\t}\n"
            "\t\t\t}\n"
            "\t\t\treturn { app: app, core: core };\n"
            "\t\t}\n"
            "\t},"
        )
        new_src, count = pattern.subn(replacement, src, count=1)
        if count != 1:
            sys.exit("luci.momo version() pattern not matched")
        with open(momo_rpcd, "w", encoding="utf-8", newline="") as f:
            f.write(new_src)
PYEOF
}
FIX "momo-rpcd" "$MOMO_REPO_DIR" fix_momo_rpcd "$MOMO_REPO_DIR"
