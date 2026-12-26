#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p logs android
root=$PWD
cd android
test -f build/envsetup.sh
while read -r dir url sha; do
    if [[ ! -e $dir ]]; then
        git clone --no-checkout "$url" "$dir"
        git -C "$dir" checkout --detach "$sha"
    fi
    test "$(git -C "$dir" rev-parse HEAD)" = "$sha"
    git -C "$dir" submodule update --init --recursive
done < "$root/sources.lock"
pending=()
while read -r patch; do
    project=${patch#"$root/patches/"}
    project=${project%.patch}
    if git -C "$project" apply --reverse --check "$patch" 2>/dev/null; then continue; fi
    git -C "$project" apply --check "$patch"
    pending+=("$project")
done < <(find "$root/patches" -name '*.patch' | sort)
for project in "${pending[@]}"; do
    git -C "$project" apply "$root/patches/$project.patch"
done
cp -a "$root/overlay/." .
test -f kernel/yandex/sdm660/arch/arm64/configs/sailfish_Amber_defconfig
test -f hybris/mw/libhybris/libhybris/compat/ui/Android.mk
