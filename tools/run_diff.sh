#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Differential runner: mbel's legacy dialect vs upstream TomFrost/Jexl
# v2.3.0 (MIT, Copyright (c) 2020 Tom Shawver — see
# THIRD_PARTY_NOTICES.md). Jexl is used from the environment, not vendored.
# usage: ./tools/run_diff.sh <corpus-file>
cd "$(dirname "$0")/.."
c="${1:-tools/corpus.txt}"
node tools/jexl_driver.js "$c" > /tmp/jexl.out
moon run cmd/main -- "$(cat "$c")" 2>/dev/null > /tmp/mbel.out
diff /tmp/jexl.out /tmp/mbel.out && echo "=== IDENTICAL: $c ==="
