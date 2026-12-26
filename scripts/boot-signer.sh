#!/usr/bin/env bash
set -euo pipefail
android=$(cd "$(dirname "$0")/../android" && pwd)
jdk=$android/prebuilts/jdk/jdk11/linux-x86/bin
bc=$android/prebuilts/cmdline-tools/tools/lib/external/org/bouncycastle/bcprov-jdk15on/1.56/bcprov-jdk15on-1.56.jar
classes=$(mktemp -d)
trap 'rm -rf "$classes"' EXIT
"$jdk/javac" -cp "$bc" -d "$classes" "$android"/system/extras/verity/{BootSignature,Utils}.java
"$jdk/java" -cp "$classes:$bc" com.android.verity.BootSignature "$@"
