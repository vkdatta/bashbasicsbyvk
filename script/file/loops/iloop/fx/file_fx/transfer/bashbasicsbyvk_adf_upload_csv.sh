#!/usr/bin/env bash
# bashbasicsbyvk_adf_upload_csv.sh
# adf-staging='file/upload/upload.select.items.csv'
# ════════════════════════════════════════════════════════════════════════════
#  ADF — upload.select.items.csv
#  CSV-driven upload: col1 = filename or absolute path, uploaded immediately.
# ════════════════════════════════════════════════════════════════════════════

_fx_adf_upload_select_csv() { _csv_run "Uploading" _up_do_multipart_upload; }
_fx_adf_register_fx "upload.select.items.csv" "_fx_adf_upload_select_csv"
