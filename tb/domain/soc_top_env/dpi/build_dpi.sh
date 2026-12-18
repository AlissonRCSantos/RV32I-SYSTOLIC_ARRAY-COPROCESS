#!/bin/sh
# Gera dpi/libsoc_dpi.so (requer python3-dev / python3-config).
set -e
cd "$(dirname "$0")"
PYCFG=${PYTHON_CONFIG:-python3-config}
gcc -shared -fPIC -O2 $($PYCFG --includes) soc_dpi_wrapper.c -o libsoc_dpi.so $($PYCFG --ldflags --embed)
echo "gerado: $(pwd)/libsoc_dpi.so"
