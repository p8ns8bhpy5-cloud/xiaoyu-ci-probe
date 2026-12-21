#!/bin/bash
# 本地交叉编译语法检查（Linux theos 工具链 + iPhoneOS16.5 SDK，关闭 modules）。
cd "$(dirname "$0")"
export THEOS=/home/user/theos PATH=/home/user/theos/toolchain/linux/iphone/bin:$PATH
make -j4 -k FINALPACKAGE=0 AxsXiaoyu_CFLAGS="-fno-modules -fobjc-arc -I./Headers -I./Sources -Wno-unused-variable -Wno-unused-function -Wno-unused-parameter -Wno-deprecated-declarations -Wno-arc-performSelector-leaks -Wno-objc-missing-super-calls -Wno-unused-private-field" ADDITIONAL_OBJCFLAGS=-fno-modules "$@" 2>&1 | sed 's/\x1b\[[0-9;]*m//g' | grep -E "error|Error [0-9]" | sort -u
