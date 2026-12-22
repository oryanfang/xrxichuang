#!/bin/sh
# Mac 上跑 Shared 的单元测试：sh tests/run.sh（或 gmake test）
set -e
cd "$(dirname "$0")/.."
mkdir -p tests/build
clang -fobjc-arc -Wall -Wextra -Wno-unused-parameter -Werror -framework Foundation -IShared -IEffects -Itests \
    Shared/*.m Effects/XRXDropSim.m tests/*.m -o tests/build/xrxtests
tests/build/xrxtests
