-- Loaded by ~/.config/hypr/hyprland.lua. Quickshell calls these through
-- hyprctl eval while the wallpaper picker is open.
wallpaperWindowFade = {
    hide = function()
        -- Disable blur before fading the windows so the wallpaper stays sharp.
        hl.config({ decoration = {
            blur = { enabled = false },
            active_opacity = 0.0,
            inactive_opacity = 0.0,
            fullscreen_opacity = 0.0,
        } })
    end,
    show = function()
        hl.config({ decoration = {
            active_opacity = 1.0,
            inactive_opacity = 1.0,
            fullscreen_opacity = 1.0,
        } })
    end,
    restore_blur = function()
        hl.config({ decoration = { blur = { enabled = true } } })
    end,
}

-- fadeSwitch governs opacity changes on existing windows, including the picker.
hl.animation({ leaf = "fadeSwitch", enabled = true, speed = 2, bezier = "easeOutQuint" })
