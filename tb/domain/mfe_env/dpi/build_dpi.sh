#!/bin/sh
# Gera dpi/libmfe_dpi.so (requer python3-dev / python3-config).
set -e
cd "$(dirname "$0")"
PYCFG=${PYTHON_CONFIG:-python3-config}
gcc -shared -fPIC -O2 $($PYCFG --includes) mfe_dpi_wrapper.c -o libmfe_dpi.so $($PYCFG --ldflags --embed)
echo "gerado: $(pwd)/libmfe_dpi.so"
