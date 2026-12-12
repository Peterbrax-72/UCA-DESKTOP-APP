#!/usr/bin/env bash
# Freeze the backend into backend/dist/uca-server/ (Linux/macOS; Windows uses build_server.ps1 logic in the workflow)
set -euo pipefail
cd "$(dirname "$0")"
SEP=":"
pyinstaller --noconfirm --clean --onedir --name uca-server \
  --add-data "index.html${SEP}." --add-data "app.js${SEP}." --add-data "style.css${SEP}." --add-data "theme.css${SEP}." \
  --add-data "vendor${SEP}vendor" \
  run_server.py
