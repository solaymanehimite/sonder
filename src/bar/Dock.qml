import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import Quickshell.Io
import QtQuick
import QtQuick.Controls

import qs.src.services

PanelWindow {
    id: dock

    required property var hostWindow
    property bool wallpaperActive: false

    // Match the notch's compact idle capsule so the dock sits naturally in
    // the bar instead of reading as a separate bottom panel.
    readonly property int cellSize: Math.round(27 * Config.uiScale)
    readonly property int iconSize: Math.round(19 * Config.uiScale)
    readonly property int horizontalInset: Math.round(8 * Config.uiScale)
    readonly property int verticalInset: Math.round(4 * Config.uiScale)
    readonly property int spacing: Math.round(8 * Config.uiScale)
    readonly property int maxWidth: Math.max(cellSize + 2 * horizontalInset,
        Math.min(640, (screen ? screen.width : 1920)
            - 2 * Config.barGap - 2 * horizontalInset))
    readonly property var desktopApps: DesktopEntries.applications.values || []
    property var apps: []
    property string appSignature: ""

    ListModel { id: dockModel }

    function modelIndex(key) {
        for (let i = 0; i < dockModel.count; i++) {
            if (dockModel.get(i).appKey === key)
                return i;
        }
        return -1;
    }

    function removeClosing(key) {
        const index = modelIndex(key);
        if (index >= 0 && dockModel.get(index).closing)
            dockModel.remove(index);
    }

    screen: hostWindow.screen
    visible: dockModel.count > 0
    color: "transparent"
    anchors {
        top: true
        left: true
    }
    margins {
        top: Config.barGap + Math.round((hostWindow.implicitHeight
            - implicitHeight) / 2)
        left: Config.barGap
    }
    // Never resize the Wayland window per animation frame. Only the dock
    // material and its input/blur regions follow the changing content width.
    implicitWidth: maxWidth
    implicitHeight: cellSize + 2 * verticalInset

    WlrLayershell.layer: wallpaperActive ? WlrLayer.Overlay : WlrLayer.Top
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    WlrLayershell.exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "quickshell-dock"
    BackgroundEffect.blurRegion: Region {
        item: dockSurface
        radius: Math.round(dockSurface.radius)
    }
    mask: Region { item: dockSurface }

    function appKey(appId) {
        return String(appId || "").toLowerCase().replace(/\.desktop$/, "");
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

        function add(appId, entry) {
            const key = appKey(appId);
            if (!key || seen.has(key))
                return;
            seen.add(key);
            const matches = windows.filter(win => appKey(win.app_id) === key);
            const focused = matches.find(win => win.is_focused);
            const active = focused || matches[0] || null;
            result.push({
                appKey: key,
                name: entry ? String(entry.name) : String(active?.title || appId),
                icon: entry ? Quickshell.iconPath(entry.icon, true)
                    : Quickshell.iconPath(appId, true),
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
        const signature = result.map(app => [app.appKey, app.name, app.icon,
            app.address, app.running, app.focused].join("|")).join(";");
        if (signature === appSignature)
            return;
        appSignature = signature;
        apps = result;

        const desired = new Set(result.map(app => app.appKey));
        for (let i = 0; i < dockModel.count; i++) {
            if (!desired.has(dockModel.get(i).appKey))
                dockModel.setProperty(i, "closing", true);
        }
        for (let i = 0; i < result.length; i++) {
            const app = result[i];
            let index = modelIndex(app.appKey);
            if (index < 0) {
                dockModel.insert(i, {
                    appKey: app.appKey,
                    label: app.name,
                    iconSource: String(app.icon || ""),
                    address: app.address,
                    running: app.running,
                    focused: app.focused,
                    closing: false
                });
                continue;
            }
            if (index !== i)
                dockModel.move(index, i, 1);
            for (const [role, value] of Object.entries({
                label: app.name,
                iconSource: String(app.icon || ""),
                address: app.address,
                running: app.running,
                focused: app.focused,
                closing: false
            })) {
                if (dockModel.get(i)[role] !== value)
                    dockModel.setProperty(i, role, value);
            }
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
    Connections {
        target: Config
        function onDockFavoritesChanged() { dock.refresh(); }
    }

    Rectangle {
        id: dockSurface
        anchors.left: parent.left
        width: Math.min(dock.maxWidth,
            dockRow.implicitWidth + 2 * dock.horizontalInset)
        height: parent.height
        radius: Math.round(17 * Config.uiScale)
        color: "transparent"
        gradient: Gradient {
            GradientStop {
                position: 0.0
                color: {
                    const c = Qt.lighter(Theme.notchGradientTop, 1.08);
                    return Qt.rgba(c.r, c.g, c.b, 0.78);
                }
            }
            GradientStop {
                position: 1.0
                color: {
                    const c = Theme.notchGradientBottom;
                    return Qt.rgba(c.r, c.g, c.b, 0.42);
                }
            }
        }
        clip: true

        // A darker lower lip keeps the dock visually integrated with the top bar.
        Rectangle {
            anchors.fill: parent
            radius: dockSurface.radius
            color: "transparent"
            border.width: 0
            gradient: Gradient {
                GradientStop { position: 0; color: "transparent" }
                GradientStop {
                    position: Math.min(0.25, 9 / dockSurface.height)
                    color: "transparent"
                }
                GradientStop {
                    position: Math.max(0.75, 1 - 9 / dockSurface.height)
                    color: "transparent"
                }
                GradientStop { position: 1; color: "#20000000" }
            }
        }

        Flickable {
            anchors.fill: parent
            anchors.leftMargin: dock.horizontalInset
            anchors.rightMargin: dock.horizontalInset
            anchors.topMargin: dock.verticalInset
            anchors.bottomMargin: dock.verticalInset
            clip: true
            contentWidth: dockRow.implicitWidth
            contentHeight: dock.cellSize
            boundsBehavior: Flickable.StopAtBounds
            interactive: contentWidth > width

            Row {
                id: dockRow
                spacing: dock.spacing
                height: dock.cellSize

                Repeater {
                    model: dockModel
                    delegate: Item {
                        id: dockItem
                        required property string appKey
                        required property string label
                        required property string iconSource
                        required property string address
                        required property bool running
                        required property bool focused
                        required property bool closing
                        property bool appeared: false
                        width: closing || !appeared ? 0 : dock.cellSize
                        height: dock.cellSize
                        opacity: closing || !appeared ? 0 : 1
                        scale: closing || !appeared ? 0.65 : 1

                        Component.onCompleted: Qt.callLater(function() {
                            dockItem.appeared = true;
                        })
                        Behavior on width {
                            NumberAnimation { duration: 200; easing.type: Easing.OutCubic }
                        }
                        Behavior on opacity {
                            NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
                        }
                        Behavior on scale {
                            NumberAnimation { duration: 190; easing.type: Easing.OutCubic }
                        }
                        Timer {
                            interval: 210
                            running: dockItem.closing
                            onTriggered: dock.removeClosing(dockItem.appKey)
                        }

                        Rectangle {
                            anchors.fill: parent
                            radius: Math.round(height / 3)
                            color: dockItem.closing ? "transparent"
                                : (dockMouse.containsMouse ? "#1c596574"
                                    : (dockItem.focused ? "#14596574" : "transparent"))
                        }

                        Image {
                            id: appIcon
                            width: dock.iconSize
                            height: width
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: (dock.cellSize - dock.iconSize) / 2
                            scale: dockMouse.containsMouse ? 1.16 : 1
                            source: dockItem.iconSource || Icon.getPath("window-generic")
                            sourceSize: Qt.size(64, 64)
                            fillMode: Image.PreserveAspectFit
                            asynchronous: true
                            smooth: true
                            Behavior on scale {
                                NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
                            }
                        }

                        MouseArea {
                            id: dockMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            Accessible.role: Accessible.Button
                            Accessible.name: dockItem.label
                            enabled: !dockItem.closing
                            onClicked: {
                                const app = dock.apps.find(item => item.appKey === dockItem.appKey);
                                if (app)
                                    dock.activate(app);
                            }
                        }
                        ToolTip.visible: dockMouse.containsMouse
                        ToolTip.delay: 600
                        ToolTip.text: dockItem.label
                    }
                }
            }
        }
    }
}
