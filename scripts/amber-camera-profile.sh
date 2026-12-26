#!/bin/sh
# Apply on Amber after installing Jolla Camera. Keep its time estimate in
# sync with the encoder by selecting the rate in the recorder binding.
set -eu
view=/usr/lib64/qt5/qml/com/jolla/camera/capture/CaptureView.qml
old='videoBitRate: Settings.global.videoBitRate'
new='videoBitRate: camera.videoRecorder.resolution.width === 1920 && camera.videoRecorder.resolution.height === 1080 ? Math.min(Settings.global.videoBitRate, 20000000) : Settings.global.videoBitRate'
if grep -Fq "$new" "$view"; then exit 0; fi
test "$(grep -Fc "$old" "$view")" = 1
grep -q 'id: camera$' "$view"
backup=/root/CaptureView.qml.$(sha256sum "$view" | cut -d' ' -f1)
cp "$view" "$backup"
tmp=$(mktemp "$view.XXXXXX")
trap 'rm -f "$tmp"' EXIT
awk -v old="$old" -v new="$new" '
    index($0, old) { $0 = substr($0, 1, index($0, old) - 1) new }
    { print }
' "$view" > "$tmp"
grep -Fq "$new" "$tmp"
chmod 644 "$tmp"
mv "$tmp" "$view"
