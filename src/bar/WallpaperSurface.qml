import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick

import qs.src.services

// Wallpaper cards stay on the background layer, behind real Hyprland windows.
// A separate transparent input layer handles the picker without hiding them.
PanelWindow {
    id: wallpaperSurface
    property var targetScreen
    screen: targetScreen
    visible: true
    color: "#101116"
    anchors { top: true; bottom: true; left: true; right: true }
    WlrLayershell.layer: WlrLayer.Background
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    WlrLayershell.exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "quickshell-wallpaper"

    readonly property string stateFile: (Quickshell.env("XDG_STATE_HOME")
        || (Quickshell.env("HOME") + "/.local/state")) + "/quickshell/current-wallpaper"
    property var wallpapers: []
    property string currentPath: ""
    property int selectedIndex: 0
    property bool active: false
    property bool opening: false
    property bool closing: false
    property bool confirming: false
    property bool expanding: false
    property string pendingPath: ""
    property bool openRequested: false
    property bool scanFinished: false
    property bool stateLoaded: false

    IpcHandler {
        target: "wallpaper"
        function open(): void { wallpaperSurface.open() }
    }

    readonly property real cardScale: 0.72
    readonly property real cardStep: width * (cardScale + 0.015)

    function syncSelection() {
        const index = wallpapers.indexOf(currentPath)
        if (index >= 0 && !active)
            selectedIndex = index
    }

    function open() {
        if (active) return
        if (!scanFinished || !stateLoaded) {
            openRequested = true
            return
        }
        if (!wallpapers.length) return
        syncSelection()
        opening = true
        closing = false
        confirming = false
        expanding = false
        active = true
        openRequested = false
        restoreBlurTimer.stop()
        hideWindows.running = true
        revealTimer.restart()
        Qt.callLater(function() { pickerKeys.forceActiveFocus() })
    }

    function ready() {
        syncSelection()
        if (openRequested && scanFinished && stateLoaded)
            open()
    }

    function move(delta) {
        if (confirming || closing || opening) return
        selectedIndex = Math.max(0, Math.min(wallpapers.length - 1, selectedIndex + delta))
    }

    function choose(index) {
        if (!active || opening || closing || confirming || index < 0 || index >= wallpapers.length)
            return
        if (index !== selectedIndex) {
            selectedIndex = index
            return
        }
        confirming = true
        pendingPath = wallpapers[index]
        // Start the wallpaper expansion and window fade together. The script
        // saves the selection immediately and generates the palette later.
        expanding = true
        expandTimer.restart()
        showWindows.running = true
        if (pendingPath !== currentPath) {
            applyWallpaper.command = [Quickshell.shellDir + "/scripts/apply-wallpaper.sh", pendingPath]
            applyWallpaper.running = true
        }
    }

    function finishConfirmation() {
        if (!confirming) return
        active = false
        confirming = false
        expanding = false
    }

    function cancel() {
        if (!active || closing || confirming) return
        const original = wallpapers.indexOf(currentPath)
        if (original >= 0) selectedIndex = original
        closing = true
        cancelTimer.restart()
        showWindows.running = true
    }

    Process {
        id: scanWallpapers
        command: ["find", Config.wallpaperDirectory, "-type", "f"]
        stdout: StdioCollector {
            onStreamFinished: {
                const paths = text.trim().split("\n").filter(path =>
                    /\.(png|jpe?g|webp|bmp|avif)$/i.test(path)).sort()
                if (wallpaperSurface.currentPath && !paths.includes(wallpaperSurface.currentPath))
                    paths.unshift(wallpaperSurface.currentPath)
                wallpaperSurface.wallpapers = paths
                wallpaperSurface.scanFinished = true
                wallpaperSurface.ready()
            }
        }
    }
    Process {
        id: readCurrent
        command: ["cat", wallpaperSurface.stateFile]
        stdout: StdioCollector {
            onStreamFinished: {
                wallpaperSurface.currentPath = text.trim()
                wallpaperSurface.stateLoaded = true
                wallpaperSurface.ready()
            }
        }
        onExited: function() {
            if (!wallpaperSurface.stateLoaded) {
                wallpaperSurface.stateLoaded = true
                wallpaperSurface.ready()
            }
        }
    }
    Process {
        id: applyWallpaper
        onExited: function(exitCode) {
            if (exitCode !== 0) {
                console.warn("Could not set wallpaper:", wallpaperSurface.wallpapers[wallpaperSurface.selectedIndex])
                wallpaperSurface.confirming = false
                wallpaperSurface.expanding = false
                wallpaperSurface.expandTimer.stop()
                const original = wallpaperSurface.wallpapers.indexOf(wallpaperSurface.currentPath)
                if (original >= 0) wallpaperSurface.selectedIndex = original
                wallpaperSurface.closing = true
                wallpaperSurface.cancelTimer.restart()
                showWindows.running = true
                return
            }
            wallpaperSurface.currentPath = wallpaperSurface.pendingPath
        }
    }
    Process {
        id: hideWindows
        command: ["hyprctl", "eval", "wallpaperWindowFade.hide()"]
        onExited: function(exitCode) {
            if (exitCode !== 0)
                console.warn("Could not fade windows for wallpaper picker")
        }
    }
    Process {
        id: showWindows
        command: ["hyprctl", "eval", "wallpaperWindowFade.show()"]
        onExited: function(exitCode) {
            if (exitCode !== 0)
                console.warn("Could not restore window opacity")
            else if (!wallpaperSurface.active || wallpaperSurface.expanding || wallpaperSurface.closing)
                restoreBlurTimer.restart()
        }
    }
    Process {
        id: restoreBlur
        command: ["hyprctl", "eval", "wallpaperWindowFade.restore_blur()"]
    }
    Timer {
        id: restoreBlurTimer
        interval: 260
        onTriggered: restoreBlur.running = true
    }
    Timer {
        id: revealTimer
        interval: 30
        onTriggered: wallpaperSurface.opening = false
    }
    Timer {
        id: expandTimer
        interval: 340
        onTriggered: wallpaperSurface.finishConfirmation()
    }
    Timer {
        id: cancelTimer
        interval: 340
        onTriggered: {
            wallpaperSurface.active = false
            wallpaperSurface.closing = false
        }
    }
    Component.onCompleted: {
        readCurrent.running = true
        scanWallpapers.running = true
    }

    PanelWindow {
        id: pickerInput
        screen: wallpaperSurface.targetScreen
        visible: wallpaperSurface.active
        color: "transparent"
        anchors { top: true; bottom: true; left: true; right: true }
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
        WlrLayershell.exclusionMode: ExclusionMode.Ignore
        WlrLayershell.namespace: "quickshell-wallpaper-picker"

        Item {
            id: pickerKeys
            anchors.fill: parent
            focus: wallpaperSurface.active
            Keys.onPressed: function(event) {
                if (event.key === Qt.Key_Left) {
                    wallpaperSurface.move(-1)
                    event.accepted = true
                } else if (event.key === Qt.Key_Right) {
                    wallpaperSurface.move(1)
                    event.accepted = true
                } else if (event.key === Qt.Key_Enter || event.key === Qt.Key_Return) {
                    wallpaperSurface.choose(wallpaperSurface.selectedIndex)
                    event.accepted = true
                } else if (event.key === Qt.Key_Escape) {
                    wallpaperSurface.cancel()
                    event.accepted = true
                }
            }
            MouseArea {
                anchors.fill: parent
                enabled: wallpaperSurface.active && !wallpaperSurface.confirming && !wallpaperSurface.closing
                onClicked: function(mouse) {
                    if (mouse.x < width * 0.14)
                        wallpaperSurface.choose(wallpaperSurface.selectedIndex - 1)
                    else if (mouse.x > width * 0.86)
                        wallpaperSurface.choose(wallpaperSurface.selectedIndex + 1)
                    else
                        wallpaperSurface.choose(wallpaperSurface.selectedIndex)
                }
            }
        }
    }

    Item {
        anchors.fill: parent
        Repeater {
            model: wallpaperSurface.wallpapers
            delegate: Item {
                required property string modelData
                required property int index
                readonly property int distance: index - wallpaperSurface.selectedIndex
                readonly property bool selected: distance === 0
                readonly property bool expanded: !wallpaperSurface.active || wallpaperSurface.opening
                    || wallpaperSurface.closing || wallpaperSurface.expanding
                readonly property bool fullSize: expanded && selected
                readonly property bool near: Math.abs(distance) <= 1
                width: wallpaperSurface.width
                height: wallpaperSurface.height
                transformOrigin: Item.Center
                scale: fullSize ? 1 : wallpaperSurface.cardScale
                x: fullSize ? 0 : distance * wallpaperSurface.cardStep
                y: 0
                z: selected ? 2 : 1
                opacity: expanded ? (selected ? 1 : 0) : (near ? 1 : 0)
                visible: opacity > 0.01
                Behavior on x {
                    NumberAnimation { duration: 300; easing.type: Easing.OutCubic }
                }
                Behavior on scale {
                    NumberAnimation { duration: 320; easing.type: Easing.OutCubic }
                }
                Behavior on opacity { NumberAnimation { duration: 170; easing.type: Easing.OutCubic } }

                Image {
                    anchors.fill: parent
                    source: (index === wallpaperSurface.wallpapers.indexOf(wallpaperSurface.currentPath)
                        || (wallpaperSurface.active && Math.abs(index - wallpaperSurface.selectedIndex) <= 2))
                        ? "file://" + modelData : ""
                    sourceSize.width: wallpaperSurface.width
                    sourceSize.height: wallpaperSurface.height
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    cache: true
                    smooth: true
                }
            }
        }
    }
}
