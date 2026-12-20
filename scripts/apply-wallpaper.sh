#!/usr/bin/env bash
set -euo pipefail

wallpaper=${1:?usage: apply-wallpaper.sh <image>}

if [[ ! -f $wallpaper ]]; then
    printf 'Wallpaper does not exist: %s\n' "$wallpaper" >&2
    exit 1
fi

state_dir="${XDG_STATE_HOME:-$HOME/.local/state}/quickshell"
mkdir -p "$state_dir"

# Persist the selected wallpaper before returning to Quickshell. Theme
# generation must not hold up its expansion or the windows fading back in.
state_tmp=$(mktemp "$state_dir/current-wallpaper.XXXXXXXX")
printf '%s\n' "$wallpaper" > "$state_tmp"
mv -f "$state_tmp" "$state_dir/current-wallpaper"

# Serialize palette writes. Each queued job reads the latest selection after
# acquiring the lock, so a slower old image cannot overwrite a newer theme.
(
    exec 9>"$state_dir/matugen.lock"
    flock -x 9
    IFS= read -r latest < "$state_dir/current-wallpaper" || exit 0
    [[ -f $latest ]] || exit 0
    matugen --config "$HOME/.config/matugen/config.toml" image "$latest" \
        --mode dark \
        --source-color-index 0 \
        --quiet
) </dev/null >>"$state_dir/matugen.log" 2>&1 &
