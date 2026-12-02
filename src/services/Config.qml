pragma Singleton

import Quickshell
import Quickshell.Io
import QtQuick

Singleton {
    readonly property string fontFamily: "Rubik"
    readonly property real uiScale: 1.08
    readonly property string iconDirectory: Quickshell.shellDir + "/assets/icons"
    readonly property string wallpaperDirectory: Quickshell.env("HOME") + "/Pictures/Wallpapers"
    readonly property string themeFile: Quickshell.shellDir + "/theme.conf"
    // Defaults are used until a user changes the dock. Keep personal pins
    // outside the tracked shell configuration.
    property var dockFavorites: ["org.mozilla.firefox", "org.gnome.Nautilus", "Alacritty"]

    FileView {
        id: dockFavoritesFile
        path: Quickshell.statePath("dock-favorites.json")
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try {
                const saved = JSON.parse(text());
                if (Array.isArray(saved) && saved.every(id => typeof id === "string"))
                    Config.dockFavorites = saved;
            } catch (error) {
                console.warn("Invalid dock favorites:", error);
            }
        }
    }

    function isDockFavorite(id) {
        const key = String(id || "").toLowerCase().replace(/\.desktop$/, "");
        return dockFavorites.some(favorite =>
            String(favorite).toLowerCase().replace(/\.desktop$/, "") === key);
    }

    function toggleDockFavorite(id) {
        if (!id)
            return;
        const favorites = isDockFavorite(id)
            ? dockFavorites.filter(favorite =>
                String(favorite).toLowerCase().replace(/\.desktop$/, "")
                    !== String(id).toLowerCase().replace(/\.desktop$/, ""))
            : [...dockFavorites, id];
        dockFavorites = favorites;
        dockFavoritesFile.setText(JSON.stringify(favorites) + "\n");
    }

    // Shared layout, shape, and motion tokens.
    readonly property int barGap: 10
    readonly property int barHeight: Math.round(27 * uiScale)
    readonly property int menuRadius: 44
    readonly property int tileRadius: 18
    readonly property int space0: 0
    readonly property int space1: 1
    readonly property int space2: 2
    readonly property int space3: 3
    readonly property int space4: 4
    readonly property int space6: 6
    readonly property int space7: 7
    readonly property int space8: 8
    readonly property int space10: 10
    readonly property int space12: 12
    readonly property int space14: 14
    readonly property int space16: 16
    readonly property int space18: 18
    readonly property int space24: 24
    readonly property int space28: 28
    readonly property int standardAnimation: 180
    readonly property int menuAnimation: 220
}
