#!/usr/bin/env bash
# bashbasicsbyvk_adf_upload_text_csv.sh
# adf-staging='file/upload/upload.text.select.items.csv'
# ════════════════════════════════════════════════════════════════════════════
#  ADF — upload.text.select.items.csv
#  CSV-driven merged-text upload (same as c2c-): the listed files are merged
#  into ONE encrypted text blob. Folders are not supported (use upload.*).
# ════════════════════════════════════════════════════════════════════════════

_fx_adf_upload_text_select_csv() { _csv_run "Uploading (text)" _c2c_paths; }
_fx_adf_register_fx "upload.text.select.items.csv" "_fx_adf_upload_text_select_csv"
