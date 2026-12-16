import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick

// The wallpaper and its browser are the SAME layer-shell surface. Its image
// stays mounted while the surface temporarily moves above application windows.
PanelWindow {
    id: wallpaper
    property var targetScreen
    screen: targetScreen
    visible: true
    color: "#101116"
    anchors { top: true; bottom: true; left: true; right: true }
    // Stay below the bar's Overlay layer but above application windows.
    WlrLayershell.layer: active ? WlrLayer.Top : WlrLayer.Background
    WlrLayershell.keyboardFocus: active ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    WlrLayershell.exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "quickshell-wallpaper"

    readonly property string directory: Quickshell.env("HOME") + "/Pictures/Wallpapers"
    readonly property string stateFile: (Quickshell.env("XDG_STATE_HOME")
        || (Quickshell.env("HOME") + "/.local/state")) + "/quickshell/current-wallpaper"
    property var wallpapers: []
    property string currentPath: ""
    property int selectedIndex: 0
    property bool active: false
    property bool opening: false
    property bool closing: false
    property bool confirming: false
    property bool applyFinished: false
    property bool expandFinished: false
    property bool openRequested: false
    property bool scanFinished: false
    property bool stateLoaded: false

    IpcHandler {
        target: "wallpaper"
        function open(): void { wallpaper.open() }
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
        active = true
        openRequested = false
        revealTimer.restart()
        Qt.callLater(function() { keyTarget.forceActiveFocus() })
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
        applyFinished = false
        expandFinished = false
        expandTimer.restart()
        if (wallpapers[index] === currentPath) {
            applyFinished = true
        } else {
            applyWallpaper.command = [Quickshell.shellDir + "/scripts/apply-wallpaper.sh", wallpapers[index]]
            applyWallpaper.running = true
        }
    }

    function finishConfirmation() {
        if (!confirming || !applyFinished || !expandFinished) return
        active = false
        confirming = false
        // The selected Image is now the background Image; no other surface is revealed.
    }

    function cancel() {
        if (!active || closing || confirming) return
        const original = wallpapers.indexOf(currentPath)
        if (original >= 0) selectedIndex = original
        closing = true
        cancelTimer.restart()
    }

    Process {
        id: scanWallpapers
        command: ["find", wallpaper.directory, "-type", "f"]
        stdout: StdioCollector {
            onStreamFinished: {
                const paths = text.trim().split("\n").filter(path =>
                    /\.(png|jpe?g|webp|bmp|avif)$/i.test(path)).sort()
                if (wallpaper.currentPath && !paths.includes(wallpaper.currentPath))
                    paths.unshift(wallpaper.currentPath)
                wallpaper.wallpapers = paths
                wallpaper.scanFinished = true
                wallpaper.ready()
            }
        }
    }
    Process {
        id: readCurrent
        command: ["cat", wallpaper.stateFile]
        stdout: StdioCollector {
            onStreamFinished: {
                wallpaper.currentPath = text.trim()
                wallpaper.stateLoaded = true
                wallpaper.ready()
            }
        }
        onExited: function() {
            if (!wallpaper.stateLoaded) {
                wallpaper.stateLoaded = true
                wallpaper.ready()
            }
        }
    }
    Process {
        id: applyWallpaper
        onExited: function(exitCode) {
            if (exitCode !== 0) {
                console.warn("Could not set wallpaper:", wallpaper.wallpapers[wallpaper.selectedIndex])
                wallpaper.confirming = false
                wallpaper.expandTimer.stop()
                return
            }
            wallpaper.currentPath = wallpaper.wallpapers[wallpaper.selectedIndex]
            wallpaper.applyFinished = true
            wallpaper.finishConfirmation()
        }
    }
    Timer {
        id: revealTimer
        interval: 55
        onTriggered: wallpaper.opening = false
    }
    Timer {
        id: expandTimer
        interval: 480
        onTriggered: {
            wallpaper.expandFinished = true
            wallpaper.finishConfirmation()
        }
    }
    Timer {
        id: cancelTimer
        interval: 480
        onTriggered: {
            wallpaper.active = false
            wallpaper.closing = false
        }
    }
    Component.onCompleted: {
        readCurrent.running = true
        scanWallpapers.running = true
    }

    Item {
        id: keyTarget
        anchors.fill: parent
        focus: wallpaper.active
        Keys.onPressed: function(event) {
            if (event.key === Qt.Key_Left) {
                wallpaper.move(-1)
                event.accepted = true
            } else if (event.key === Qt.Key_Right) {
                wallpaper.move(1)
                event.accepted = true
            } else if (event.key === Qt.Key_Enter || event.key === Qt.Key_Return) {
                wallpaper.choose(wallpaper.selectedIndex)
                event.accepted = true
            } else if (event.key === Qt.Key_Escape) {
                wallpaper.cancel()
                event.accepted = true
            }
        }
        MouseArea {
            anchors.fill: parent
            enabled: wallpaper.active && !wallpaper.confirming
            onClicked: wallpaper.cancel()
        }

        Repeater {
            model: wallpaper.wallpapers
            delegate: Item {
                required property string modelData
                required property int index
                readonly property int distance: index - wallpaper.selectedIndex
                readonly property bool selected: distance === 0
                readonly property bool expanded: !wallpaper.active || wallpaper.opening
                    || wallpaper.closing || wallpaper.confirming
                readonly property bool fullSize: expanded && selected
                readonly property bool near: Math.abs(distance) <= 1
                width: wallpaper.width
                height: wallpaper.height
                transformOrigin: Item.Center
                scale: fullSize ? 1 : wallpaper.cardScale
                x: fullSize ? 0 : distance * wallpaper.cardStep
                y: 0
                z: selected ? 2 : 1
                opacity: expanded ? (selected ? 1 : 0) : (near ? 1 : 0)
                visible: opacity > 0.01
                Behavior on x { NumberAnimation { duration: 460; easing.type: Easing.InOutCubic } }
                Behavior on scale { NumberAnimation { duration: 460; easing.type: Easing.InOutCubic } }
                Behavior on opacity { NumberAnimation { duration: 320; easing.type: Easing.InOutCubic } }

                Image {
                    anchors.fill: parent
                    source: (index === wallpaper.wallpapers.indexOf(wallpaper.currentPath)
                        || (wallpaper.active && Math.abs(index - wallpaper.selectedIndex) <= 2))
                        ? "file://" + modelData : ""
                    sourceSize.width: wallpaper.width
                    sourceSize.height: wallpaper.height
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    cache: true
                    smooth: true
                }
                MouseArea {
                    anchors.fill: parent
                    enabled: wallpaper.active && !wallpaper.confirming && !wallpaper.closing
                    onClicked: wallpaper.choose(index)
                }
            }
        }
    }
}
