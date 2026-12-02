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

    readonly property int cellSize: Math.round(40 * Config.uiScale)
    readonly property int iconSize: Math.round(27 * Config.uiScale)
    readonly property int inset: Math.round(6 * Config.uiScale)
    readonly property int spacingSize: Math.round(4 * Config.uiScale)
    readonly property int maxWidth: Math.max(cellSize + 2 * inset,
        Math.min(640, (screen ? screen.width : 1920) - 2 * Config.barGap - 16))
    readonly property var desktopApps: DesktopEntries.applications.values || []
    property var apps: []
    property string appSignature: ""

    ListModel { id: dockModel }

    Process {
        id: trashProcess
    }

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
    anchors.bottom: true
    margins.bottom: Config.barGap
    // Never resize the Wayland window per animation frame. Only the dock
    // material and its input/blur regions follow the changing content width.
    implicitWidth: maxWidth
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
        if (signature === appSignature)
            return;
        appSignature = signature;
        apps = result;

        const desired = new Set(result.map(app => app.key));
        for (let i = 0; i < dockModel.count; i++) {
            if (!desired.has(dockModel.get(i).appKey))
                dockModel.setProperty(i, "closing", true);
        }
        for (let i = 0; i < result.length; i++) {
            const app = result[i];
            let index = modelIndex(app.key);
            if (index < 0) {
                dockModel.insert(i, {
                    appKey: app.key,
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

    function trashDroppedUrls(urls) {
        const paths = [];
        for (let i = 0; i < urls.length; i++) {
            const url = String(urls[i]);
            if (!url.startsWith("file://"))
                continue;
            const path = decodeURIComponent(url.replace(/^file:\/\//, ""));
            if (path && paths.indexOf(path) === -1)
                paths.push(path);
        }
        if (paths.length === 0)
            return;
        trashProcess.command = ["gio", "trash"].concat(paths);
        trashProcess.running = true;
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
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(dock.maxWidth, dockRow.implicitWidth + 2 * dock.inset
            + dock.cellSize + dock.spacingSize)
        height: parent.height
        radius: Math.round(17 * Config.uiScale)
        color: "transparent"
        clip: true

        // Draw only the rounded upper rim and sides. The stroke fades as it
        // descends, leaving the lower edge visually open.
        Canvas {
            id: dockOutline
            anchors.fill: parent
            contextType: Canvas.Context2D
            antialiasing: true

            function redraw() { requestPaint(); }
            onWidthChanged: redraw()
            onHeightChanged: redraw()
            Component.onCompleted: redraw()

            onPaint: {
                const ctx = getContext("2d");
                const inset = 0.5;
                const radius = Math.min(dockSurface.radius, width / 2, height / 2);
                const bottom = height - 4;
                const fade = ctx.createLinearGradient(0, 0, 0, height);
                fade.addColorStop(0.0, "#28ffffff");
                fade.addColorStop(0.18, "#16ffffff");
                fade.addColorStop(0.62, "#05ffffff");
                fade.addColorStop(1.0, "transparent");

                ctx.clearRect(0, 0, width, height);
                // Keep the upper rim as one continuous path so the rounded
                // corners are not painted twice and made brighter.
                ctx.beginPath();
                ctx.moveTo(inset, bottom);
                ctx.lineTo(inset, radius);
                ctx.quadraticCurveTo(inset, inset, radius, inset);
                ctx.lineTo(width - radius, inset);
                ctx.quadraticCurveTo(width - inset, inset,
                    width - inset, radius);
                ctx.lineTo(width - inset, bottom);
                ctx.strokeStyle = fade;
                ctx.lineWidth = 1;
                ctx.lineCap = "round";
                ctx.lineJoin = "round";
                ctx.stroke();

                // A separate lower rim keeps the bottom edge softly framed.
                // Its side sections fade upward so they do not compete with
                // the brighter upper outline.
                const lowerTop = Math.max(height * 0.58, radius);
                const lowerFade = ctx.createLinearGradient(0, 0, 0, height);
                lowerFade.addColorStop(0.0, "transparent");
                lowerFade.addColorStop(0.58, "#01ffffff");
                lowerFade.addColorStop(0.86, "#04ffffff");
                lowerFade.addColorStop(1.0, "#0bffffff");

                ctx.beginPath();
                ctx.moveTo(inset, lowerTop);
                ctx.lineTo(inset, height - radius);
                ctx.quadraticCurveTo(inset, height - inset,
                    radius, height - inset);
                ctx.lineTo(width - radius, height - inset);
                ctx.quadraticCurveTo(width - inset, height - inset,
                    width - inset, height - radius);
                ctx.lineTo(width - inset, lowerTop);
                ctx.strokeStyle = lowerFade;
                ctx.stroke();
            }
        }

        DropArea {
            id: trashDrop
            x: dock.inset + dockRow.implicitWidth + dock.spacingSize
            anchors.verticalCenter: parent.verticalCenter
            width: dock.cellSize
            height: dock.cellSize
            z: 3

            onDropped: function(drop) {
                dock.trashDroppedUrls(drop.urls || []);
                if (drop.acceptProposedAction)
                    drop.acceptProposedAction();
            }
            Rectangle {
                anchors.fill: parent
                radius: Math.round(height / 3)
                color: "transparent"

                Image {
                    anchors.centerIn: parent
                    width: dock.iconSize
                    height: width
                    source: Icon.getPath("trash")
                    sourceSize: Qt.size(64, 64)
                    fillMode: Image.PreserveAspectFit
                    smooth: true
                }
            }
        }

        Flickable {
            anchors.fill: parent
            anchors.margins: dock.inset
            anchors.rightMargin: dock.cellSize + dock.spacingSize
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
                                const app = dock.apps.find(item => item.key === dockItem.appKey);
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
