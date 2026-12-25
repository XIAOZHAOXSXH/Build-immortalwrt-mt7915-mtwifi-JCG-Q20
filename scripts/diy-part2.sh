#!/usr/bin/env bash
# ==============================================================================
# diy-part2.sh — JCG Q20 (MT7621A + MT7915D, ImmortalWrt mt7915_mtwifi)
# Runs AFTER `./scripts/feeds install -a` inside the OpenWrt/ImmortalWrt tree.
# Every file mutation is verified; any missed anchor aborts CI immediately.
# ==============================================================================
set -euo pipefail

BRAND_TEXT="Powered By 小赵先生"
DEVICE_TAG="JCG Q20 · ImmortalWrt MT7915 MTWiFi + HWNAT"

require_file() {
    local path="$1"
    if [ ! -f "$path" ]; then
        echo "ERROR: Required file not found: $path" >&2
        exit 1
    fi
}

# ------------------------------------------------------------------------------
# 1. Default LAN IP -> 192.168.6.1 (in package/base-files/files/bin/config_generate)
# ------------------------------------------------------------------------------
echo "==> [1/7] Ensuring default LAN IP is 192.168.6.1 in config_generate"
CFG_GEN="package/base-files/files/bin/config_generate"
require_file "$CFG_GEN"

if grep -Fq '192.168.1.1' "$CFG_GEN"; then
    sed -i 's/192\.168\.1\.1/192.168.6.1/g' "$CFG_GEN"
fi

python3 - "$CFG_GEN" <<'PY'
import re, sys

path = sys.argv[1]
with open(path, "r", encoding="utf-8") as f:
    content = f.read()

if 'ipad=${ipaddr:-"192.168.6.1"}' not in content:
    updated, n = re.subn(
        r'ipad=\$\{ipaddr:-"192\.168\.[0-9]+\.1"\}',
        'ipad=${ipaddr:-"192.168.6.1"}',
        content,
        count=1,
    )
    if n == 0:
        sys.exit(f"ERROR: Could not locate default LAN IP assignment in {path}")
    content = updated
    with open(path, "w", encoding="utf-8") as f:
        f.write(content)

if 'ipad=${ipaddr:-"192.168.6.1"}' not in content:
    sys.exit(f"ERROR: Verified default LAN IP 192.168.6.1 missing in {path}")
if "192.168.1.1" in content:
    sys.exit(f"ERROR: Stale 192.168.1.1 still present in {path}")
print(f"OK: Verified 192.168.6.1 in {path}")
PY

# ------------------------------------------------------------------------------
# 2. Prevent default-settings from reverting luci.main.lang back to auto
# ------------------------------------------------------------------------------
echo "==> [2/7] Aligning default-settings language default to zh_cn"
DEF_SET="package/emortal/default-settings/files/99-default-settings"
require_file "$DEF_SET"

python3 - "$DEF_SET" <<'PY'
import sys

path = sys.argv[1]
with open(path, "r", encoding="utf-8") as f:
    content = f.read()

old = "uci set luci.main.lang=auto"
new = "uci set luci.main.lang=zh_cn"
if new not in content:
    if old not in content:
        sys.exit(f"ERROR: Expected anchor {old!r} not found in {path}")
    content = content.replace(old, new, 1)
    with open(path, "w", encoding="utf-8") as f:
        f.write(content)

assert new in content
print(f"OK: Updated language default in {path}")
PY

# ------------------------------------------------------------------------------
# 3. Ensure turboacc-mtk defaults to MTK HWNAT only (NO Flow Offload / NO SFE)
# ------------------------------------------------------------------------------
echo "==> [3/7] Locking luci-app-turboacc-mtk default config to HWNAT only"
TURBOACC_CFG="package/emortal/luci-app-turboacc-mtk/root/etc/config/turboacc"
require_file "$TURBOACC_CFG"

python3 - "$TURBOACC_CFG" <<'PY'
import sys

path = sys.argv[1]
with open(path, "r", encoding="utf-8") as f:
    content = f.read()

replacements = [
    ("option sw_flow '1'", "option sw_flow '0'"),
    ("option sfe_flow '1'", "option sfe_flow '0'"),
]
for old, new in replacements:
    if new not in content:
        if old not in content:
            sys.exit(f"ERROR: Expected anchor {old!r} not found in {path}")
        content = content.replace(old, new, 1)

if "option hw_flow '1'" not in content:
    sys.exit(f"ERROR: Expected option hw_flow '1' not found in {path}")

with open(path, "w", encoding="utf-8") as f:
    f.write(content)

assert "option sw_flow '0'" in content and "option sfe_flow '0'" in content and "option hw_flow '1'" in content
print(f"OK: Locked {path} to MTK HWNAT only")
PY

# ------------------------------------------------------------------------------
# 4. Upgrade feeds/packages/lang/golang from Go 1.20.2 to sbwml 27.x (Go 1.27)
#    Required by latest PassWall xray-core (Go 1.27) and sing-box (Go 1.26)
# ------------------------------------------------------------------------------
echo "==> [4/7] Upgrading feeds/packages/lang/golang to sbwml/packages_lang_golang (27.x)"
rm -rf feeds/packages/lang/golang
git clone --depth=1 --single-branch -b 27.x \
    https://github.com/sbwml/packages_lang_golang.git \
    feeds/packages/lang/golang

GOLANG_MK="feeds/packages/lang/golang/golang/Makefile"
require_file "$GOLANG_MK"
grep -Fq 'GO_VERSION_MAJOR_MINOR:=1.27' "$GOLANG_MK" \
    || { echo "ERROR: Expected Go 1.27 in $GOLANG_MK" >&2; exit 1; }

# OpenWrt 18.06 buildroot uses PKG_USE_MIPS16:=0 rather than PKG_BUILD_FLAGS:=no-mips16
for mk in "$GOLANG_MK" "feeds/passwall_packages/sing-box/Makefile"; do
    if [ -f "$mk" ] && ! grep -Fq 'PKG_USE_MIPS16:=0' "$mk"; then
        sed -i '/PKG_BUILD_FLAGS:=no-mips16/a PKG_USE_MIPS16:=0' "$mk"
        grep -Fq 'PKG_USE_MIPS16:=0' "$mk" \
            || { echo "ERROR: Failed to add PKG_USE_MIPS16:=0 to $mk" >&2; exit 1; }
    fi
done

# Refresh local feed index & reinstall golang symlink without hitting network
rm -rf tmp
./scripts/feeds update -i
./scripts/feeds install -p packages -f golang

# ------------------------------------------------------------------------------
# 5. Pull Jerrykuku Argon Theme (18.06 branch for Lua LuCI) & Argon Config (18.06)
# ------------------------------------------------------------------------------
echo "==> [5/7] Cleaning old Argon packages and fetching jerrykuku Argon (18.06)"
rm -rf \
    feeds/luci/themes/luci-theme-argon \
    feeds/luci/applications/luci-app-argon-config \
    package/emortal/luci-theme-argon-new \
    package/luci-theme-argon \
    package/luci-app-argon-config

git clone --depth=1 --single-branch -b 18.06 \
    https://github.com/jerrykuku/luci-theme-argon.git \
    package/luci-theme-argon

git clone --depth=1 --single-branch -b 18.06 \
    https://github.com/jerrykuku/luci-app-argon-config.git \
    package/luci-app-argon-config

require_file "package/luci-theme-argon/Makefile"
require_file "package/luci-theme-argon/luasrc/view/themes/argon/footer.htm"
require_file "package/luci-app-argon-config/Makefile"

# ------------------------------------------------------------------------------
# 6. System identity: /etc/openwrt_release, /etc/banner & default-settings openwrt_banner
# ------------------------------------------------------------------------------
echo "==> [6/7] Patching /etc/openwrt_release and banners with branding"
OPENWRT_REL="package/base-files/files/etc/openwrt_release"
BANNER_FILE="package/base-files/files/etc/banner"
EMORTAL_BANNER="package/emortal/default-settings/files/openwrt_banner"
require_file "$OPENWRT_REL"
require_file "$BANNER_FILE"
require_file "$EMORTAL_BANNER"

python3 - "$OPENWRT_REL" "$BANNER_FILE" "$EMORTAL_BANNER" "$BRAND_TEXT" <<'PY'
import sys

rel_path, banner_path, emortal_banner_path, brand = sys.argv[1:5]

with open(rel_path, "r", encoding="utf-8") as f:
    rel = f.read()

old_rel = "DISTRIB_DESCRIPTION='%D %V %C'"
new_rel = f"DISTRIB_DESCRIPTION='%D %V %C | {brand}'"
if brand not in rel:
    if old_rel not in rel:
        sys.exit(f"ERROR: Expected anchor {old_rel!r} not found in {rel_path}")
    rel = rel.replace(old_rel, new_rel, 1)
    with open(rel_path, "w", encoding="utf-8") as f:
        f.write(rel)
assert brand in rel
print(f"OK: Patched {rel_path}")

with open(banner_path, "r", encoding="utf-8") as f:
    banner = f.read()

anchor_banner = " %D %V, %C\n"
add_banner = f" %D %V, %C\n {brand} | JCG Q20 (MT7621A + MT7915D)\n"
if brand not in banner:
    if anchor_banner not in banner:
        sys.exit(f"ERROR: Expected anchor {anchor_banner!r} not found in {banner_path}")
    banner = banner.replace(anchor_banner, add_banner, 1)
    with open(banner_path, "w", encoding="utf-8") as f:
        f.write(banner)
assert brand in banner
print(f"OK: Patched {banner_path}")

with open(emortal_banner_path, "r", encoding="utf-8") as f:
    eb = f.read()

if brand not in eb:
    if not eb.endswith("\n"):
        eb += "\n"
    eb += f" ----------------------------------------------\n {brand} | JCG Q20 (MT7621A + MT7915D)\n ----------------------------------------------\n"
    with open(emortal_banner_path, "w", encoding="utf-8") as f:
        f.write(eb)
assert brand in eb
print(f"OK: Patched {emortal_banner_path}")
PY

# ------------------------------------------------------------------------------
# 7. LuCI UI Branding: Status -> Overview (admin_status/index.htm) & Argon footer.htm
# ------------------------------------------------------------------------------
echo "==> [7/7] Patching Status -> Overview and Argon footer template"
STATUS_HTM="feeds/luci/modules/luci-mod-admin-full/luasrc/view/admin_status/index.htm"
ARGON_FOOTER="package/luci-theme-argon/luasrc/view/themes/argon/footer.htm"
require_file "$STATUS_HTM"
require_file "$ARGON_FOOTER"

python3 - "$STATUS_HTM" "$ARGON_FOOTER" "$BRAND_TEXT" "$DEVICE_TAG" <<'PY'
import sys

status_path, footer_path, brand, device_tag = sys.argv[1:5]

# --- 7a. Status -> Overview (Lua LuCI 18.06 admin_status/index.htm) ---
with open(status_path, "r", encoding="utf-8") as f:
    htm = f.read()

heading_anchor = '<h2 name="content"><%:Status%></h2>'
sys_table_anchor = '<legend><%:System%></legend>\n\n\t<table width="100%" cellspacing="10">'

if brand not in htm:
    if heading_anchor not in htm:
        sys.exit(f"ERROR: Could not find heading anchor in {status_path}")
    if sys_table_anchor not in htm:
        sys.exit(f"ERROR: Could not find System table anchor in {status_path}")

    banner_block = (
        heading_anchor
        + '\n\n<div style="margin: 10px 0 14px; padding: 10px 14px; border-radius: 6px; '
        + 'border: 1px solid rgba(94, 114, 228, 0.35); border-left: 4px solid #5e72e4; '
        + 'background: rgba(94, 114, 228, 0.10); color: inherit; '
        + 'display: flex; align-items: center; justify-content: space-between; flex-wrap: wrap; gap: 8px;">'
        + f'<strong style="font-size: 14px; letter-spacing: 0.03em;">{brand}</strong>'
        + f'<span style="font-size: 12px; opacity: 0.85;">{device_tag}</span>'
        + '</div>'
    )
    htm = htm.replace(heading_anchor, banner_block, 1)

    row_block = (
        sys_table_anchor
        + f'\n\t\t<tr><td width="33%">定制固件 / Builder</td><td><strong>{brand}</strong></td></tr>'
    )
    htm = htm.replace(sys_table_anchor, row_block, 1)

    with open(status_path, "w", encoding="utf-8") as f:
        f.write(htm)

assert "定制固件 / Builder" in htm and brand in htm
print(f"OK: Patched {status_path}")

# --- 7b. Argon footer.htm ---
with open(footer_path, "r", encoding="utf-8") as f:
    footer = f.read()

footer_anchor = "<%= ver.distversion %>"
if brand not in footer:
    if footer_anchor not in footer:
        sys.exit(f"ERROR: Expected footer anchor {footer_anchor!r} not found in {footer_path}")
    footer = footer.replace(
        footer_anchor,
        f'{footer_anchor} / <span style="font-weight:600">{brand}</span>',
        1,
    )
    with open(footer_path, "w", encoding="utf-8") as f:
        f.write(footer)

assert brand in footer
print(f"OK: Patched {footer_path}")
PY

echo "==> diy-part2.sh completed successfully!"
