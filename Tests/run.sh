#!/bin/sh
set -eu
root=$(pwd)
case "$root" in /rootfs/*) compiler_root=${root#/rootfs} ;; *) compiler_root=$root ;; esac
work=$(mktemp -d ./Tests/.run.XXXXXX)
trap 'rm -rf -- "${work:?}"' EXIT

# Timing.m targets the retired AUSLeaders schema and is not in this suite.
for name in AppDuration ChargeSession ScreenOff PowerGate UnplugDay HistorySort DisplayUsage; do
    clang -arch arm64e -fobjc-arc -framework Foundation -framework UIKit \
        "$compiler_root/Tests/$name.m" -o "${work:?}/$name"
    ldid -S"$compiler_root/Tests/Tool.entitlements" "${work:?}/$name"
    (cd "${work:?}" && "./$name")
done
