# Hyprland wallpaper picker integration

Add this line to `~/.config/hypr/hyprland.lua` after defining the `easeOutQuint` curve:

```lua
dofile(os.getenv("HOME") .. "/.config/quickshell/hyprland/wallpaper-fade.lua")
```

The picker calls the functions in `wallpaper-fade.lua` through `hyprctl eval`. It fades windows without blurring the wallpaper, then restores opacity and blur when the picker closes.
