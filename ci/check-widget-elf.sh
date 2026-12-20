#!/usr/bin/env bash
# Validate the link result independently of a complete APK. Run with the Linux NDK.
set -euo pipefail
abi=${1:?Expected an Android ABI}
library=${2:?Expected a path to libtwidget.so}
ndk=${ARIGRAM_NDK_HOME:-$ANDROID_HOME/ndk/27.2.12479018}
case "$abi" in
    arm64-v8a)   machine=AArch64; class=ELF64 ;;
    armeabi-v7a) machine=ARM; class=ELF32 ;;
    x86)         machine='Intel 80386'; class=ELF32 ;;
    x86_64)      machine='Advanced Micro Devices X86-64'; class=ELF64 ;;
    *) echo "Unexpected Android ABI" >&2; exit 1 ;;
esac
export LC_ALL=C
info=$("$ndk/toolchains/llvm/prebuilt/linux-x86_64/bin/llvm-readelf" -W -h -l --dyn-syms "$library")
awk -v machine="$machine" -v class="$class" '
    $1 == "Class:" { right_class = ($2 == class) }
    $1 == "Machine:" { sub(/^[[:space:]]*Machine:[[:space:]]*/, ""); right_cpu = ($0 == machine) }
    $1 == "Type:" { shared = ($2 == "DYN") }
    $1 == "LOAD" { segments++; if ($NF != "0x4000") misaligned++ }
    $4 == "FUNC" && $5 == "GLOBAL" && $6 == "DEFAULT" && $7 != "UND" && $8 == "JNI_OnLoad" { jni = 1 }
    END { exit !(right_class && right_cpu && shared && segments && !misaligned && jni) }
' <<<"$info" || { echo "Invalid $abi widget ELF, LOAD alignment or JNI export" >&2; exit 1; }
echo "$abi: shared library, 16 KiB LOAD alignment and JNI_OnLoad verified"
