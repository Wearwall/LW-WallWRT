#!/usr/bin/env bash
# LuCI 展示、菜单和前端相关修正。

set_build_signature() {
    local file="$BUILD_DIR/feeds/luci/modules/luci-mod-status/htdocs/luci-static/resources/view/status/include/10_system.js"
    if [ -d "$(dirname "$file")" ] && [ -f $file ]; then
        sed -i "s/(\(luciversion || ''\))/(\1) + (' \/ build by dqsq2e2')/g" "$file"
    fi
}

update_menu_location() {
    local samba4_path="$BUILD_DIR/feeds/luci/applications/luci-app-samba4/root/usr/share/luci/menu.d/luci-app-samba4.json"
    if [ -d "$(dirname "$samba4_path")" ] && [ -f "$samba4_path" ]; then
        sed -i 's/nas/services/g' "$samba4_path"
    fi

    local tailscale_path="$(get_custom_feed_worktree_dir)/luci-app-tailscale/root/usr/share/luci/menu.d/luci-app-tailscale.json"
    if [ -d "$(dirname "$tailscale_path")" ] && [ -f "$tailscale_path" ]; then
        sed -i 's/services/vpn/g' "$tailscale_path"
    fi

    echo "菜单位置已调整：Samba4 -> 服务，Tailscale -> VPN"
}


# ---------------------------------------------------------------------------
# 菜单文案：网络向导 -> 向导、iStore -> 商店、Docker -> 容器
#
# 这三项都由 LuCI controller 的 _("...") 作为翻译键，最终显示值来自
# po/zh-cn/*.po 编译出的 .lmo，所以必须同时改 controller 的键和 po 的 msgstr：
# 只改源码字符串会被中文翻译覆盖，只改 po 又会在上游换键时失效。
#
# 两个必须避开的坑：
#  1) custom_feed 是 src-link，feeds/custom_feed 只是符号链接，find 默认不
#     跟随符号链接，因此不能用 find 遍历它；这里直接操作真实源目录的明确路径。
#  2) update_dockerman() 会删掉并重新克隆 feeds/luci/applications/luci-app-dockerman，
#     所以本函数必须在所有源码同步之后执行，见 update.sh 的
#     stage_post_install_package_fixes() 末尾。
# ---------------------------------------------------------------------------

_luci_label_patch_lua() {
    local file="$1" msgid="$2" label="$3"
    [ -f "$file" ] || return 1

    # 幂等：已替换过则直接算命中。
    if grep -Fq "_(\"${label}\")" "$file"; then
        return 0
    fi
    grep -Fq "_(\"${msgid}\")" "$file" || return 1

    sed -i \
        -e "s/_(\"${msgid}\")/_(\"${label}\")/g" \
        -e "s/_('${msgid}')/_('${label}')/g" \
        "$file"
    grep -Fq "_(\"${label}\")" "$file"
}


_luci_label_patch_po() {
    local file="$1" msgid="$2" label="$3"
    [ -f "$file" ] || return 1

    # msgid 与其 msgstr 相邻且均为单行（这三个条目在上游均为单行）。
    local check='BEGIN { ok=0 }
        $0 == "msgid \"" id "\"" { getline; if ($0 == "msgstr \"" lb "\"") ok=1 }
        END { exit !ok }'
    if awk -v id="$msgid" -v lb="$label" "$check" "$file"; then
        return 0
    fi
    awk -v id="$msgid" '$0 == "msgid \"" id "\"" { found=1 } END { exit !found }' "$file" || return 1

    sed -i "/^msgid \"${msgid}\"\$/{n;s/^msgstr \".*\"\$/msgstr \"${label}\"/;}" "$file"
    awk -v id="$msgid" -v lb="$label" "$check" "$file"
}


apply_menu_label_overrides() {
    local feed_dir
    feed_dir="$(get_custom_feed_source_dir)"
    local luci_apps="$BUILD_DIR/feeds/luci/applications"

    # 格式：翻译键 | 目标中文 | controller (.lua) | 中文翻译 (.po)
    local -a menu_labels=(
        "NetworkGuide|向导|$feed_dir/luci-app-quickstart/luasrc/controller/quickstart.lua|$feed_dir/luci-app-quickstart/po/zh-cn/quickstart.po"
        "iStore|商店|$feed_dir/luci-app-store/luasrc/controller/store.lua|$feed_dir/luci-app-store/src/po/zh-cn/iStore.po"
        "Docker|容器|$luci_apps/luci-app-dockerman/luasrc/controller/dockerman.lua|$luci_apps/luci-app-dockerman/po/zh-cn/dockerman.po"
    )

    local entry msgid label lua_file po_file hits failed=0
    for entry in "${menu_labels[@]}"; do
        IFS='|' read -r msgid label lua_file po_file <<< "$entry"
        # Only the full QuickStart stack has this controller.
        if [[ $msgid == NetworkGuide && ${LUCI_STACK:-none} != istore ]]; then continue; fi
        hits=0
        _luci_label_patch_lua "$lua_file" "$msgid" "$label" && hits=$((hits + 1))
        _luci_label_patch_po "$po_file" "$msgid" "$label" && hits=$((hits + 1))
        if (( hits == 0 )); then
            echo "错误：菜单文案 ${msgid} -> ${label} 未命中任何源文件（${lua_file} / ${po_file}）" >&2
            failed=1
        else
            echo "菜单文案已替换：${msgid} -> ${label}（命中 ${hits} 处）"
        fi
    done

    if (( failed != 0 )); then
        echo "错误：菜单文案替换未全部生效，请检查上游包结构是否变化。" >&2
        return 1
    fi
}


update_nginx_ubus_module() {
    local makefile_path="$BUILD_DIR/feeds/packages/net/nginx/Makefile"
    local source_date="2024-03-02"
    local source_version="564fa3e9c2b04ea298ea659b793480415da26415"
    local mirror_hash="92c9ab94d88a2fe8d7d1e8a15d15cfc4d529fdc357ed96d22b65d5da3dd24d7f"

    if [ -f "$makefile_path" ]; then
        sed -i "s/SOURCE_DATE:=2020-09-06/SOURCE_DATE:=$source_date/g" "$makefile_path"
        sed -i "s/SOURCE_VERSION:=b2d7260dcb428b2fb65540edb28d7538602b4a26/SOURCE_VERSION:=$source_version/g" "$makefile_path"
        sed -i "s/MIRROR_HASH:=515bb9d355ad80916f594046a45c190a68fb6554d6795a54ca15cab8bdd12fda/MIRROR_HASH:=$mirror_hash/g" "$makefile_path"
        echo "已更新 nginx-mod-ubus 模块的 SOURCE_DATE, SOURCE_VERSION 和 MIRROR_HASH。"
    else
        echo "错误：未找到 $makefile_path 文件，无法更新 nginx-mod-ubus 模块。" >&2
    fi
}
