#!/usr/bin/env bash
# install_feeds 前的软件包源码替换与补齐。

allow_arm64_golang_bootstrap() {
    # The feed already ships a verified arm64 bootstrap; older recipes omit it here.
    sed -i -E '/^BOOTSTRAP_GO_VALID_OS_ARCH[[:blank:]]*:=/ {
        :arches
        /\\$/ { N; b arches; }
        /(^|[=[:space:]])linux_arm64([[:space:]]|$)/! s/^(BOOTSTRAP_GO_VALID_OS_ARCH[[:blank:]]*:=)[[:blank:]]*/\1 linux_arm64 /
    }' "$1"
}


bump_feed_golang_127_to_1275() {
    # immortalwrt/packages@openwrt-25.12 的 golang1.27 仍是 1.27.4，而
    # custom_feed 的 axonhub 已把 go.mod 提到 `go >= 1.27.5`。OpenWrt 编译
    # Go 包用的是 feed 工具链（staging_dir/hostpkg/lib/go-1.27/bin），并且
    # golang 包强制 GOTOOLCHAIN=local，不会自动下载新版，编译期必报
    # "requires go >= 1.27.5 (running go 1.27.4)"。系统 Go 版本不影响这里。
    # 把 feed 的 golang1.27 从 1.27.x(<5) 升到 1.27.5，PKG_HASH 用官方
    # go1.27.5.src.tar.gz 的 sha256（与 openwrt/packages 一致）。幂等。
    local golang_dir="$1"
    local makefile="$golang_dir/golang1.27/Makefile"
    local hash=72b8bac669666b1a72706f0703babf8936f316183afd4cdc479adb2a59b34779
    [[ -f $makefile ]] || return 0
    local patch
    patch=$(sed -n 's/^GO_VERSION_PATCH:=\([0-9]*\).*/\1/p' "$makefile" | head -1)
    if [[ -z $patch ]]; then
        echo "警告：无法读取 $makefile 的 GO_VERSION_PATCH，跳过 Go 1.27.5 对齐。" >&2
        return 0
    fi
    if (( patch >= 5 )); then
        echo "feed 的 golang1.27 已是 1.27.$patch，无需升到 1.27.5。"
        return 0
    fi
    sed -i \
        -e 's/^GO_VERSION_PATCH:=.*/GO_VERSION_PATCH:=5/' \
        -e "s/^PKG_HASH:=.*/PKG_HASH:=$hash/" \
        "$makefile"
    if ! grep -q '^GO_VERSION_PATCH:=5$' "$makefile" || ! grep -q "^PKG_HASH:=$hash\$" "$makefile"; then
        echo "错误：无法把 $makefile 升到 Go 1.27.5" >&2
        return 1
    fi
    echo "已把 feed 的 golang1.27 从 1.27.$patch 升到 1.27.5（含官方 PKG_HASH）。"
}


update_golang() {
    local golang_dir=./feeds/packages/lang/golang
    [[ -d $golang_dir ]] || return 0

    # 25.12 起上游 packages feed 提供版本化 golang（golang1.26 / golang1.27），
    # cloudflared / tailscale / telegraf 等使用 PKG_BUILD_DEPENDS:=golang1.27/host。
    # 整体替换成 sbwml/packages_lang_golang 会删掉这些目录，导致
    # "No feed for source package 'golang1.27' found" 与缺失的构建依赖，
    # 编译上述包时报 golang1.27/host 无规则。上游自带版本时保留完整依赖树。
    if [[ -d $golang_dir/golang1.27 ]]; then
        echo "上游已提供 golang1.27 构建依赖，跳过 golang feed 整体替换。"
        bump_feed_golang_127_to_1275 "$golang_dir"
        if [[ -f $golang_dir/golang/Makefile ]]; then
            allow_arm64_golang_bootstrap "$golang_dir/golang/Makefile"
        fi
        return 0
    fi

    echo "正在更新 golang 软件包..."
    \rm -rf "$golang_dir"
    if ! git_retry clone --depth 1 -b "$GOLANG_BRANCH" "$GOLANG_REPO" "$golang_dir"; then
        echo "错误：克隆 golang 仓库 $GOLANG_REPO 失败" >&2
        exit 1
    fi
    allow_arm64_golang_bootstrap "$golang_dir/golang/Makefile"
}


pin_custom_feed_golang_127() {
    # golang-values.mk 的 GO_DEFAULT_VERSION 目前是 1.26，且 GO_HOST_VERSION 由
    # PKG_BUILD_DEPENDS 里的 "golang%/host" 推导：只写 golang/host 的包会用
    # staging_dir/hostpkg/lib/go-1.26/bin。而 custom_feed 的新版本包已经陆续
    # 要求 Go 1.27：
    #   Xray-core 26.11.9    → go.mod "go >= 1.27"
    #   axonhub 20261213+     → go.mod "go >= 1.27.5"（feed 工具链由上面的
    #                           bump_feed_golang_127_to_1275 升到 1.27.5）
    # 该修补让 S20P-WIFI-YES 在 compile 阶段报
    # "go: ../../go.mod requires go >= 1.27.x (running go 1.26.11; GOTOOLCHAIN=local)"。
    # 逐包打补丁会反复踩坑，所以扫描整个 custom_feed，把所有仍依赖默认
    # golang/host 的 Go 包统一钉到上游自带的 golang1.27/host；Go 编译器向后
    # 兼容，声明较低 go 版本的包照样能用 1.27 构建。feeds/packages 上游包
    # 保持原样（其中 cloudflared/tailscale 本就显式使用 golang1.27/host）。
    local golang_dir=./feeds/packages/lang/golang
    local makefile pkg pinned=0
    local scan_dirs=()

    if [[ ! -f $golang_dir/golang1.27/Makefile ]]; then
        echo "警告：上游未提供 golang1.27 构建依赖，跳过 custom_feed Go 版本钉选。" >&2
        return 0
    fi
    if [[ -f $golang_dir/golang-values.mk ]] && grep -qE '^GO_DEFAULT_VERSION:=1\.27' "$golang_dir/golang-values.mk"; then
        echo "上游默认 Go 已是 1.27，无需钉选 custom_feed 包。"
        return 0
    fi

    # install_custom_feed 先写 src-link 源目录 ./custom_feed，再执行
    # ./scripts/feeds update 生成 ./feeds/custom_feed 工作树；两处都可能是
    # install_feeds 读取的 Makefile，因此都扫描（同目录时第二次会幂等跳过）。
    [[ -d ./custom_feed ]] && scan_dirs+=(./custom_feed)
    [[ -d ./feeds/custom_feed ]] && scan_dirs+=(./feeds/custom_feed)
    if [[ ${#scan_dirs[@]} -eq 0 ]]; then
        echo "警告：未找到 custom_feed 源码树，跳过 Go 版本钉选。" >&2
        return 0
    fi

    while IFS= read -r makefile; do
        grep -qE '^PKG_BUILD_DEPENDS.*golang1\.27/host' "$makefile" && continue
        grep -qE '^PKG_BUILD_DEPENDS.*\bgolang/host\b' "$makefile" || continue
        # \b 不会匹配 golang1.27/host，因此重复执行是幂等的。
        sed -i '/^PKG_BUILD_DEPENDS/ s/\bgolang\/host\b/golang1.27\/host/' "$makefile"
        if ! grep -qE '^PKG_BUILD_DEPENDS.*golang1\.27/host' "$makefile"; then
            echo "错误：无法把 $makefile 的 Go 构建依赖钉到 golang1.27/host" >&2
            return 1
        fi
        pkg=$(basename "$(dirname "$makefile")")
        echo "已把 $pkg 的 Go 构建依赖由 golang/host 钉到 golang1.27/host。"
        pinned=$((pinned + 1))
    done < <(find -L "${scan_dirs[@]}" -maxdepth 2 -type f -name Makefile -print 2>/dev/null | sort -u)

    if [[ $pinned -eq 0 ]]; then
        echo "custom_feed 中没有仍依赖默认 golang/host 的 Go 包。"
    else
        echo "共 $pinned 个 custom_feed Go 包改用 golang1.27/host。"
    fi
}


restrict_x64_node_host_binary() {
    local recipe=./feeds/packages/lang/node/node/Makefile
    # This recipe only provides an x86-64 archive. Other hosts build from source.
    if [[ -f $recipe ]] && grep -qxF 'NODEJS_BIN:=node-v$(PKG_VERSION)-linux-x64.tar.gz' "$recipe"; then
        sed -i 's/^ifeq (\$(CONFIG_NODEJS_HOST_BIN),y)$/ifeq ($(CONFIG_NODEJS_HOST_BIN):$(HOST_ARCH),y:x86_64)/' "$recipe"
    fi
}


check_default_settings() {
    local settings_dir="$BUILD_DIR/package/emortal/default-settings"
    if [ -z "$(find "$BUILD_DIR/package" -type d -name "default-settings" -print -quit 2>/dev/null)" ]; then
        echo "在 $BUILD_DIR/package 中未找到 default-settings 目录，正在从 immortalwrt 仓库克隆..."
        local tmp_dir
        tmp_dir=$(mktemp -d)
        if git_retry clone --depth 1 --filter=blob:none --sparse https://github.com/immortalwrt/immortalwrt.git "$tmp_dir"; then
            pushd "$tmp_dir" >/dev/null
            git_retry sparse-checkout set package/emortal/default-settings
            mkdir -p "$(dirname "$settings_dir")"
            mv package/emortal/default-settings "$settings_dir"
            popd >/dev/null
            rm -rf "$tmp_dir"
            echo "default-settings 克隆并移动成功。"
        else
            echo "错误：克隆 immortalwrt 仓库失败" >&2
            rm -rf "$tmp_dir"
            exit 1
        fi
    fi
}



add_timecontrol() {
    local timecontrol_dir="$BUILD_DIR/package/luci-app-timecontrol"
    local repo_url="https://github.com/sirpdboy/luci-app-timecontrol.git"
    rm -rf "$timecontrol_dir" 2>/dev/null
    echo "正在添加 luci-app-timecontrol..."
    if ! git_retry clone --depth 1 "$repo_url" "$timecontrol_dir"; then
        echo "错误：从 $repo_url 克隆 luci-app-timecontrol 仓库失败" >&2
        exit 1
    fi
}


update_smartdns() {
    local SMARTDNS_REPO="https://github.com/ZqinKing/openwrt-smartdns.git"
    local SMARTDNS_DIR="$BUILD_DIR/feeds/packages/net/smartdns"
    local LUCI_APP_SMARTDNS_REPO="https://github.com/pymumu/luci-app-smartdns.git"
    local LUCI_APP_SMARTDNS_DIR="$BUILD_DIR/feeds/luci/applications/luci-app-smartdns"

    echo "正在更新 smartdns..."
    rm -rf "$SMARTDNS_DIR"
    if ! git_retry clone --depth=1 "$SMARTDNS_REPO" "$SMARTDNS_DIR"; then
        echo "错误：从 $SMARTDNS_REPO 克隆 smartdns 仓库失败" >&2
        exit 1
    fi

    install -Dm644 "$BASE_PATH/patches/100-smartdns-optimize.patch" "$SMARTDNS_DIR/patches/100-smartdns-optimize.patch"
    sed -i '/define Build\/Compile\/smartdns-ui/,/endef/s/CC=\$(TARGET_CC)/CC="\$(TARGET_CC_NOCACHE)"/' "$SMARTDNS_DIR/Makefile"

    echo "正在更新 luci-app-smartdns..."
    rm -rf "$LUCI_APP_SMARTDNS_DIR"
    if ! git_retry clone --depth=1 "$LUCI_APP_SMARTDNS_REPO" "$LUCI_APP_SMARTDNS_DIR"; then
        echo "错误：从 $LUCI_APP_SMARTDNS_REPO 克隆 luci-app-smartdns 仓库失败" >&2
        exit 1
    fi
}


update_mwan3_fw4() {
    local mwan3_repo="https://github.com/dl12345/mwan3.git"
    local luci_app_mwan3_repo="https://github.com/dl12345/luci-app-mwan3.git"
    local mwan3_branch="openwrt-25.12"
    local mwan3_dir="$BUILD_DIR/feeds/packages/net/mwan3"
    local luci_app_mwan3_dir="$BUILD_DIR/feeds/luci/applications/luci-app-mwan3"

    echo "正在更新 mwan3 fw4 适配版本..."
    mkdir -p "$(dirname "$mwan3_dir")" "$(dirname "$luci_app_mwan3_dir")"
    rm -rf "$mwan3_dir" "$luci_app_mwan3_dir"

    if ! git_retry clone --depth 1 -b "$mwan3_branch" "$mwan3_repo" "$mwan3_dir"; then
        echo "错误：从 $mwan3_repo 克隆 mwan3 仓库失败" >&2
        exit 1
    fi

    echo "正在更新 luci-app-mwan3 fw4 适配版本..."
    if ! git_retry clone --depth 1 -b "$mwan3_branch" "$luci_app_mwan3_repo" "$luci_app_mwan3_dir"; then
        echo "错误：从 $luci_app_mwan3_repo 克隆 luci-app-mwan3 仓库失败" >&2
        exit 1
    fi
}


_normalize_dockerman_apk_version() {
    local makefile_path="$1"
    local package_name="$2"
    local package_version

    if [ ! -f "$makefile_path" ]; then
        echo "错误：未找到 $package_name Makefile：$makefile_path" >&2
        return 1
    fi

    package_version=$(sed -n 's/^PKG_VERSION[[:space:]]*:=[[:space:]]*//p' "$makefile_path" | head -n 1)
    if [ -z "$package_version" ]; then
        echo "错误：$package_name Makefile 中未找到 PKG_VERSION。" >&2
        return 1
    fi

    if [[ "$package_version" =~ ^v[0-9] ]]; then
        sed -i -E 's/^(PKG_VERSION[[:space:]]*:=[[:space:]]*)v([0-9])/\1\2/' "$makefile_path"
        package_version=${package_version#v}
        echo "$package_name APK 包版本已规范化为 $package_version"
    fi

    if grep -qE '^PKG_VERSION[[:space:]]*:=[[:space:]]*v[0-9]' "$makefile_path"; then
        echo "错误：$package_name 的 PKG_VERSION 仍以 v 开头，APK 无法打包。" >&2
        return 1
    fi
}


_sync_luci_lib_docker() {
    local lib_path="$BUILD_DIR/feeds/luci/libs/luci-lib-docker"
    local repo_url="https://github.com/lisaac/luci-lib-docker.git"

    if [ ! -d "$lib_path" ]; then
        echo "正在同步 luci-lib-docker..."
        mkdir -p "$BUILD_DIR/feeds/luci/libs" || return
        cd "$BUILD_DIR/feeds/luci/libs" || return

        if ! git_retry clone --filter=blob:none --no-checkout "$repo_url" luci-lib-docker-tmp; then
            echo "错误：从 $repo_url 克隆 luci-lib-docker 仓库失败" >&2
            exit 1
        fi
        cd luci-lib-docker-tmp || return

        git_retry sparse-checkout init --cone
        git_retry sparse-checkout set collections/luci-lib-docker || return

        git_retry checkout --quiet

        mv collections/luci-lib-docker ../luci-lib-docker || return
        cd .. || return
        \rm -rf luci-lib-docker-tmp
        cd "$BUILD_DIR"
        echo "luci-lib-docker 同步完成"
    fi

    _normalize_dockerman_apk_version "$lib_path/Makefile" "luci-lib-docker" || return 1
}


update_dockerman() {
    local path="$BUILD_DIR/feeds/luci/applications/luci-app-dockerman"
    local repo_url="https://github.com/lisaac/luci-app-dockerman.git"

    if [ -d "$path" ]; then
        echo "正在更新 dockerman..."
        _sync_luci_lib_docker || return

        cd "$BUILD_DIR/feeds/luci/applications" || return
        \rm -rf "luci-app-dockerman"

        if ! git_retry clone --filter=blob:none --no-checkout "$repo_url" dockerman; then
            echo "错误：从 $repo_url 克隆 dockerman 仓库失败" >&2
            exit 1
        fi
        cd dockerman || return

        git_retry sparse-checkout init --cone
        git_retry sparse-checkout set applications/luci-app-dockerman || return

        git_retry checkout --quiet

        mv applications/luci-app-dockerman ../luci-app-dockerman || return
        cd .. || return
        \rm -rf dockerman
        cd "$BUILD_DIR"

        _normalize_dockerman_apk_version "$path/Makefile" "luci-app-dockerman" || return 1

        if declare -F docker_stack_sync_dockerman_nftables_compat >/dev/null 2>&1; then
            docker_stack_sync_dockerman_nftables_compat "$BUILD_DIR" "0" || return 1
        fi

        echo "dockerman 更新完成"
    fi
}


add_quickfile() {
    local repo_url="https://github.com/sbwml/luci-app-quickfile.git"
    local target_dir="$BUILD_DIR/package/emortal/quickfile"
    if [ -d "$target_dir" ]; then
        rm -rf "$target_dir"
    fi
    echo "正在添加 luci-app-quickfile..."
    if ! git_retry clone --depth 1 "$repo_url" "$target_dir"; then
        echo "错误：从 $repo_url 克隆 luci-app-quickfile 仓库失败" >&2
        exit 1
    fi

    local makefile_path="$target_dir/quickfile/Makefile"
    if [ -f "$makefile_path" ]; then
        sed -i '/\t\$(INSTALL_BIN) \$(PKG_BUILD_DIR)\/quickfile-\$(ARCH_PACKAGES)/c\
\tif [ "\$(ARCH_PACKAGES)" = "x86_64" ]; then \\\
\t\t\$(INSTALL_BIN) \$(PKG_BUILD_DIR)\/quickfile-x86_64 \$(1)\/usr\/bin\/quickfile; \\\
\telse \\\
\t\t\$(INSTALL_BIN) \$(PKG_BUILD_DIR)\/quickfile-aarch64_generic \$(1)\/usr\/bin\/quickfile; \\\
\tfi' "$makefile_path"
    fi
}


update_package() {
    # 根据上游版本信息刷新包版本与哈希。
    local dir=$(find "$BUILD_DIR/package" \( -type d -o -type l \) -name "$1")
    if [ -z "$dir" ]; then
        return 0
    fi
    local branch="$2"
    if [ -z "$branch" ]; then
        branch="releases"
    fi
    local mk_path="$dir/Makefile"
    if [ -f "$mk_path" ]; then
        local PKG_REPO=$(grep -oE "^PKG_GIT_URL.*github.com(/[-_a-zA-Z0-9]{1,}){2}" "$mk_path" | awk -F"/" '{print $(NF - 1) "/" $NF}')
        if [ -z "$PKG_REPO" ]; then
            PKG_REPO=$(grep -oE "^PKG_SOURCE_URL.*github.com(/[-_a-zA-Z0-9]{1,}){2}" "$mk_path" | awk -F"/" '{print $(NF - 1) "/" $NF}')
            if [ -z "$PKG_REPO" ]; then
                echo "错误：无法从 $mk_path 提取 PKG_REPO" >&2
                return 1
            fi
        fi
        local PKG_VER
        if ! PKG_VER=$(curl_retry -fsSL "https://api.github.com/repos/$PKG_REPO/$branch" | jq -r '.[0] | .tag_name // .name'); then
            echo "错误：从 https://api.github.com/repos/$PKG_REPO/$branch 获取版本信息失败" >&2
            return 1
        fi
        if [ -n "$3" ]; then
            PKG_VER="$3"
        fi
        local PKG_VER_CLEAN
        PKG_VER_CLEAN=$(echo "$PKG_VER" | sed 's/^v//')
        if grep -q "^PKG_GIT_SHORT_COMMIT:=" "$mk_path"; then
            local PKG_GIT_URL_RAW
            PKG_GIT_URL_RAW=$(awk -F"=" '/^PKG_GIT_URL:=/ {print $NF}' "$mk_path")
            local PKG_GIT_REF_RAW
            PKG_GIT_REF_RAW=$(awk -F"=" '/^PKG_GIT_REF:=/ {print $NF}' "$mk_path")

            if [ -z "$PKG_GIT_URL_RAW" ] || [ -z "$PKG_GIT_REF_RAW" ]; then
                echo "错误：$mk_path 缺少 PKG_GIT_URL 或 PKG_GIT_REF，无法更新 PKG_GIT_SHORT_COMMIT" >&2
                return 1
            fi

            local PKG_GIT_REF_RESOLVED
            PKG_GIT_REF_RESOLVED=$(echo "$PKG_GIT_REF_RAW" | sed "s/\$(PKG_VERSION)/$PKG_VER_CLEAN/g; s/\${PKG_VERSION}/$PKG_VER_CLEAN/g")

            local PKG_GIT_REF_TAG="${PKG_GIT_REF_RESOLVED#refs/tags/}"

            local COMMIT_SHA
            local LS_REMOTE_OUTPUT
            LS_REMOTE_OUTPUT=$(git_retry ls-remote "https://$PKG_GIT_URL_RAW" "refs/tags/${PKG_GIT_REF_TAG}" "refs/tags/${PKG_GIT_REF_TAG}^{}" 2>/dev/null)
            COMMIT_SHA=$(echo "$LS_REMOTE_OUTPUT" | awk '/\^\{\}$/ {print $1; exit}')
            if [ -z "$COMMIT_SHA" ]; then
                COMMIT_SHA=$(echo "$LS_REMOTE_OUTPUT" | awk 'NR==1{print $1}')
            fi
            if [ -z "$COMMIT_SHA" ]; then
                COMMIT_SHA=$(git_retry ls-remote "https://$PKG_GIT_URL_RAW" "${PKG_GIT_REF_RESOLVED}^{}" 2>/dev/null | awk 'NR==1{print $1}')
            fi
            if [ -z "$COMMIT_SHA" ]; then
                COMMIT_SHA=$(git_retry ls-remote "https://$PKG_GIT_URL_RAW" "$PKG_GIT_REF_RESOLVED" 2>/dev/null | awk 'NR==1{print $1}')
            fi
            if [ -z "$COMMIT_SHA" ]; then
                echo "错误：无法从 https://$PKG_GIT_URL_RAW 获取 $PKG_GIT_REF_RESOLVED 的提交哈希" >&2
                return 1
            fi

            local SHORT_COMMIT
            SHORT_COMMIT=$(echo "$COMMIT_SHA" | cut -c1-7)
            sed -i "s/^PKG_GIT_SHORT_COMMIT:=.*/PKG_GIT_SHORT_COMMIT:=$SHORT_COMMIT/g" "$mk_path"
        fi
        PKG_VER=$(echo "$PKG_VER" | grep -oE "[\.0-9]{1,}")

        local PKG_NAME=$(awk -F"=" '/PKG_NAME:=/ {print $NF}' "$mk_path" | grep -oE "[-_:/\$\(\)\?\.a-zA-Z0-9]{1,}")
        local PKG_SOURCE=$(awk -F"=" '/PKG_SOURCE:=/ {print $NF}' "$mk_path" | grep -oE "[-_:/\$\(\)\?\.a-zA-Z0-9]{1,}")
        local PKG_SOURCE_URL=$(awk -F"=" '/PKG_SOURCE_URL:=/ {print $NF}' "$mk_path" | grep -oE "[-_:/\$\(\)\{\}\?\.a-zA-Z0-9]{1,}")
        local PKG_GIT_URL=$(awk -F"=" '/PKG_GIT_URL:=/ {print $NF}' "$mk_path")
        local PKG_GIT_REF=$(awk -F"=" '/PKG_GIT_REF:=/ {print $NF}' "$mk_path")

        PKG_SOURCE_URL=${PKG_SOURCE_URL//\$\(PKG_GIT_URL\)/$PKG_GIT_URL}
        PKG_SOURCE_URL=${PKG_SOURCE_URL//\$\(PKG_GIT_REF\)/$PKG_GIT_REF}
        PKG_SOURCE_URL=${PKG_SOURCE_URL//\$\(PKG_NAME\)/$PKG_NAME}
        PKG_SOURCE_URL=$(echo "$PKG_SOURCE_URL" | sed "s/\${PKG_VERSION}/$PKG_VER/g; s/\$(PKG_VERSION)/$PKG_VER/g")
        PKG_SOURCE=${PKG_SOURCE//\$\(PKG_NAME\)/$PKG_NAME}
        PKG_SOURCE=${PKG_SOURCE//\$\(PKG_VERSION\)/$PKG_VER}

        local PKG_HASH
        if ! PKG_HASH=$(curl_retry -fsSL "$PKG_SOURCE_URL""$PKG_SOURCE" | sha256sum | cut -b -64); then
            echo "错误：从 $PKG_SOURCE_URL$PKG_SOURCE 获取软件包哈希失败" >&2
            return 1
        fi

        sed -i 's/^PKG_VERSION:=.*/PKG_VERSION:='$PKG_VER'/g' "$mk_path"
        sed -i 's/^PKG_HASH:=.*/PKG_HASH:='$PKG_HASH'/g' "$mk_path"

        echo "更新软件包 $1 到 $PKG_VER $PKG_HASH"
    fi
}
