#!/bin/sh
# Gera dpi/libcoproc_dpi.so (requer python3-dev / python3-config).
set -e
cd "$(dirname "$0")"
PYCFG=${PYTHON_CONFIG:-python3-config}
gcc -shared -fPIC -O2 $($PYCFG --includes) coproc_dpi_wrapper.c -o libcoproc_dpi.so $($PYCFG --ldflags --embed)
echo "gerado: $(pwd)/libcoproc_dpi.so"
