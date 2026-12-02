import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import Quickshell.Wayland

import qs.src.bar.notch_modes
import qs.src.bar.notch_widgets
import qs.src.services

// One top surface hosts transient OSDs and several focused menu modes.
PanelWindow {
    id: notch

    component NotchOsd: Item {
        required property string mode
        readonly property bool active: notch.osdMode === mode
            && !notch.menuOpen && !notch.osdClosing

        anchors {
            top: parent.top
            left: parent.left
            right: parent.right
            leftMargin: notch.osdContentInset
            rightMargin: notch.osdContentInset
        }
        height: notch.osdHeight
        visible: active || opacity > 0
        opacity: active ? 1 : 0
        Behavior on opacity {
            SpringAnimation {
                spring: 11
                damping: 0.75
                mass: 1.6
                epsilon: 0.01
            }
        }

        OsdModal {
            anchors.fill: parent
            iconSource: mode === "brightness" ? Icon.getPath("sun") : notch.volumeIcon
            title: mode === "brightness" ? "Brightness" : (Audio.muted ? "Muted" : "Volume")
            value: mode === "brightness" ? notch.brightnessFrac : notch.volumeFrac
            muted: mode === "volume" && Audio.muted
        }
    }

    screen: bar.screen
    visible: true
    color: "transparent"

    // Keep the window geometry still throughout both menu modes and their
    // transitions. The blur region also stays active for the idle notch.
    anchors.top: true
    implicitWidth: Math.ceil(640 * Config.uiScale + 36)
    implicitHeight: Math.ceil(notch.centeredTopPadding
        + Math.max(392, Math.round(250 * Config.uiScale)) + 16)

    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: menuOpen ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    WlrLayershell.exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "quickshell-notch-launcher"
    BackgroundEffect.blurRegion: Region {
        item: surface
        radius: Math.round(surface.radius)
    }
    mask: Region { item: surface }

    // Outside-click dismissal uses an unblurred layer below the notch.
    PanelWindow {
        screen: notch.screen
        visible: notch.menuOpen
        color: "transparent"
        anchors { top: true; bottom: true; left: true; right: true }
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        WlrLayershell.exclusionMode: ExclusionMode.Ignore
        WlrLayershell.namespace: "quickshell-notch-dismiss"
        MouseArea {
            anchors.fill: parent
            onClicked: notch.toggleMenu()
        }
    }

    property string searchQuery: ""
    property string launcherMode: "apps"
    property var selectedAppEntry: null
    property string previousAppQuery: ""
    property int previousAppIndex: 0
    property int actionsMenuHeight: 0
    readonly property bool appActionsMode: launcherMode === "appActions"
    property int selectedIndex: 0
    property int wallpaperIndex: 0
    property bool modeTransitioning: false
    property var wifiNetworks: []
    property string pendingWifiSsid: ""
    property string wifiPassword: ""
    property string wifiError: ""
    property bool wifiTryingSaved: false
    readonly property var wifiFilteredNetworks: {
        const query = searchQuery.trim().toLowerCase();
        return wifiNetworks.filter(network => !query
            || network.ssid.toLowerCase().includes(query));
    }
    readonly property bool wifiMode: launcherMode === "wifi"
    property bool wifiPasswordMode: false
    readonly property int menuWidth: Math.round(
        (launcherMode === "wallpapers" ? 640 : 320) * Config.uiScale)
    readonly property bool actionSearch: notch.searchQuery.startsWith(">")
    readonly property bool calculatorActive: !appActionsMode && Calculator.active
        && Calculator.query === notch.searchQuery.trim()
    readonly property var launcherEntries: {
        const query = notch.searchQuery.trim().toLowerCase();
        if (notch.appActionsMode) {
            if (!notch.selectedAppEntry)
                return [];
            const actions = [{
                name: "Launch app",
                isAppLaunchAction: true
            }, {
                name: Config.isDockFavorite(notch.selectedAppEntry.id)
                    ? "Unpin from dock" : "Pin to dock",
                isAppPinAction: true
            }];
            return actions.filter(action => !query
                || action.name.toLowerCase().includes(query));
        }
        if (notch.calculatorActive) {
            return [{
                name: Calculator.evaluating ? ". . ."
                    : (Calculator.result || Calculator.error || "No result"),
                isCalculatorResult: true
            }];
        }
        if (notch.wifiMode) {
            return notch.wifiFilteredNetworks.map(network => ({
                name: network.ssid,
                ssid: network.ssid,
                security: network.security,
                signal: network.signal,
                connected: network.connected,
                isWifiNetwork: true
            }));
        }
        if (query.startsWith(">")) {
            const actionQuery = query.slice(1).trim();
            const actions = [{
                name: "Wallpapers",
                isWallpaperAction: true
            }, {
                name: "Wi-Fi",
                isWifiAction: true
            }, {
                name: Theme.dark ? "Use light theme" : "Use dark theme",
                isThemeAction: true
            }];
            return actions.filter(action => !actionQuery
                || action.name.toLowerCase().includes(actionQuery));
        }

        const entries = DesktopEntries.applications.values || [];
        const apps = entries.filter(entry => entry && !entry.noDisplay
                && (!query || String(entry.name).toLowerCase().includes(query)));
        const action = {
            name: "Actions",
            isActionPrefix: true
        };
        if (!query || action.name.toLowerCase().includes(query))
            apps.push(action);
        return apps.sort((a, b) => String(a.name).localeCompare(String(b.name)));
    }
    readonly property int osdHeight: Math.round(34 * Config.uiScale)
    readonly property int idleHeight: osdHeight
    readonly property int osdContentInset: 14
    // All states share the mini notch's centered vertical position. Larger
    // menus keep that same top edge instead of shifting between states.
    readonly property int floatingTopPadding: bar.barGap
    readonly property int centeredTopPadding: floatingTopPadding
        + (bar.reservedHeight - osdHeight) / 2
    readonly property int osdCornerRadius: 999
    readonly property int menuCornerRadius: launcherMode === "wallpapers"
        ? 34 : 24
    property real animatedMenuRadius: menuCornerRadius
    Behavior on animatedMenuRadius {
        NumberAnimation { duration: 300; easing.type: Easing.OutCubic }
    }
    // Launcher rows and insets have fixed pixel heights. Scaling the entire
    // menu after calculating them accumulated spare space as result counts
    // grew; only the wallpaper panel uses the global UI scale here.
    readonly property int menuHeight: launcherMode === "wallpapers"
        ? Math.round(250 * Config.uiScale)
        : appActionsMode ? actionsMenuHeight
        : Math.max(launcherMode === "apps" ? 140 : 104, Math.min(392,
            68 + Math.max(1, launcherEntries.length) * 36))
    property string osdMode: ""
    property bool displaying: false
    property bool osdClosing: false
    property bool menuOpen: false
    property bool menuOpening: false
    property bool menuClosing: false
    readonly property bool menuMaterialActive: menuOpen || menuOpening || menuClosing
    property bool morphingFromOsd: false
    property bool osdTransitioning: false
    readonly property bool osdState: displaying || osdActive || osdClosing
    readonly property bool osdLayoutState: osdActive && !osdClosing
    readonly property bool menuState: menuOpen || menuOpening || menuClosing

    onMenuOpenChanged: {
        if (menuOpen) {
            selectedIndex = 0;
            Qt.callLater(function() { searchInput.forceActiveFocus(); });
        }
    }

    function launcherIcon(entry) {
        if (entry.isAppLaunchAction)
            return Quickshell.iconPath(notch.selectedAppEntry.icon, true)
                || Icon.getPath("window-generic");
        if (entry.isAppPinAction)
            return Icon.getPath("pin");
        if (entry.isCalculatorResult)
            return Icon.getPath("calculator");
        if (entry.isWallpaperAction)
            return Icon.getPath("wallpaper");
        if (entry.isThemeAction)
            return Icon.getPath("theme");
        if (entry.isWifiAction || entry.isWifiNetwork)
            return Icon.getPath("wifi/full");
        if (entry.isActionPrefix)
            return Icon.getPath("actions");
        return Quickshell.iconPath(entry.icon, true);
    }

    function activateLauncherEntry(entry) {
        if (!entry)
            return;
        if (entry.isAppLaunchAction) {
            notch.selectedAppEntry.execute();
            notch.toggleMenu();
            return;
        }
        if (entry.isAppPinAction) {
            Config.toggleDockFavorite(String(notch.selectedAppEntry.id));
            return;
        }
        if (entry.isCalculatorResult) {
            if (Calculator.result) {
                Calculator.copy();
                notch.toggleMenu();
            }
            return;
        }
        if (entry.isThemeAction) {
            Theme.toggle();
            notch.toggleMenu();
        } else if (entry.isActionPrefix)
            notch.openActionSearch();
        else if (entry.isWallpaperAction)
            notch.openWallpaperMode();
        else if (entry.isWifiAction)
            notch.openWifiMode();
        else if (entry.isWifiNetwork)
            notch.connectWifi(entry);
        else {
            entry.execute();
            notch.toggleMenu();
        }
    }

    property bool transitioning: false
    readonly property bool osdActive: osdMode !== ""
    property bool ready: false
    property bool suppressExternalOsd: false
    Component.onCompleted: refreshWallpapers()

    function toggleMenu() {
        if (notch.menuOpen || notch.menuOpening) {
            // Keep the popup visible before changing the open state. This
            // prevents a one-frame visible=false gap during the close.
            notch.morphingFromOsd = false;
            notch.osdTransitioning = false;
            notch.menuClosing = true;
            notch.menuOpening = false;
            notch.wifiPasswordMode = false;
            notch.menuOpen = false;
            notch.transitioning = true;
            menuAnimationTimer.restart();
            return;
        }

        hideTimer.stop();
        exitTimer.stop();
        notch.morphingFromOsd = notch.osdActive || notch.osdClosing
            || notch.displaying;
        notch.osdTransitioning = notch.morphingFromOsd;
        if (!notch.morphingFromOsd)
            notch.osdMode = "";
        notch.displaying = false;
        notch.searchQuery = "";
        notch.wifiPasswordMode = false;
        notch.wifiPassword = "";
        notch.launcherMode = "apps";
        notch.modeTransitioning = false;
        notch.menuClosing = false;
        notch.menuOpening = true;
        notch.transitioning = true;
        notch.menuOpen = true;
        menuAnimationTimer.restart();
    }

    IpcHandler {
        target: "notch"

        function toggleMenu(): void {
            notch.toggleMenu();
        }

        function toggleTheme(): void {
            Theme.toggle();
        }
    }

    // Avoid starting the `qs` CLI for every keypress. The listener writes to
    // this long-lived FIFO and forwards the event directly here.
    Process {
        id: toggleListener
        command: ["python3", Quickshell.shellDir + "/scripts/notch-toggle-listener.py"]
        running: true
        stdout: SplitParser {
            onRead: notch.toggleMenu()
        }
        onExited: restartToggle.start()
    }

    Timer {
        id: restartToggle
        interval: 1000
        onTriggered: toggleListener.running = true
    }

    property var wallpapers: []

    function refreshWallpapers() {
        wallpaperScan.running = true;
    }

    function openWallpaperMode() {
        if (wallpapers.length === 0)
            refreshWallpapers();
        modeTransitioning = true;
        launcherMode = "wallpapers";
        wallpaperIndex = Math.max(0, Math.min(wallpaperIndex, wallpapers.length - 1));
        modeAnimationTimer.restart();
        Qt.callLater(function() {
            wallpaperPanel.forceActiveFocus();
            wallpaperView.currentIndex = notch.wallpaperIndex;
        });
    }

    function closeWallpaperMode() {
        modeTransitioning = true;
        launcherMode = "apps";
        searchQuery = "";
        modeAnimationTimer.restart();
        Qt.callLater(function() { searchInput.forceActiveFocus(); });
    }

    function openWifiMode() {
        modeTransitioning = true;
        launcherMode = "wifi";
        wifiPasswordMode = false;
        wifiPassword = "";
        searchQuery = "";
        selectedIndex = 0;
        wifiError = "";
        wifiScan.running = true;
        modeAnimationTimer.restart();
        Qt.callLater(function() { searchInput.forceActiveFocus(); });
    }

    function closeWifiMode() {
        modeTransitioning = true;
        launcherMode = "apps";
        wifiPasswordMode = false;
        wifiPassword = "";
        wifiError = "";
        modeAnimationTimer.restart();
        Qt.callLater(function() { searchInput.forceActiveFocus(); });
    }

    function connectWifi(network) {
        if (!network)
            return;
        pendingWifiSsid = network.ssid;
        wifiError = "";
        wifiTryingSaved = network.security !== "" && network.security !== "--";
        wifiConnect.command = wifiTryingSaved
            ? ["nmcli", "connection", "up", "id", network.ssid]
            : ["nmcli", "device", "wifi", "connect", network.ssid];
        wifiConnect.running = true;
    }

    function submitWifiPassword() {
        if (!wifiPassword)
            return;
        wifiConnect.command = ["nmcli", "device", "wifi", "connect",
            pendingWifiSsid, "password", wifiPassword];
        wifiConnect.running = true;
    }

    function openAppActions(entry) {
        if (launcherMode !== "apps" || !entry || entry.isActionPrefix
                || typeof entry.execute !== "function")
            return;
        actionsMenuHeight = menuHeight;
        previousAppQuery = searchQuery;
        previousAppIndex = selectedIndex;
        selectedAppEntry = entry;
        launcherMode = "appActions";
        searchQuery = "";
        selectedIndex = 0;
        Qt.callLater(function() { searchInput.forceActiveFocus(); });
    }

    function closeAppActions() {
        searchQuery = previousAppQuery;
        launcherMode = "apps";
        Qt.callLater(function() {
            selectedIndex = Math.min(previousAppIndex, launcherEntries.length - 1);
            searchInput.forceActiveFocus();
        });
    }

    function openAppSearch() {
        launcherMode = "apps";
        searchInput.text = "";
        searchInput.forceActiveFocus();
        selectedIndex = 0;
    }

    function openActionSearch() {
        searchInput.text = ">";
        searchInput.forceActiveFocus();
        selectedIndex = 0;
    }

    function wallpaperAt(offset) {
        if (wallpapers.length === 0)
            return "";
        return wallpapers[(wallpaperIndex + offset + wallpapers.length) % wallpapers.length];
    }

    function applyWallpaper() {
        if (wallpaperIndex < 0 || wallpaperIndex >= wallpapers.length)
            return;
        wallpaperApply.exec([
            Quickshell.shellDir + "/scripts/apply-wallpaper.sh",
            wallpapers[wallpaperIndex]
        ]);
    }

    Process {
        id: wifiScan
        command: ["nmcli", "-t", "--escape", "no",
            "-f", "SSID,SECURITY,SIGNAL,IN-USE", "device", "wifi", "list"]
        stdout: StdioCollector {
            id: wifiOutput
            onStreamFinished: {
                const found = {};
                const lines = wifiOutput.text.trim().split("\n");
                for (const line of lines) {
                    const parts = line.split(":");
                    if (parts.length < 4)
                        continue;
                    const connected = parts.pop().trim() === "*";
                    const signal = Number(parts.pop()) || 0;
                    const security = parts.pop();
                    const ssid = parts.join(":");
                    if (!ssid)
                        continue;
                    if (!found[ssid] || signal > found[ssid].signal)
                        found[ssid] = {
                            ssid: ssid,
                            security: security,
                            signal: signal,
                            connected: connected
                        };
                }
                wifiNetworks = Object.values(found).sort((a, b) =>
                    b.signal - a.signal || a.ssid.localeCompare(b.ssid));
            }
        }
        onExited: function(exitCode) {
            if (exitCode !== 0 && wifiNetworks.length === 0)
                wifiError = "Unable to scan for networks";
        }
    }

    Process {
        id: wifiConnect
        stdout: StdioCollector { id: wifiConnectOutput }
        stderr: StdioCollector { id: wifiConnectError }
        onExited: function(exitCode) {
            if (exitCode === 0) {
                wifiPassword = "";
                wifiPasswordMode = false;
                notch.toggleMenu();
                return;
            }
            if (wifiTryingSaved) {
                wifiTryingSaved = false;
                wifiPasswordMode = true;
                wifiPassword = "";
                searchQuery = "";
                Qt.callLater(function() { searchInput.forceActiveFocus(); });
            } else {
                wifiError = "Could not connect to " + pendingWifiSsid;
            }
        }
    }

    Process {
        id: wallpaperScan
        command: ["find", Config.wallpaperDirectory, "-type", "f"]
        stdout: StdioCollector {
            id: wallpaperOutput
            onStreamFinished: {
                const values = wallpaperOutput.text.trim().split("\n").filter(path =>
                    /\.(png|jpe?g|webp|gif|bmp|avif)$/i.test(path));
                values.sort();
                notch.wallpapers = values;
                notch.wallpaperIndex = Math.max(0,
                    Math.min(notch.wallpaperIndex, values.length - 1));
            }
        }
    }

    Process {
        id: wallpaperApply
    }

    Timer {
        id: modeAnimationTimer
        interval: 340
        onTriggered: notch.modeTransitioning = false
    }

    property string volumeIcon: {
        if (Audio.muted)
            return Icon.getPath("volume/volume_muted_red");
        if (Audio.volume < 0.33)
            return Icon.getPath("volume/volume_low");
        if (Audio.volume < 0.66)
            return Icon.getPath("volume/volume_medium");
        return Icon.getPath("volume/volume_high");
    }
    property real volumeFrac: Audio.volume ?? 0
    property real brightnessFrac: Math.max(0, Math.min(1, Brightness.brightness || 0))

    function show(mode) {
        if (!notch.ready || notch.suppressExternalOsd
                || notch.menuOpen || notch.menuOpening || notch.menuClosing)
            return;

        const alreadyVisible = notch.displaying && notch.osdActive && !notch.osdClosing;
        notch.osdMode = mode;
        notch.displaying = true;
        notch.osdClosing = false;
        notch.menuClosing = false;
        exitTimer.stop();
        hideTimer.restart();

        // Value updates refresh the existing OSD; they must not replay its
        // entrance animation every time volume or brightness changes.
        if (alreadyVisible)
            return;

    }

    Timer {
        id: readyTimer
        interval: 600
        running: true
        onTriggered: notch.ready = true
    }

    Timer {
        id: hideTimer
        interval: 900
        onTriggered: {
            // Keep the pill's height fixed while the content fades. The
            // width-only morph happens when the idle clock returns.
            notch.osdClosing = true;
            exitTimer.start();
        }
    }

    Timer {
        id: menuAnimationTimer
        interval: 340
        onTriggered: {
            notch.menuOpening = false;
            notch.menuClosing = false;
            notch.transitioning = false;
            if (notch.menuOpen && notch.osdTransitioning) {
                notch.osdTransitioning = false;
                notch.osdMode = "";
                notch.osdClosing = false;
            }
        }
    }

    Timer {
        id: exitTimer
        interval: 220
        onTriggered: {
            notch.displaying = false;
            notch.osdClosing = false;
            notch.osdMode = "";
            notch.transitioning = false;
        }
    }

    Connections {
        target: Audio
        function onVolumeChanged() { notch.show("volume"); }
        function onMutedChanged() { notch.show("volume"); }
    }

    Connections {
        target: Brightness
        function onBrightnessChanged() { notch.show("brightness"); }
    }

    Rectangle {
        id: surface
        anchors.horizontalCenter: parent.horizontalCenter
        // Keep the top edge fixed while the notch changes state. The shared
        // position centers the mini states in the reserved top zone.
        y: notch.centeredTopPadding
        Behavior on y {
            SpringAnimation {
                spring: 9
                damping: 0.75
                mass: 1.6
                epsilon: 0.01
            }
        }
        width: notch.menuOpen || notch.menuOpening
            ? notch.menuWidth
            : (notch.osdLayoutState ? 280 : Math.max(132,
                Math.round(idleClock.implicitWidth + 32)))
        Behavior on width {
            NumberAnimation { duration: 300; easing.type: Easing.OutCubic }
        }
        height: notch.menuOpen || notch.menuOpening
            ? notch.menuHeight
            : (notch.osdState ? notch.osdHeight : notch.idleHeight)
        radius: notch.menuOpen || notch.menuClosing
            ? Math.min(height / 2, notch.animatedMenuRadius)
            : Math.min(height / 2, notch.osdCornerRadius)
        color: "transparent"
        border.width: 0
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
                    return Qt.rgba(c.r, c.g, c.b, 0.78);
                }
            }
        }

        clip: true
        opacity: 1

        // A shallow highlight and a darker lower lip give the blurred tint
        // some depth without sampling the screen or affecting menu content.
        Rectangle {
            anchors.fill: parent
            radius: surface.radius
            color: "transparent"
            border.width: 1
            border.color: "#10ffffff"
            gradient: Gradient {
                GradientStop { position: 0; color: "#0cffffff" }
                GradientStop {
                    position: Math.min(0.25, 9 / surface.height)
                    color: "transparent"
                }
                GradientStop {
                    position: Math.max(0.75, 1 - 9 / surface.height)
                    color: "transparent"
                }
                GradientStop { position: 1; color: "#20000000" }
            }
        }

        Behavior on height {
            NumberAnimation { duration: 300; easing.type: Easing.OutCubic }
        }

        Column {
            id: launcher
            readonly property bool active: notch.menuOpen
                && (notch.launcherMode === "apps" || notch.appActionsMode
                    || notch.wifiMode)
            visible: active || opacity > 0
            enabled: active
            opacity: active ? 1 : 0
            scale: active ? 1 : 0.7
            Behavior on opacity {
                SpringAnimation {
                    spring: 11
                    damping: 0.75
                    mass: 1.6
                    epsilon: 0.01
                }
            }
            Behavior on scale {
                SpringAnimation {
                    spring: 14
                    damping: 0.72
                    mass: 1.4
                    epsilon: 0.01
                }
            }
            anchors {
                top: parent.top
                bottom: parent.bottom
                left: parent.left
                right: parent.right
                leftMargin: 12
                rightMargin: 12
                topMargin: 14
            }
            spacing: Config.space8

            TextInput {
                id: searchInput
                width: parent.width
                height: 34
                leftPadding: 12
                rightPadding: 12
                text: notch.wifiPasswordMode ? notch.wifiPassword : notch.searchQuery
                color: Theme.textPrimary
                echoMode: notch.wifiPasswordMode ? TextInput.Password : TextInput.Normal
                selectionColor: Theme.selection
                clip: true
                focus: launcher.active
                font.family: Config.fontFamily
                font.pixelSize: Math.round(17 * Config.uiScale)
                font.weight: 550
                verticalAlignment: Text.AlignVCenter
                onTextChanged: {
                    if (notch.wifiPasswordMode)
                        notch.wifiPassword = text;
                    else {
                        notch.searchQuery = text;
                        notch.selectedIndex = 0;
                        if (notch.launcherMode === "apps")
                            Calculator.evaluate(text);
                    }
                }
                Keys.onPressed: function(event) {
                    if (event.key === Qt.Key_B && (event.modifiers & Qt.ControlModifier)) {
                        if (notch.appActionsMode)
                            notch.closeAppActions();
                        else
                            notch.openAppActions(notch.launcherEntries[notch.selectedIndex]);
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                        if (notch.wifiPasswordMode)
                            notch.submitWifiPassword();
                        else if (notch.launcherEntries.length > 0)
                            notch.activateLauncherEntry(
                                notch.launcherEntries[notch.selectedIndex]);
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Down) {
                        notch.selectedIndex = Math.min(
                            notch.launcherEntries.length - 1,
                            notch.selectedIndex + 1);
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Up) {
                        notch.selectedIndex = Math.max(0, notch.selectedIndex - 1);
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Escape) {
                        if (notch.wifiPasswordMode) {
                            notch.wifiPasswordMode = false;
                            notch.wifiPassword = "";
                            searchInput.clear();
                        } else if (notch.appActionsMode) {
                            notch.closeAppActions();
                        } else {
                            notch.toggleMenu();
                        }
                        event.accepted = true;
                    }
                }

                Text {
                    anchors.left: parent.left
                    anchors.leftMargin: 12
                    anchors.verticalCenter: parent.verticalCenter
                    text: notch.wifiPasswordMode
                        ? "Password for " + notch.pendingWifiSsid
                        : notch.appActionsMode
                            ? "Actions for " + notch.selectedAppEntry.name
                            : (notch.wifiMode ? "Search Wi-Fi networks"
                                : "Search applications")
                    color: Theme.textQuiet
                    visible: !searchInput.text
                    font: searchInput.font
                }
            }

            Item {
                width: launcher.width
                height: Math.max(0, launcher.height - searchInput.height - launcher.spacing)

                ListView {
                    id: appListView
                    anchors.fill: parent
                    clip: true
                    model: ScriptModel {
                        values: notch.launcherEntries
                        onValuesChanged: if (!notch.appActionsMode) notch.selectedIndex = 0
                    }
                    currentIndex: notch.selectedIndex
                    cacheBuffer: 72
                    boundsBehavior: Flickable.StopAtBounds
                    // Preserve the same 12px inset after the final row both
                    // in short lists and when the list becomes scrollable.
                    footer: Item {
                        width: appListView.width
                        height: 12
                    }

                    delegate: Rectangle {
                        required property var modelData
                        required property int index
                        width: appListView.width
                        height: 36
                            // Keep the highlight concentric with the inset menu edge.
                            radius: Math.min(height / 2, notch.menuCornerRadius - 12)
                            color: index === notch.selectedIndex || activeFocus
                                ? Theme.barHover
                                : (launcherMouse.containsMouse ? Theme.barHover : "transparent")

                    Row {
                        anchors.fill: parent
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        spacing: Config.space10

                        Text {
                            visible: !!modelData.isCalculatorResult
                            width: visible ? 20 : 0
                            height: parent.height
                            text: "="
                            color: Theme.textPrimary
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                            font.family: Config.fontFamily
                            font.pixelSize: Math.round(17 * Config.uiScale)
                            font.weight: 650
                        }

                        Image {
                            visible: !modelData.isCalculatorResult
                            anchors.verticalCenter: parent.verticalCenter
                            width: visible ? 20 : 0
                            height: 20
                            source: notch.launcherIcon(modelData)
                            fillMode: Image.PreserveAspectFit
                            asynchronous: true
                            smooth: true
                        }

                        Text {
                            visible: !!modelData.isCalculatorResult && Calculator.evaluating
                            width: visible ? 28 : 0
                            height: parent.height
                            text: ". . ."
                            color: Theme.textPrimary
                            verticalAlignment: Text.AlignVCenter
                            font.family: Config.fontFamily
                            font.pixelSize: Math.round(15 * Config.uiScale)
                            font.weight: 650
                        }

                        Text {
                            id: entryLabel
                            visible: !modelData.isCalculatorResult || !Calculator.evaluating
                            anchors.verticalCenter: parent.verticalCenter
                            width: modelData.isActionPrefix ? implicitWidth
                                : parent.width - (modelData.isCalculatorResult
                                    && Calculator.evaluating ? 68 : 30)
                                    - (modelData.isWifiNetwork
                                        && modelData.connected ? 30 : 0)
                            text: String(modelData.name || modelData.id)
                            color: Theme.textPrimary
                            elide: Text.ElideRight
                            font.family: Config.fontFamily
                            font.pixelSize: Math.round(15 * Config.uiScale)
                            font.weight: 550
                        }

                        Text {
                            visible: !!modelData.isWifiNetwork && !!modelData.connected
                            width: visible ? 20 : 0
                            height: parent.height
                            text: "✓"
                            color: Theme.accent
                            horizontalAlignment: Text.AlignRight
                            verticalAlignment: Text.AlignVCenter
                            font.family: Config.fontFamily
                            font.pixelSize: Math.round(15 * Config.uiScale)
                            font.weight: 650
                        }

                        Text {
                            visible: !!modelData.description
                            anchors.verticalCenter: parent.verticalCenter
                            text: String(modelData.description || "")
                            color: Theme.textQuiet
                            elide: Text.ElideRight
                            font.family: Config.fontFamily
                            font.pixelSize: Math.round(13 * Config.uiScale)
                        }

                    }

                            Keys.onPressed: function(event) {
                                if (event.key === Qt.Key_B
                                        && (event.modifiers & Qt.ControlModifier)) {
                                    if (notch.appActionsMode)
                                        notch.closeAppActions();
                                    else
                                        notch.openAppActions(modelData);
                                    event.accepted = true;
                                } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                    notch.activateLauncherEntry(modelData);
                                    event.accepted = true;
                                } else if (event.key === Qt.Key_Down) {
                                    notch.selectedIndex = Math.min(
                                        notch.launcherEntries.length - 1,
                                        notch.selectedIndex + 1);
                                    event.accepted = true;
                                } else if (event.key === Qt.Key_Up) {
                                    notch.selectedIndex = Math.max(0, notch.selectedIndex - 1);
                                    event.accepted = true;
                                } else if (event.key === Qt.Key_Escape) {
                                    if (notch.appActionsMode)
                                        notch.closeAppActions();
                                    else
                                        notch.toggleMenu();
                                    event.accepted = true;
                                }
                            }

                            MouseArea {
                                id: launcherMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: notch.activateLauncherEntry(modelData)
                            }
                    }
                }

            }
        }

        Item {
            id: wifiPanel
            anchors {
                top: parent.top
                bottom: parent.bottom
                left: parent.left
                right: parent.right
                leftMargin: 12
                rightMargin: 12
                topMargin: 14
            }
            readonly property bool active: false
            visible: false
            enabled: active
            focus: active
            opacity: active ? 1 : 0
            scale: active ? 1 : 0.7
            Behavior on opacity {
                NumberAnimation { duration: 300; easing.type: Easing.OutCubic }
            }
            Behavior on scale {
                NumberAnimation { duration: 300; easing.type: Easing.OutCubic }
            }

            TextInput {
                id: wifiSearchInput
                width: parent.width
                height: 34
                leftPadding: 12
                rightPadding: 12
                text: notch.searchQuery
                color: Theme.textPrimary
                selectionColor: Theme.selection
                clip: true
                focus: wifiPanel.active
                font.family: Config.fontFamily
                font.pixelSize: Math.round(17 * Config.uiScale)
                font.weight: 550
                verticalAlignment: Text.AlignVCenter
                onTextChanged: {
                    notch.searchQuery = text;
                    notch.selectedIndex = 0;
                }
                Keys.onPressed: function(event) {
                    if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                        if (notch.wifiFilteredNetworks.length > 0)
                            notch.connectWifi(notch.wifiFilteredNetworks[
                                notch.selectedIndex]);
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Down) {
                        wifiPanel.forceActiveFocus();
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Escape) {
                        notch.closeWifiMode();
                        event.accepted = true;
                    }
                }

                Text {
                    anchors.left: parent.left
                    anchors.leftMargin: 12
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Search Wi-Fi networks"
                    color: Theme.textQuiet
                    visible: !wifiSearchInput.text
                    font: wifiSearchInput.font
                }
            }

            ListView {
                id: wifiListView
                anchors.top: parent.top
                anchors.topMargin: wifiSearchInput.height + Config.space8
                anchors.bottom: parent.bottom
                anchors.left: parent.left
                anchors.right: parent.right
                clip: true
                model: notch.wifiFilteredNetworks
                currentIndex: notch.selectedIndex
                boundsBehavior: Flickable.StopAtBounds
                delegate: Rectangle {
                    required property var modelData
                    required property int index
                    width: wifiListView.width
                    height: 36
                    radius: Math.min(height / 2, notch.menuCornerRadius - 12)
                    color: index === notch.selectedIndex || wifiMouse.containsMouse
                        ? Theme.barHover : "transparent"

                    Row {
                        anchors.fill: parent
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        spacing: Config.space10

                        Image {
                            width: 20
                            height: 20
                            anchors.verticalCenter: parent.verticalCenter
                            source: Icon.getPath("wifi/full")
                            fillMode: Image.PreserveAspectFit
                            smooth: true
                            opacity: modelData.connected ? 1 : 0.7
                        }

                        Text {
                            width: parent.width - 72
                            height: parent.height
                            text: modelData.ssid
                            color: Theme.textPrimary
                            elide: Text.ElideRight
                            verticalAlignment: Text.AlignVCenter
                            font.family: Config.fontFamily
                            font.pixelSize: Math.round(15 * Config.uiScale)
                            font.weight: 550
                        }

                        Text {
                            width: 28
                            height: parent.height
                            text: modelData.connected ? "✓" : modelData.signal + "%"
                            color: modelData.connected ? Theme.accent : Theme.textMuted
                            horizontalAlignment: Text.AlignRight
                            verticalAlignment: Text.AlignVCenter
                            font.family: Config.fontFamily
                            font.pixelSize: Math.round(12 * Config.uiScale)
                        }
                    }

                    MouseArea {
                        id: wifiMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            notch.selectedIndex = index;
                            notch.connectWifi(modelData);
                        }
                    }
                }
            }

            Text {
                anchors.centerIn: wifiListView
                visible: notch.wifiFilteredNetworks.length === 0 && !notch.wifiError
                text: "Scanning for networks…"
                color: Theme.textQuiet
                font.family: Config.fontFamily
                font.pixelSize: Math.round(14 * Config.uiScale)
            }

            Text {
                anchors.centerIn: wifiListView
                visible: !!notch.wifiError
                text: notch.wifiError
                color: Theme.danger
                font.family: Config.fontFamily
                font.pixelSize: Math.round(14 * Config.uiScale)
            }

            Keys.onPressed: function(event) {
                if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                    if (notch.wifiFilteredNetworks.length > 0)
                        notch.connectWifi(notch.wifiFilteredNetworks[notch.selectedIndex]);
                    event.accepted = true;
                } else if (event.key === Qt.Key_Down) {
                    notch.selectedIndex = Math.min(notch.wifiFilteredNetworks.length - 1,
                        notch.selectedIndex + 1);
                    event.accepted = true;
                } else if (event.key === Qt.Key_Up) {
                    notch.selectedIndex = Math.max(0, notch.selectedIndex - 1);
                    event.accepted = true;
                } else if (event.key === Qt.Key_Escape) {
                    notch.closeWifiMode();
                    event.accepted = true;
                }
            }
        }

        Item {
            id: wifiPasswordPanel
            anchors.fill: parent
            anchors.margins: 18
            readonly property bool active: false
            visible: false
            enabled: active
            focus: active
            opacity: active ? 1 : 0
            scale: active ? 1 : 0.7
            Behavior on opacity {
                NumberAnimation { duration: 300; easing.type: Easing.OutCubic }
            }
            Behavior on scale {
                NumberAnimation { duration: 300; easing.type: Easing.OutCubic }
            }

            Text {
                id: wifiPasswordTitle
                anchors.top: parent.top
                anchors.left: parent.left
                text: "Password for " + notch.pendingWifiSsid
                color: Theme.textMuted
                elide: Text.ElideRight
                width: parent.width
                font.family: Config.fontFamily
                font.pixelSize: Math.round(13 * Config.uiScale)
                font.weight: 600
            }

            TextInput {
                id: wifiPasswordInput
                anchors.top: wifiPasswordTitle.bottom
                anchors.topMargin: 14
                anchors.left: parent.left
                anchors.right: parent.right
                height: 38
                text: notch.wifiPassword
                color: Theme.textPrimary
                selectionColor: Theme.selection
                echoMode: TextInput.Password
                leftPadding: 12
                rightPadding: 12
                verticalAlignment: Text.AlignVCenter
                focus: wifiPasswordPanel.active
                font.family: Config.fontFamily
                font.pixelSize: Math.round(16 * Config.uiScale)
                onTextChanged: notch.wifiPassword = text
                Keys.onPressed: function(event) {
                    if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                        notch.submitWifiPassword();
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Escape) {
                        notch.launcherMode = "wifi";
                        notch.wifiError = "";
                        Qt.callLater(function() { searchInput.forceActiveFocus(); });
                        event.accepted = true;
                    }
                }
            }

            Text {
                anchors.top: wifiPasswordInput.bottom
                anchors.topMargin: 8
                text: notch.wifiError || "Press Enter to connect"
                color: notch.wifiError ? Theme.danger : Theme.textQuiet
                font.family: Config.fontFamily
                font.pixelSize: Math.round(12 * Config.uiScale)
            }
        }

        Item {
            id: wallpaperPanel
            // Avoid recalculating the PathView layout on every morph frame.
            width: Math.round(640 * Config.uiScale) - 24
            height: Math.round(250 * Config.uiScale) - 24
            anchors.centerIn: parent
            readonly property bool active: notch.menuOpen && notch.launcherMode === "wallpapers"
            visible: active || opacity > 0
            enabled: active
            focus: active
            opacity: active ? 1 : 0
            scale: active ? 1 : 0.7
            Behavior on opacity {
                NumberAnimation { duration: 300; easing.type: Easing.OutCubic }
            }
            Behavior on scale {
                NumberAnimation { duration: 300; easing.type: Easing.OutCubic }
            }

            function move(delta) {
                if (notch.wallpapers.length === 0)
                    return;
                if (delta < 0)
                    wallpaperView.decrementCurrentIndex();
                else if (delta > 0)
                    wallpaperView.incrementCurrentIndex();
            }

            Keys.onPressed: function(event) {
                if (event.key === Qt.Key_Left) {
                    move(-1);
                    event.accepted = true;
                } else if (event.key === Qt.Key_Right) {
                    move(1);
                    event.accepted = true;
                } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                    notch.applyWallpaper();
                    event.accepted = true;
                } else if (event.key === Qt.Key_Escape) {
                    notch.closeWallpaperMode();
                    event.accepted = true;
                }
            }

            Text {
                anchors.top: parent.top
                anchors.horizontalCenter: parent.horizontalCenter
                text: "Wallpapers"
                color: Theme.textMuted
                font.family: Config.fontFamily
                font.pixelSize: Math.round(13 * Config.uiScale)
                font.weight: 600
            }

            PathView {
                id: wallpaperView
                anchors.fill: parent
                model: notch.wallpapers
                pathItemCount: Math.min(5, count)
                cacheItemCount: 6
                snapMode: PathView.SnapToItem
                preferredHighlightBegin: 0.5
                preferredHighlightEnd: 0.5
                highlightRangeMode: PathView.StrictlyEnforceRange
                currentIndex: notch.wallpaperIndex

                onCurrentIndexChanged: {
                    if (currentIndex >= 0)
                        notch.wallpaperIndex = currentIndex;
                }

                path: Path {
                    startX: -220
                    startY: wallpaperView.height / 2
                    PathLine {
                        x: wallpaperView.width / 2
                        relativeY: 0
                    }
                    PathLine {
                        x: wallpaperView.width + 220
                        relativeY: 0
                    }
                }

                delegate: Item {
                    required property string modelData
                    required property int index
                    width: 220
                    height: 155
                    z: PathView.isCurrentItem ? 1 : 0
                    scale: PathView.isCurrentItem ? 1.25 : 0.86
                    opacity: PathView.onPath ? (PathView.isCurrentItem ? 1 : 0.45) : 0
                    Behavior on scale {
                        SpringAnimation {
                            spring: 9
                            damping: 0.62
                            mass: 1.6
                            epsilon: 0.01
                        }
                    }
                    Behavior on opacity {
                        SpringAnimation {
                            spring: 11
                            damping: 0.75
                            mass: 1.6
                            epsilon: 0.01
                        }
                    }

                    Rectangle {
                        width: 180
                        height: 130
                        anchors.centerIn: parent
                        radius: 12
                        color: Theme.panelSurfaceRaised
                        clip: true

                        Image {
                            anchors.fill: parent
                            source: "file://" + modelData
                            fillMode: Image.PreserveAspectCrop
                            sourceSize.width: 380
                            sourceSize.height: 280
                            asynchronous: true
                            cache: true
                            smooth: !wallpaperView.moving
                        }

                        MouseArea {
                            anchors.fill: parent
                            onClicked: {
                                wallpaperView.currentIndex = index;
                                if (PathView.isCurrentItem)
                                    notch.applyWallpaper();
                            }
                        }
                    }
                }
            }

            Text {
                anchors.bottom: parent.bottom
                anchors.horizontalCenter: parent.horizontalCenter
                text: notch.wallpapers.length > 0
                    ? (notch.wallpaperIndex + 1) + " / " + notch.wallpapers.length
                    : "No wallpapers found"
                color: Theme.textMuted
                font.family: Config.fontFamily
                font.pixelSize: Math.round(12 * Config.uiScale)
            }
        }

        NotchOsd { mode: "volume" }
        NotchOsd { mode: "brightness" }
    }

    // Keep the idle clock anchored to its original position while the OSD
    // pill moves to the center of the reserved zone.
    Item {
        id: idleClockLayer
        x: (parent.width - width) / 2
        y: notch.centeredTopPadding
        width: Math.max(132, Math.round(idleClock.implicitWidth + 32))
        height: notch.idleHeight
        z: 2
        visible: !notch.menuState || opacity > 0
        opacity: notch.menuState || notch.osdLayoutState ? 0 : 1
        Behavior on opacity {
            SpringAnimation {
                spring: 11
                damping: 0.75
                mass: 1.6
                epsilon: 0.01
            }
        }

        Clock {
            id: idleClock
            anchors.centerIn: parent
        }
    }
}
