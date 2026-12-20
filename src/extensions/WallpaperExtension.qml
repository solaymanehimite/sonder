pragma Singleton

import Quickshell
import QtQuick

Singleton {
    readonly property string extensionId: "wallpaper"
    readonly property string title: "Wallpaper"
    readonly property bool hasMode: false
    readonly property string actionName: "Switch wallpapers"
    readonly property string actionIconName: "wallpaper"
    readonly property var keywords: ["wallpaper", "wallpapers", "background"]

    function activate() {
        return "wallpaper";
    }
}
