#!/bin/sh
# Gera dpi/libcore_dpi.so (requer python3-dev / python3-config).
set -e
cd "$(dirname "$0")"
PYCFG=${PYTHON_CONFIG:-python3-config}
gcc -shared -fPIC -O2 $($PYCFG --includes) rv32i_dpi_wrapper.c -o libcore_dpi.so $($PYCFG --ldflags --embed)
echo "gerado: $(pwd)/libcore_dpi.so"
