#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d ./Tests/.run.XXXXXX)
trap 'rm -rf -- "${work:?}"' EXIT

# Timing.m targets the retired AUSLeaders schema and is not in this suite.
for name in AppDuration ChargeSession PowerGate UnplugDay HistorySort; do
    clang -arch arm64e -fobjc-arc -framework Foundation -framework UIKit \
        "Tests/$name.m" -o "${work:?}/$name"
    ldid -STests/Tool.entitlements "${work:?}/$name"
    (cd "${work:?}" && "./$name")
done
