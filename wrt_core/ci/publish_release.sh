#!/usr/bin/env bash
# 把一次构建的产物发布到「品牌型号-YYYYMMDD」日聚合 Release。
# 同一天、同一品牌型号的多套配置（如 Open/Closed）会并发调用本脚本，
# 因此需要容忍 create 冲突，并且只写静态 body，避免相互覆盖。
set -euo pipefail

tag=${1:?usage: publish_release.sh <tag> <body_file> <files_dir>}
body=${2:?usage: publish_release.sh <tag> <body_file> <files_dir>}
files_dir=${3:?usage: publish_release.sh <tag> <body_file> <files_dir>}

export GH_TOKEN="${GH_TOKEN:-${GITHUB_TOKEN:-}}"
if [[ -z ${GH_REPO:-} && -n ${GITHUB_REPOSITORY:-} ]]; then
    export GH_REPO="$GITHUB_REPOSITORY"
fi
if [[ -z $GH_TOKEN ]]; then
    echo "错误：缺少 GH_TOKEN / GITHUB_TOKEN" >&2
    exit 1
fi
if [[ ! -f $body ]]; then
    echo "错误：Release 说明文件不存在：$body" >&2
    exit 1
fi
if [[ ! -d $files_dir ]]; then
    echo "错误：待发布目录不存在：$files_dir" >&2
    exit 1
fi

repo="repos/${GH_REPO:?}"
ref="$repo/git/ref/tags/$tag"
# 同日并发任务只创建一次标签，永不移动已有标签。
for attempt in 1 2 3; do
    if gh api "$ref" --jq .object.sha; then break; fi
    gh api "$repo/git/refs" -f "ref=refs/tags/$tag" -f "sha=${GITHUB_SHA:?}" --jq .object.sha || :
    if gh api "$ref" --jq .object.sha; then break; fi
    sleep 4
done
gh api "$ref" --jq .object.sha || { echo "::error::无法验证标签 $tag"; exit 1; }

mapfile -d '' files < <(find "$files_dir" -maxdepth 1 -type f -print0 | sort -z)
if (( ${#files[@]} == 0 )); then
    echo "错误：$files_dir 中没有可上传的文件" >&2
    exit 1
fi
for attempt in 1 2 3 4 5; do
    if gh release view "$tag" --json tagName; then break; fi
    if gh release create "$tag" --verify-tag --title "$tag" --notes-file "$body"; then break; fi
    sleep 4
done
gh release view "$tag" --json url
printf '发布到 %s 的文件：\n' "$tag"
printf '  %s\n' "${files[@]}"
for attempt in 1 2 3; do
    if gh release upload "$tag" "${files[@]}" --clobber; then break; fi
    if (( attempt == 3 )); then exit 1; fi
    sleep 5
done
echo "已发布 ${#files[@]} 个文件到 $tag。"
