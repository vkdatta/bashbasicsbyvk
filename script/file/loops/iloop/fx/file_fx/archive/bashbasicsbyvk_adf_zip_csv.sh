#!/usr/bin/env bash
# bashbasicsbyvk_adf_zip_csv.sh
# adf-staging='file/zip/zip.select.items.csv'
# ════════════════════════════════════════════════════════════════════════════
#  ADF — zip.select.items.csv
#  CSV-driven compress (same as z-): col1 = filename or absolute path.
#  Format follows the compress_format setting (any archive format id, or ask).
# ════════════════════════════════════════════════════════════════════════════

_fx_adf_zip_select_csv() { _csv_run "Compressing" _compress_paths; }
_fx_adf_register_fx "zip.select.items.csv" "_fx_adf_zip_select_csv"
