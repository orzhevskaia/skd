#!/bin/zsh
set -eu
cd -- "${0:A:h}"
export QT_QPA_PLATFORM=cocoa
exec ./venv/bin/python -u app.py
