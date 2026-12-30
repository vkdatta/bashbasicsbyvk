_ts_to_ymd() {
local ts=$1
local days=$(( ts / 86400 ))
local z=$(( days + 719468 ))
local era=$(( (z >= 0 ? z : z - 146096) / 146097 ))
local doe=$(( z - era * 146097 ))
local yoe=$(( (doe - doe/1460 + doe/36524 - doe/146096) / 365 ))
local y=$(( yoe + era * 400 ))
local doy=$(( doe - (365*yoe + yoe/4 - yoe/100) ))
local mp=$(( (5*doy + 2) / 153 ))
local d=$(( doy - (153*mp + 2)/5 + 1 ))
local m=$(( mp + (mp < 10 ? 3 : -9) ))
[[ $m -le 2 ]] && y=$(( y + 1 ))
_YMD_Y=$y _YMD_M=$m _YMD_D=$d
}

_batch_stat() {
local p="$1"
declare -gA _FILE_TS=()
while IFS='|' read -r fname ts; do
[ -f "$fname" ] || continue
_FILE_TS["$fname"]=$ts
done < <(stat -c "%n|%Y" "$p"/* 2>/dev/null)
}

_flush_buckets() {
local -n _bkts="$1"
local item
_ov_begin
for dest in "${!_bkts[@]}"; do
while IFS= read -r item; do [ -n "$item" ] && _ov_plan_into -m "$dest" "$item"; done <<< "${_bkts[$dest]}"
done
for dest in "${!_bkts[@]}"; do
mkdir -p "$dest"
local -a batch=()
while IFS= read -r item; do
[ -n "$item" ] && batch+=("$item")
done <<< "${_bkts[$dest]}"
if [ ${#batch[@]} -gt 0 ]; then
_lk_load
for item in "${batch[@]}"; do _ov_put mv "$item" "$dest" && _carry_move "$item" "$_OV_TARGET"; done
fi
done
}

_orx_mode() { _mc_select ech "📁 Organise by extension:" "All files by ext" "Selected extension"; }
_orx_ext() { [ "$ech" = 2 ] || return 5; _bvk_read inputext "Extension (e.g. py or .py): " || return $(( $? == 1 ? 1 : 3 )); }
organise_by_ext() {
_mc_steps _orx_mode _orx_ext || return $(( $? == 2 ? 1 : 3 ))
local -a files=()
for f in "$path"/*; do [ -f "$f" ] && files+=("$f"); done
[ ${#files[@]} -eq 0 ] && { echo "No files"; return; }
case "$ech" in
1)
declare -A ext_buckets=()
for f in "${files[@]}"; do
local b="${f##*/}"
local e="${b##*.}"
[ "$e" = "$b" ] && e="noext"
ext_buckets["$path/$e"]+="$f"$'\n'
done
_flush_buckets ext_buckets
;;
2)
local ext="${inputext#.}"
[ -z "$ext" ] && ext="noext"
local folder="$path/$ext"
local -a batch=()
if [ "$ext" = "noext" ]; then
for f in "${files[@]}"; do
local b="${f##*/}"; [[ "$b" != *.* ]] && batch+=("$f")
done
else
for f in "${files[@]}"; do
[[ "${f##*.}" == "$ext" ]] && batch+=("$f")
done
fi
if [ ${#batch[@]} -gt 0 ]; then
mkdir -p "$folder"
_lk_load
_ov_begin
_ov_plan_into -m "$folder" "${batch[@]}"
for f in "${batch[@]}"; do _ov_put mv "$f" "$folder" && _carry_move "$f" "$_OV_TARGET"; done
fi
;;
esac
echo "💫 Organised by extension"
}

_ORG_MONTHS=(jan feb mar apr may jun jul aug sep oct nov dec)

# min/max year over files[] (needs _FILE_TS from _batch_stat)  → _MIN_Y _MAX_Y
_year_range() {
_MIN_Y=99999 _MAX_Y=0
local f
for f in "$@"; do
_ts_to_ymd "${_FILE_TS[$f]:-0}"
(( _YMD_Y < _MIN_Y )) && _MIN_Y=$_YMD_Y
(( _YMD_Y > _MAX_Y )) && _MAX_Y=$_YMD_Y
done
}

# Bucket helpers — the ONE definition of how years / months / days are grouped.
# Each sets a global and takes the parent folder as its last argument.
#   _year_dest  <y> <group_y> <min_y> <max_y>   → _YDEST   ($path/<y> or $path/<a>-<b>/<y>)
#   _month_dest <m> <group_m> <parent>          → _MDEST
#   _day_dest   <d> <group_d> <parent>          → _DDEST
_year_dest() {
if [ "$2" -eq 1 ]; then
_YDEST="$path/$1"
else
local offset=$(( $1 - $3 ))
local gstart=$(( $3 + (offset / $2) * $2 ))
local gend=$(( gstart + $2 - 1 ))
[ "$gend" -gt "$4" ] && gend=$4
_YDEST="$path/${gstart}-${gend}/$1"
fi
}

_month_dest() {
local mname="${_ORG_MONTHS[$(($1-1))]}"
if [ "$2" -eq 1 ]; then
_MDEST="$3/$mname"
else
local mgi=$(( ($1-1) / $2 ))
local mstart=$(( mgi * $2 + 1 ))
local mend=$(( mstart + $2 - 1 ))
[ "$mend" -gt 12 ] && mend=12
_MDEST="$3/${_ORG_MONTHS[$((mstart-1))]}-${_ORG_MONTHS[$((mend-1))]}/$mname"
fi
}

_day_dest() {
if [ "$2" -eq 1 ]; then
_DDEST="$3/$1"
else
local dgi=$(( ($1-1) / $2 ))
local dstart=$(( dgi * $2 + 1 ))
local dend=$(( dstart + $2 - 1 ))
[ "$dend" -gt 31 ] && dend=31
_DDEST="$3/${dstart}-${dend}/$1"
fi
}

organise_by_year() {
local -a files=()
for f in "$path"/*; do [ -f "$f" ] && files+=("$f"); done
[ ${#files[@]} -eq 0 ] && { echo "No files"; return; }
_bvk_read group_y "Number of years to group (1 = each year separate): " || return 3
[[ $group_y =~ ^[0-9]+$ ]] || group_y=1
_batch_stat "$path"
_year_range "${files[@]}"
declare -A buckets=()
for f in "${files[@]}"; do
_ts_to_ymd "${_FILE_TS[$f]:-0}"
_year_dest "$_YMD_Y" "$group_y" "$_MIN_Y" "$_MAX_Y"
buckets["$_YDEST"]+="$f"$'\n'
done
_flush_buckets buckets
echo "💫 Organised by year"
}

organise_by_year_month() { _organise_dated 0; }
organise_by_year_month_date() { _organise_dated 1; }

_ord_y() { _bvk_read group_y "Number of years to group: " || return $(( $? == 1 ? 1 : 3 )); }
_ord_m() { _bvk_read group_m "Number of months to group: " || return $(( $? == 1 ? 1 : 3 )); }
_ord_d() { (( with_days )) || return 5; _bvk_read group_d "Number of days to group: " || return $(( $? == 1 ? 1 : 3 )); }
_organise_dated() {             # WITH_DAYS(0|1): year > month [> day] buckets
local with_days=$1
local -a files=()
for f in "$path"/*; do [ -f "$f" ] && files+=("$f"); done
[ ${#files[@]} -eq 0 ] && { echo "No files"; return; }
_mc_steps _ord_y _ord_m _ord_d || return 3
[[ $group_y =~ ^[0-9]+$ ]] || group_y=1
[[ $group_m =~ ^[0-9]+$ ]] || group_m=1
[[ $group_d =~ ^[0-9]+$ ]] || group_d=1
_batch_stat "$path"
_year_range "${files[@]}"
declare -A buckets=()
for f in "${files[@]}"; do
_ts_to_ymd "${_FILE_TS[$f]:-0}"
local m=$_YMD_M d=$_YMD_D dest
_year_dest "$_YMD_Y" "$group_y" "$_MIN_Y" "$_MAX_Y"
_month_dest "$m" "$group_m" "$_YDEST"; dest=$_MDEST
if (( with_days )); then _day_dest "$d" "$group_d" "$_MDEST"; dest=$_DDEST; fi
buckets["$dest"]+="$f"$'\n'
done
_flush_buckets buckets
if (( with_days )); then echo "💫 Organised by year(s) > month(s) > date(s)"
else echo "💫 Organised by year(s) > month(s)"; fi
}

unorganise() {
_mc_select uch "🔄 Unorganise and bring to current location:" "Unorganise all" "Unorganise selected folders" || return $(( $? == 2 ? 1 : 3 ))
if [ "$uch" = "1" ]; then
_carry_flatten_into "$path" "$path" 2   # locks + shortcuts follow; a locked empty folder is kept
echo "💫 All files brought to current location. Empty folders removed."
else
if select_items_common "🔄 Unorganise (folders only)"; then
for dir in "${selected_items[@]}"; do
[ -d "$dir" ] || continue
_carry_flatten_into "$path" "$dir" 1
done
echo "💫 Selected folders unorganised."
else
_mc_unwind && return 1; return 3        # u / nothing chosen: back to the Organise menu
fi
fi
}

organise_by_az() {
local -a items=()
for f in "$path"/*; do [ -e "$f" ] && items+=("$f"); done
[ ${#items[@]} -eq 0 ] && { echo "No items"; return; }
declare -A az_buckets=()
declare -A new_dirs=()
for f in "${items[@]}"; do
local b="${f##*/}"
local first="${b:0:1}"
local key
# normalise to uppercase for A-Z, keep digits/symbols as-is
if [[ "$first" =~ [a-zA-Z] ]]; then
key="${first^^}"
elif [[ "$first" =~ [0-9] ]]; then
key="$first"
else
key="#"
fi
local dest="$path/$key"
new_dirs["$dest"]=1
az_buckets["$dest"]+="$f"$'\n'
done
# remove entries that would move a folder into itself
for dest in "${!az_buckets[@]}"; do
[ -d "$dest" ] && [ "${new_dirs[$dest]+_}" ] && {
# strip that entry out — it's a pre-existing folder matching a key
local cleaned=""
while IFS= read -r item; do
[ "$item" = "$dest" ] && continue
[ -n "$item" ] && cleaned+="$item"$'\n'
done <<< "${az_buckets[$dest]}"
az_buckets["$dest"]="$cleaned"
}
done
_flush_buckets az_buckets
echo "💫 Organised A-Z"
}

organise_menu() {
local rc
while true; do
_mc_select och "📂 Organise files in current location ($path):" "Organise by ext" "Organise by year(s) (metadata)" \
  "Organise by year(s) > month(s) (metadata)" "Organise by year(s) > month(s) > date(s) (metadata)" \
  "Unorganise and bring it to current location" "Organise A-Z" || return $(( $? == 2 ? 1 : 0 ))
case "$och" in
1) organise_by_ext ;;
2) organise_by_year ;;
3) organise_by_year_month ;;
4) organise_by_year_month_date ;;
5) unorganise ;;
6) organise_by_az ;;
*) _bvk_invalid ;;
esac
rc=$?
_mc_unwind && return 1
[ "$rc" -eq 3 ] && continue                  # u inside a choice: the Organise menu again
return "$rc"
done
}
