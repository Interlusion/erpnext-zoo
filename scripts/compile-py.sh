#!/bin/sh
# Compiles every Python file of the repository without writing bytecode, with
# the Python on PATH. CI and `make lint` run it in python:3.14, the image's
# Python.
set -eu
cd "$(dirname "$0")/.."
find scripts -name '*.py' -exec python -c '
import sys
for path in sys.argv[1:]:
    with open(path, encoding="utf-8") as f:
        compile(f.read(), path, "exec")
' {} +
