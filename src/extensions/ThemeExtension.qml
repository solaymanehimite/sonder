pragma Singleton

import Quickshell
import QtQuick

import qs.src.services

Singleton {
    id: extension

    readonly property string extensionId: "theme"
    readonly property string title: "Theme"
    readonly property bool hasMode: false
    readonly property string actionName: Theme.dark ? "Use light theme" : "Use dark theme"
    readonly property string actionIconName: "theme"
    readonly property var keywords: ["theme", "dark", "light", "appearance", "mode"]

    function activate() {
        Theme.toggle();
        return "close";
    }
}
