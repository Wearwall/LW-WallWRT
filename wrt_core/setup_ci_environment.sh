#!/usr/bin/env bash
set -euo pipefail

source /etc/os-release
if [[ ${ID:-} != ubuntu || ${VERSION_CODENAME:-} != noble || $(dpkg --print-architecture) != amd64 ]]; then
    echo "CI build setup requires Ubuntu 24.04 (amd64)." >&2
    exit 1
fi

export DEBIAN_FRONTEND=noninteractive
export APT_CONFIG
tmp_dir=$(mktemp -d)
trap 'rm -rf -- "$tmp_dir"' EXIT
APT_CONFIG="$tmp_dir/apt.conf"
printf 'APT::Install-Recommends "false";\n' > "$APT_CONFIG"

# GitHub-hosted runner 预置的 Microsoft apt 源会间歇返回 403（InRelease 不再签名），
# 让任何 apt update 直接以 exit 100 结束构建（本脚本最前面的依赖安装、以及
# init_build_environment.sh 内部的 apt update 都会中招）。OpenWrt 编译不需要
# 该源，因此在所有 apt 操作之前禁用（重命名文件以便排查）。
for apt_source in /etc/apt/sources.list.d/*.list /etc/apt/sources.list.d/*.sources; do
    [ -f "$apt_source" ] || continue
    case "$apt_source" in *.ci-disabled) continue;; esac
    if grep -q 'packages\.microsoft\.com' "$apt_source"; then
        mv -f "$apt_source" "$apt_source.ci-disabled"
        echo "已禁用不可用的 apt 源: $apt_source (packages.microsoft.com)"
    fi
done
if [ -f /etc/apt/sources.list ] && grep -qE '^[[:space:]]*[^#[:space:]].*packages\.microsoft\.com' /etc/apt/sources.list; then
    sed -i '/packages\.microsoft\.com/{/^[[:space:]]*#/!s/^/# CI-DISABLED: /;}' /etc/apt/sources.list
    echo "已注释 /etc/apt/sources.list 中的 packages.microsoft.com 行"
fi

if ! command -v curl >/dev/null || ! dpkg-query -W -f='${Status}' ca-certificates 2>/dev/null | grep -q 'install ok installed'; then
    apt-get update
    apt-get install -y ca-certificates curl
fi

curl -fsSL --connect-timeout 10 --max-time 60 --retry 2 \
    https://build-scripts.immortalwrt.org/init_build_environment.sh \
    -o "$tmp_dir/init.sh"

# Keep the runner's Ubuntu mirrors and avoid upgrading the runner's base OS.
sed -i -E '/^[[:blank:]]*apt(-get)?[[:blank:]]+(full|dist)-upgrade([[:blank:]]|$)/d;
           /^[[:blank:]]*check_network[[:blank:]]*$/d' "$tmp_dir/init.sh"

# apt 镜像偶发抖动时给一次重试机会；远程脚本里的 apt install 本身是幂等的。
if ! TMPDIR="$tmp_dir" bash -e "$tmp_dir/init.sh"; then
    echo "警告：初始化脚本首次执行失败，清理 apt 缓存后重试一次。" >&2
    apt-get clean
    TMPDIR="$tmp_dir" bash -e "$tmp_dir/init.sh"
fi

# runner 预装的 longsleep PPA golang-1.27 目前是 1.27.4，而 custom_feed 的
# axonhub 已把 go.mod 提到 `go >= 1.27.5`；OpenWrt 的 golang 包 Makefile 强制
# GOTOOLCHAIN=local，不会自动下载新工具链，编译阶段会直接报：
#   go: ../../go.mod requires go >= 1.27.5 (running go 1.27.4; GOTOOLCHAIN=local)
# 用 Go 官方二进制覆盖 /usr/lib/go-1.27（init.sh 创建的 /usr/bin/go 符号链接
# 仍指向该目录），一次性让所有 Go 包使用满足要求的版本。
GO_REQUIRED=1.27.5
GO_SYS_DIR=/usr/lib/go-1.27
if [ -x "$GO_SYS_DIR/bin/go" ]; then
    go_have=$("$GO_SYS_DIR/bin/go" env GOVERSION 2>/dev/null || true)
    if [ "$go_have" != "go$GO_REQUIRED" ]; then
        echo "host Go 为 ${go_have:-未知}，升级到官方 go$GO_REQUIRED ..."
        go_tmp=$(mktemp -d)
        curl -fsSL --connect-timeout 15 --max-time 600 --retry 2 \
            "https://go.dev/dl/go${GO_REQUIRED}.linux-amd64.tar.gz" \
            -o "$go_tmp/go.tgz"
        tar -C "$go_tmp" -xzf "$go_tmp/go.tgz"
        [ -x "$go_tmp/go/bin/go" ] || { echo "错误：Go 解压结果异常" >&2; exit 1; }
        rm -rf -- "${GO_SYS_DIR}.pre-upgrade"
        mv -f -- "$GO_SYS_DIR" "${GO_SYS_DIR}.pre-upgrade"
        mv -f -- "$go_tmp/go" "$GO_SYS_DIR"
        rm -rf -- "$go_tmp"
        go_now=$("$GO_SYS_DIR/bin/go" env GOVERSION)
        [ "$go_now" = "go$GO_REQUIRED" ] || { echo "错误：Go 升级后版本仍为 $go_now" >&2; exit 1; }
        echo "host Go 已升级到 $go_now"
    else
        echo "host Go 已是 $go_have，无需升级。"
    fi
else
    echo "警告：$GO_SYS_DIR/bin/go 不存在，跳过 Go 版本对齐。" >&2
fi

apt-get install -y dos2unix libfuse-dev
for tool in gcc g++ clang go node yarn gh ccache upx padjffs2 po2lmo; do
    command -v "$tool" >/dev/null || { echo "Missing WRT build tool: $tool" >&2; exit 1; }
done
apt-get clean
