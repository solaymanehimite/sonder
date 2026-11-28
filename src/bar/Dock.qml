import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import QtQuick
import QtQuick.Controls

import qs.src.services

PanelWindow {
    id: dock

    required property var hostWindow

    readonly property int cellSize: Math.round(40 * Config.uiScale)
    readonly property int iconSize: Math.round(27 * Config.uiScale)
    readonly property int inset: Math.round(6 * Config.uiScale)
    readonly property int spacingSize: Math.round(4 * Config.uiScale)
    readonly property int maxWidth: Math.max(cellSize + 2 * inset,
        (screen ? screen.width : 1920) - 2 * Config.barGap - 16)
    readonly property var desktopApps: DesktopEntries.applications.values || []
    property var apps: []
    property string appSignature: ""

    screen: hostWindow.screen
    visible: apps.length > 0
    color: "transparent"
    anchors.bottom: true
    margins.bottom: Config.barGap
    implicitWidth: Math.min(maxWidth, dockRow.implicitWidth + 2 * inset)
    implicitHeight: cellSize + 2 * inset

    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    WlrLayershell.exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "quickshell-dock"
    BackgroundEffect.blurRegion: Region {
        item: dockSurface
        radius: Math.round(dockSurface.radius)
    }
    mask: Region { item: dockSurface }

    function appKey(value) {
        return String(value || "").toLowerCase().replace(/\.desktop$/, "");
    }

    function refresh() {
        const available = desktopApps;
        const allWindows = Workspaces.windows;
        const monitor = screen ? screen.name : "";
        const workspaceIds = Workspaces.workspaces
            .filter(ws => !monitor || ws.output === monitor)
            .map(ws => ws.id);
        const windows = allWindows.filter(win => !monitor
            || workspaceIds.includes(win.workspace_id));
        const result = [];
        const seen = new Set();

        function add(id, entry) {
            const key = appKey(id);
            if (!key || seen.has(key))
                return;
            seen.add(key);
            const matches = windows.filter(win => appKey(win.app_id) === key);
            const focused = matches.find(win => win.is_focused);
            const active = focused || matches[0] || null;
            result.push({
                key: key,
                name: entry ? String(entry.name) : String(active?.title || id),
                icon: entry ? Quickshell.iconPath(entry.icon, true)
                    : Quickshell.iconPath(id, true),
                entry: entry,
                address: active ? active.id : "",
                running: matches.length > 0,
                focused: !!focused
            });
        }

        for (const id of Config.dockFavorites) {
            const entry = available.find(app => app && appKey(app.id) === appKey(id));
            if (entry && !entry.noDisplay)
                add(id, entry);
        }
        for (const win of windows) {
            const key = appKey(win.app_id);
            if (seen.has(key))
                continue;
            const entry = available.find(app => app && appKey(app.id) === key)
                || available.find(app => app && appKey(app.id).split(".").pop()
                    === key.replace(/\.bin$/, ""));
            add(win.app_id, entry || null);
        }

        // Workspaces refreshes often; only rebuild delegates when the visible
        // dock actually changes.
        const signature = result.map(app => [app.key, app.name, app.icon,
            app.address, app.running, app.focused].join("|")).join(";");
        if (signature !== appSignature) {
            appSignature = signature;
            apps = result;
        }
    }

    function activate(app) {
        if (app.address) {
            const address = app.address.startsWith("0x")
                ? app.address : "0x" + app.address;
            Hyprland.dispatch("hl.dsp.focus({ window = 'address:" + address + "' })");
        } else if (app.entry) {
            app.entry.execute();
        }
    }

    onDesktopAppsChanged: refresh()
    Component.onCompleted: refresh()
    Connections {
        target: Workspaces
        function onWindowsChanged() { dock.refresh(); }
    }

    Rectangle {
        id: dockSurface
        anchors.fill: parent
        radius: Math.round(17 * Config.uiScale)
        color: "transparent"
        clip: true

        Rectangle {
            anchors.fill: parent
            radius: dockSurface.radius
            color: "transparent"
            border.width: 1
            border.color: "#36ffffff"
            gradient: Gradient {
                GradientStop { position: 0; color: "#18ffffff" }
                GradientStop {
                    position: Math.min(0.25, 8 / dockSurface.height)
                    color: "transparent"
                }
                GradientStop {
                    position: Math.max(0.75, 1 - 8 / dockSurface.height)
                    color: "transparent"
                }
                GradientStop { position: 1; color: "#18000000" }
            }
        }

        Flickable {
            anchors.fill: parent
            anchors.margins: dock.inset
            clip: true
            contentWidth: dockRow.implicitWidth
            contentHeight: dock.cellSize
            boundsBehavior: Flickable.StopAtBounds
            interactive: contentWidth > width

            Row {
                id: dockRow
                spacing: dock.spacingSize
                height: dock.cellSize

                Repeater {
                    model: dock.apps
                    delegate: Item {
                        id: dockItem
                        required property var modelData
                        width: dock.cellSize
                        height: dock.cellSize

                        Rectangle {
                            anchors.fill: parent
                            radius: Math.round(height / 3)
                            color: dockMouse.containsMouse ? "#1c596574"
                                : (modelData.focused ? "#14596574" : "transparent")
                        }

                        Image {
                            id: appIcon
                            width: dock.iconSize
                            height: width
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: dockMouse.containsMouse ? Math.round(3 * Config.uiScale)
                                : Math.round(5 * Config.uiScale)
                            source: modelData.icon || Icon.getPath("window-generic")
                            sourceSize: Qt.size(64, 64)
                            fillMode: Image.PreserveAspectFit
                            asynchronous: true
                            smooth: true
                            Behavior on y {
                                NumberAnimation { duration: 130; easing.type: Easing.OutCubic }
                            }
                        }

                        Rectangle {
                            visible: !!modelData.running
                            width: Math.round(3 * Config.uiScale)
                            height: width
                            radius: width / 2
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: 3
                            color: modelData.focused ? "#232a33" : "#6a737e"
                        }

                        MouseArea {
                            id: dockMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            Accessible.role: Accessible.Button
                            Accessible.name: modelData.name
                            onClicked: dock.activate(modelData)
                        }
                        ToolTip.visible: dockMouse.containsMouse
                        ToolTip.delay: 600
                        ToolTip.text: modelData.name
                    }
                }
            }
        }
    }
}
