import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import Quickshell.Wayland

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
    anchors { top: true; left: true }
    margins {
        top: notch.chatOffsetY
        left: Math.round((notch.screen.width - notch.implicitWidth) / 2)
            + notch.chatOffsetX
    }
    implicitWidth: Math.ceil(640 * Config.uiScale + 36)
    implicitHeight: Math.ceil(notch.centeredTopPadding
        + Math.max(480, notch.chatHeight) + 16)

    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: menuOpen
        ? (chatMode ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.Exclusive)
        : WlrKeyboardFocus.None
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
        visible: notch.menuOpen && !notch.chatMode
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
    property bool chatMode: false
    property bool chatBusy: false
    property string chatReply: ""
    property string chatError: ""
    property var chatMessages: []
    property var chatToolNotes: []
    property var chatAttachments: []
    property bool chatCapturing: false
    property string chatSession: ""
    property int chatOffsetX: 0
    property int chatOffsetY: 0
    property int dragStartX: 0
    property int dragStartY: 0
    property real dragPointerX: 0
    property real dragPointerY: 0
    readonly property int chatWidth: Math.min(Math.round(410 * Config.uiScale),
        Math.max(280, screen.width - 36))
    readonly property int chatHeight: Math.min(Math.round(460 * Config.uiScale),
        Math.max(260, screen.height - centeredTopPadding - 36))
    readonly property bool askPiAvailable: {
        const query = searchQuery.trim();
        return launcherMode === "apps" && !actionSearch && !calculatorActive
            && query.length > 0 && launcherEntries.some(entry => entry.isAskPi);
    }
    property var selectedAppEntry: null
    property string previousAppQuery: ""
    property int previousAppIndex: 0
    property int actionsMenuHeight: 0
    readonly property bool appActionsMode: launcherMode === "appActions"
    property int selectedIndex: 0
    signal wallpaperSwitcherRequested()
    property var wifiNetworks: []
    property string pendingWifiSsid: ""
    property string wifiPassword: ""
    property string wifiError: ""
    property bool wifiTryingSaved: false
    property bool wifiScanning: false
    property bool wifiScanOutputDone: false
    property bool wifiScanExited: false
    property bool wifiScanReady: false
    TextMetrics {
        id: scanningLabelMetrics
        text: "Scanning networks"
        font.family: Config.fontFamily
        font.pixelSize: Math.round(15 * Config.uiScale)
        font.weight: 550
    }
    readonly property int scanningWidth: Math.round(
        scanningLabelMetrics.advanceWidth + 18 + Config.space8 + 32)
    readonly property var wifiFilteredNetworks: {
        const query = searchQuery.trim().toLowerCase();
        return wifiNetworks.filter(network => !query
            || network.ssid.toLowerCase().includes(query));
    }
    readonly property bool wifiMode: launcherMode === "wifi"
    property bool wifiPasswordMode: false
    readonly property int menuWidth: Math.round(320 * Config.uiScale)
    readonly property bool actionSearch: notch.searchQuery.startsWith(">")
    readonly property bool calculatorActive: !appActionsMode && Calculator.active
        && Calculator.query === notch.searchQuery.trim()
        && !/^(what|why|how|explain|tell|write|summarize|can|please|who|where|when)\b/i
            .test(notch.searchQuery.trim())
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
                name: "Switch wallpapers",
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
        if (query && apps.length === 0)
            return [{ name: "Ask Pi", isAskPi: true }];
        return apps.sort((a, b) => String(a.name).localeCompare(String(b.name)));
    }
    readonly property int osdHeight: Math.round(34 * Config.uiScale)
    readonly property int osdContentInset: 14
    // All states share the mini notch's centered vertical position. Larger
    // menus keep that same top edge instead of shifting between states.
    readonly property int floatingTopPadding: bar.barGap
    readonly property int centeredTopPadding: floatingTopPadding
        + (bar.reservedHeight - osdHeight) / 2
    // Keep the notch's corner radius unchanged while it expands.
    readonly property int notchCornerRadius: Math.round(osdHeight / 2)
    readonly property int menuCornerRadius: 24
    readonly property int menuHeight: chatMode ? chatHeight
        : (appActionsMode ? actionsMenuHeight
        : Math.max(104, Math.min(392,
            68 + Math.max(1, launcherEntries.length) * 36)))
    property string osdMode: ""
    property bool displaying: false
    property bool osdClosing: false
    property bool menuOpen: false
    property bool menuOpening: false
    property bool menuClosing: false
    property bool morphingFromOsd: false
    property bool osdTransitioning: false
    readonly property bool osdState: displaying || osdActive || osdClosing
    readonly property bool osdLayoutState: osdActive && !osdClosing
    readonly property bool menuState: menuOpen || menuOpening || menuClosing

    onMenuOpenChanged: {
        if (menuOpen) {
            selectedIndex = 0;
            Qt.callLater(function() {
                appListView.positionViewAtBeginning();
                searchInput.forceActiveFocus();
            });
        }
    }

    function moveSelection(delta) {
        const count = notch.launcherEntries.length;
        if (count === 0)
            return;
        notch.selectedIndex = Math.max(0, Math.min(count - 1, notch.selectedIndex + delta));
        appListView.positionViewAtIndex(notch.selectedIndex, ListView.Contain);
    }

    function launcherIcon(entry) {
        if (entry.isAskPi)
            return "";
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
        if (entry.isAskPi) {
            notch.openChat();
            return;
        }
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

    readonly property bool osdActive: osdMode !== ""
    property bool ready: false
    property bool suppressExternalOsd: false

    function toggleMenu() {
        if (notch.menuOpen || notch.menuOpening) {
            if (notch.chatMode)
                notch.leaveChat();
            // Keep the popup visible before changing the open state. This
            // prevents a one-frame visible=false gap during the close.
            notch.morphingFromOsd = false;
            notch.osdTransitioning = false;
            notch.menuClosing = true;
            notch.menuOpening = false;
            notch.wifiPasswordMode = false;
            notch.wifiScanning = false;
            notch.menuOpen = false;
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
        notch.chatMode = false;
        notch.wifiPasswordMode = false;
        notch.wifiPassword = "";
        notch.launcherMode = "apps";
        notch.menuClosing = false;
        notch.menuOpening = true;
        notch.menuOpen = true;
        menuAnimationTimer.restart();
    }

    function openChat() {
        const question = searchQuery.trim();
        if (!question || !askPiAvailable)
            return;
        chatSession = "notch-" + Date.now() + "-" + Math.floor(Math.random() * 100000);
        chatMessages = [];
        chatToolNotes = [];
        chatAttachments = [];
        chatInput.clear();
        chatMode = true;
        chatOffsetX = 0;
        chatOffsetY = 0;
        submitChat(question);
        Qt.callLater(function() { chatInput.forceActiveFocus(); });
    }

    function attachFile(path) {
        if (!path || chatAttachments.some(file => file.path === path))
            return;
        if (chatAttachments.length >= 3) {
            chatError = "You can attach up to 3 files.";
            return;
        }
        chatAttachments = [...chatAttachments, {
            path: path,
            name: path.includes("/notch-pi-attachments/screenshot-")
                ? "Screenshot" : (path.split("/").pop() || path),
            isImage: /\.(png|jpe?g|webp|gif|bmp)$/i.test(path)
        }];
        chatError = "";
    }

    function submitChat(question) {
        const text = question.trim();
        const files = chatAttachments.slice();
        if ((!text && files.length === 0) || chatBusy || !chatMode)
            return;
        const display = text + (files.length
            ? (text ? "\n" : "") + files.map(file => file.name).join(", ") : "");
        const prompt = text + (files.length
            ? "\n\nLocal files to inspect using your tools:\n"
                + files.map(file => file.path).join("\n")
            : "");
        chatMessages = [...chatMessages, { role: "user", text: display }];
        chatAttachments = [];
        chatToolNotes = [];
        chatReply = "";
        chatError = "";
        chatBusy = true;
        chatProcess.command = ["python3", Quickshell.shellDir + "/scripts/ask-pi.py",
            chatSession, prompt];
        chatProcess.running = true;
        Qt.callLater(function() { chatScroll.contentY = Math.max(0, chatScroll.contentHeight - chatScroll.height); });
    }

    function answerHtml(text, notes) {
        const escape = value => String(value || "").replace(/&/g, "&amp;")
            .replace(/</g, "&lt;").replace(/>/g, "&gt;")
            .replace(/\n/g, "<br/>");
        const tools = notes.length
            ? "<span style='color:#9da4b0;font-size:12px'>"
                + notes.map(note => escape(note.text)).join("<br/>") + "</span>"
            : "";
        return tools + (tools && text ? "<br/><br/>" : "") + escape(text);
    }

    function finishReply() {
        if (chatReply.trim() || chatToolNotes.length)
            chatMessages = [...chatMessages, { role: "assistant",
                text: chatReply.trim(), tools: chatToolNotes.slice() }];
        chatReply = "";
        chatToolNotes = [];
    }

    function cancelChat() {
        if (!chatBusy)
            return;
        chatBusy = false;
        chatProcess.running = false;
        chatExitTimer.stop();
        chatToolNotes = chatToolNotes.map(note => note.running
            ? { id: note.id, running: false, text: note.text + "  Stopped" } : note);
        finishReply();
    }

    function leaveChat() {
        cancelChat();
        captureProcess.running = false;
        chatCapturing = false;
        chatMode = false;
        chatReply = "";
        chatError = "";
        chatMessages = [];
        chatToolNotes = [];
        chatAttachments = [];
        chatSession = "";
        chatInput.clear();
        chatOffsetX = 0;
        chatOffsetY = 0;
    }

    Behavior on chatOffsetX {
        enabled: !chatMode
        NumberAnimation { duration: 300; easing.type: Easing.OutCubic }
    }
    Behavior on chatOffsetY {
        enabled: !chatMode
        NumberAnimation { duration: 300; easing.type: Easing.OutCubic }
    }

    Process {
        id: chatProcess
        stdout: SplitParser {
            onRead: function(line) {
                if (!notch.chatMode || !notch.chatBusy)
                    return;
                try {
                    const event = JSON.parse(line);
                    if (event.type === "text")
                        notch.chatReply += event.value;
                    else if (event.type === "tool_start") {
                        const detail = event.detail ? "  " + event.detail : "";
                        notch.chatToolNotes = [...notch.chatToolNotes, {
                            id: event.id, text: event.value + detail, running: true
                        }];
                    } else if (event.type === "tool_end") {
                        const duration = Number(event.durationMs);
                        const time = Number.isFinite(duration)
                            ? (duration < 1000 ? Math.round(duration) + "ms"
                                : (duration / 1000).toFixed(1) + "s") : "";
                        notch.chatToolNotes = notch.chatToolNotes.map(note =>
                            note.id === event.id
                                ? { id: note.id, running: false,
                                    text: note.text + (event.isError ? "  Failed" : "")
                                        + (time ? "  " + time : "") }
                                : note);
                    } else if (event.type === "done") {
                        notch.finishReply();
                        notch.chatBusy = false;
                    } else if (event.type === "error") {
                        notch.chatError = event.value;
                        notch.chatBusy = false;
                    }
                } catch (error) {
                    console.warn("Invalid Pi response:", error);
                }
            }
        }
        stderr: StdioCollector {
            id: chatStderr
        }
        onExited: function(exitCode) {
            if (notch.chatMode && notch.chatBusy)
                chatExitTimer.restart();
            if (exitCode !== 0 && notch.chatMode)
                console.warn("Pi exited:", chatStderr.text);
        }
    }

    Timer {
        id: chatExitTimer
        interval: 120
        onTriggered: {
            if (notch.chatMode && notch.chatBusy) {
                notch.chatBusy = false;
                notch.chatError = "Pi couldn't answer. Try again.";
            }
        }
    }

    Process {
        id: captureProcess
        command: ["python3", Quickshell.shellDir + "/scripts/capture-pi.py"]
        stdout: SplitParser {
            onRead: function(line) {
                if (!notch.chatMode)
                    return;
                try {
                    const result = JSON.parse(line);
                    if (result.path)
                        notch.attachFile(result.path);
                    else if (result.error)
                        notch.chatError = result.error;
                } catch (error) {
                    console.warn("Invalid screenshot response:", error);
                }
            }
        }
        onExited: notch.chatCapturing = false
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

    function openWallpaperMode() {
        toggleMenu();
        wallpaperSwitcherRequested();
    }

    function openWifiMode() {
        wifiPasswordMode = false;
        wifiPassword = "";
        searchQuery = "";
        selectedIndex = 0;
        wifiError = "";
        wifiNetworks = [];
        wifiScanOutputDone = false;
        wifiScanExited = false;
        wifiScanReady = false;
        wifiScanning = true;
        wifiScanMinTimer.restart();
        wifiScan.running = true;
        Qt.callLater(function() {
            if (notch.wifiScanning)
                scanningLayer.forceActiveFocus();
        });
    }

    function maybeFinishWifiScan() {
        if (!wifiScanning || !wifiScanReady || wifiScanMinTimer.running)
            return;
        launcherMode = "wifi";
        wifiScanning = false;
        Qt.callLater(function() {
            if (notch.menuOpen && notch.wifiMode && !notch.wifiPasswordMode)
                searchInput.forceActiveFocus();
        });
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
            selectedIndex = Math.max(0, Math.min(previousAppIndex, launcherEntries.length - 1));
            appListView.positionViewAtIndex(selectedIndex, ListView.Contain);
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
                notch.wifiScanOutputDone = true;
                if (notch.wifiScanExited)
                    notch.wifiScanReady = true;
                notch.maybeFinishWifiScan();
            }
        }
        onExited: function(exitCode) {
            if (exitCode !== 0 && wifiNetworks.length === 0)
                wifiError = "Unable to scan for networks";
            notch.wifiScanExited = true;
            if (notch.wifiScanOutputDone)
                notch.wifiScanReady = true;
            notch.maybeFinishWifiScan();
        }
    }

    Timer {
        id: wifiScanMinTimer
        interval: 550
        onTriggered: notch.maybeFinishWifiScan()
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
            if (!notch.menuOpen) {
                notch.chatOffsetX = 0;
                notch.chatOffsetY = 0;
            }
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
        width: notch.wifiScanning
            ? notch.scanningWidth
            : (notch.menuOpen || notch.menuOpening
                ? (notch.chatMode ? notch.chatWidth : notch.menuWidth)
                : (notch.osdLayoutState ? 280 : Math.max(132,
                    Math.round(idleClock.implicitWidth + 32))))
        Behavior on width {
            NumberAnimation { duration: 300; easing.type: Easing.OutCubic }
        }
        height: notch.wifiScanning
            ? notch.osdHeight
            : (notch.menuOpen || notch.menuOpening
                ? notch.menuHeight
                : notch.osdHeight)
        radius: notch.chatMode ? notch.menuCornerRadius : notch.notchCornerRadius
        Behavior on radius {
            NumberAnimation { duration: 300; easing.type: Easing.OutCubic }
        }
        color: "transparent"
        border.width: 0
        gradient: Gradient {
            GradientStop {
                position: 0.0
                color: {
                    const c = Qt.lighter(Theme.notchGradientTop, 1.08);
                    return Qt.rgba(c.r, c.g, c.b, 0.88);
                }
            }
            GradientStop {
                position: 1.0
                color: {
                    const c = Theme.notchGradientBottom;
                    return Qt.rgba(c.r, c.g, c.b, 0.58);
                }
            }
        }

        clip: true
        opacity: 1

        // A darker lower lip gives the blurred tint some depth without
        // sampling the screen or affecting menu content.
        Rectangle {
            anchors.fill: parent
            radius: surface.radius
            color: "transparent"
            border.width: 0
            gradient: Gradient {
                GradientStop { position: 0; color: "transparent" }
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
            readonly property bool active: notch.menuOpen && !notch.wifiScanning
                && !notch.chatMode
                && (notch.launcherMode === "apps" || notch.appActionsMode
                    || notch.wifiMode)
            visible: active || opacity > 0
            enabled: active
            opacity: active ? 1 : 0
            scale: active ? 1 : 0.7
            Behavior on opacity {
                enabled: !notch.wifiScanning
                SpringAnimation {
                    spring: 11
                    damping: 0.75
                    mass: 1.6
                    epsilon: 0.01
                }
            }
            Behavior on scale {
                enabled: !notch.wifiScanning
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
                        appListView.positionViewAtBeginning();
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
                        notch.moveSelection(1);
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Up) {
                        notch.moveSelection(-1);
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
                        onValuesChanged: {
                            if (!notch.appActionsMode)
                                notch.selectedIndex = 0;
                            appListView.positionViewAtBeginning();
                        }
                    }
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
                            visible: !modelData.isCalculatorResult && !modelData.isAskPi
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
                            visible: !!modelData.isAskPi
                            anchors.verticalCenter: parent.verticalCenter
                            width: visible ? 20 : 0
                            text: "Pi"
                            color: Theme.notchText
                            font.family: Config.fontFamily
                            font.pixelSize: Math.round(13 * Config.uiScale)
                            font.weight: 700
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
                                    notch.moveSelection(1);
                                    event.accepted = true;
                                } else if (event.key === Qt.Key_Up) {
                                    notch.moveSelection(-1);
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
            id: chatLayer
            anchors.fill: parent
            visible: opacity > 0
            enabled: notch.chatMode && notch.menuOpen
            opacity: enabled ? 1 : 0
            Behavior on opacity {
                NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
            }

            Item {
                id: chatHeader
                anchors { top: parent.top; left: parent.left; right: parent.right }
                height: 56

                Rectangle {
                    id: backButton
                    x: 14
                    anchors.verticalCenter: parent.verticalCenter
                    width: 30
                    height: 30
                    radius: 15
                    color: backMouse.containsMouse ? Theme.barHover : "transparent"
                    Image {
                        id: backIcon
                        anchors.centerIn: parent
                        width: 18
                        height: 18
                        source: Icon.getPath("pi-back")
                        visible: status === Image.Ready
                    }
                    Text {
                        anchors.centerIn: parent
                        visible: backIcon.status !== Image.Ready
                        text: "‹"
                        color: Theme.notchText
                        font.family: Config.fontFamily
                        font.pixelSize: 28
                        font.weight: 400
                        anchors.verticalCenterOffset: -2
                    }
                    MouseArea {
                        id: backMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: notch.toggleMenu()
                    }
                }

                Item {
                    anchors { left: backButton.right; right: parent.right; top: parent.top; bottom: parent.bottom }
                    DragHandler {
                        target: null
                        cursorShape: Qt.OpenHandCursor

                        function pointerPosition() {
                            // Global fields are not exposed by this Quickshell DragHandler.
                            return chatHeader.mapToGlobal(
                                centroid.position.x, centroid.position.y);
                        }

                        function followPointer() {
                            if (!active || !notch.chatMode)
                                return;
                            const center = (notch.screen.width - notch.implicitWidth) / 2;
                            const surfaceLeft = (notch.implicitWidth - notch.chatWidth) / 2;
                            const point = pointerPosition();
                            notch.chatOffsetX = Math.round(Math.max(-center - surfaceLeft + 8,
                                Math.min(notch.screen.width - center - surfaceLeft - notch.chatWidth - 8,
                                    notch.dragStartX + point.x - notch.dragPointerX)));
                            notch.chatOffsetY = Math.round(Math.max(-notch.centeredTopPadding + 8,
                                Math.min(notch.screen.height - notch.centeredTopPadding - notch.chatHeight - 8,
                                    notch.dragStartY + point.y - notch.dragPointerY)));
                        }

                        onActiveChanged: {
                            if (active) {
                                notch.dragStartX = notch.chatOffsetX;
                                notch.dragStartY = notch.chatOffsetY;
                                const point = pointerPosition();
                                notch.dragPointerX = point.x;
                                notch.dragPointerY = point.y;
                            }
                        }
                        onCentroidChanged: followPointer()
                    }
                }
            }

            ListView {
                id: chatScroll
                anchors {
                    top: chatHeader.bottom
                    bottom: notch.chatAttachments.length ? attachmentStrip.top : chatComposer.top
                    left: parent.left
                    right: parent.right
                    leftMargin: 22
                    rightMargin: 22
                    bottomMargin: 10
                }
                clip: true
                spacing: 18
                cacheBuffer: 500
                boundsBehavior: Flickable.StopAtBounds
                property real previousContentHeight: 0
                onContentHeightChanged: {
                    if (contentY + height >= previousContentHeight - 32)
                        contentY = Math.max(0, contentHeight - height);
                    previousContentHeight = contentHeight;
                }
                model: ScriptModel { values: notch.chatMessages }

                delegate: Item {
                    required property var modelData
                    width: chatScroll.width
                    height: messageText.implicitHeight + (modelData.role === "user" ? 20 : 0)

                    Rectangle {
                        visible: modelData.role === "user"
                        anchors { top: parent.top; right: parent.right }
                        width: Math.min(parent.width * 0.87, messageText.implicitWidth + 26)
                        height: parent.height
                        radius: 17
                        bottomRightRadius: 0
                        gradient: Gradient {
                            GradientStop { position: 0; color: Qt.rgba(1, 1, 1, 0.10) }
                            GradientStop { position: 1; color: Qt.rgba(1, 1, 1, 0.02) }
                        }
                    }
                    Text {
                        id: messageText
                        anchors {
                            top: parent.top
                            topMargin: modelData.role === "user" ? 10 : 0
                            right: modelData.role === "user" ? parent.right : undefined
                            left: modelData.role === "user" ? undefined : parent.left
                            rightMargin: modelData.role === "user" ? 13 : 0
                        }
                        width: modelData.role === "assistant" ? parent.width - 26
                            : Math.min(parent.width * 0.87 - 26, implicitWidth)
                        text: modelData.role === "assistant"
                            ? notch.answerHtml(modelData.text, modelData.tools || [])
                            : modelData.text
                        textFormat: modelData.role === "assistant" ? Text.RichText : Text.PlainText
                        wrapMode: Text.Wrap
                        color: Theme.notchText
                        font.family: Config.fontFamily
                        font.pixelSize: Math.round(15 * Config.uiScale)
                        font.weight: 600
                        lineHeight: 1.25
                    }
                }

                footer: Item {
                    width: chatScroll.width
                    height: pendingContent.implicitHeight + (pendingContent.implicitHeight ? 18 : 12)
                    Column {
                        id: pendingContent
                        y: 18
                        width: parent.width
                        spacing: 18

                        Text {
                            visible: notch.chatToolNotes.length > 0
                                || notch.chatReply.length > 0 || notch.chatError.length > 0
                            width: parent.width
                            text: notch.answerHtml(notch.chatReply
                                + (notch.chatError ? "\n\n" + notch.chatError : ""),
                                notch.chatToolNotes)
                            textFormat: Text.RichText
                            wrapMode: Text.Wrap
                            color: notch.chatError ? Theme.danger : Theme.notchText
                            font.family: Config.fontFamily
                            font.pixelSize: Math.round(15 * Config.uiScale)
                            font.weight: 600
                            lineHeight: 1.25
                        }
                        Row {
                            id: thinkingRow
                            visible: notch.chatBusy && !notch.chatReply && !notch.chatError
                            property real shimmerPosition: -2
                            Repeater {
                                model: "Thinking...".length
                                Text {
                                    required property int index
                                    text: "Thinking..."[index]
                                    color: Theme.notchText
                                    opacity: Math.max(0.4, 1 - Math.abs(thinkingRow.shimmerPosition - index) * 0.45)
                                    font.family: Config.fontFamily
                                    font.pixelSize: Math.round(14 * Config.uiScale)
                                    font.weight: 600
                                }
                            }
                            NumberAnimation on shimmerPosition {
                                from: -2
                                to: 13
                                duration: 1600
                                loops: Animation.Infinite
                                running: thinkingRow.visible
                            }
                        }
                    }
                }
            }

            Item {
                id: attachmentStrip
                anchors {
                    bottom: chatComposer.top
                    bottomMargin: 8
                    left: parent.left
                    right: parent.right
                    leftMargin: 16
                    rightMargin: 16
                }
                height: notch.chatAttachments.length ? 48 : 0
                visible: notch.chatAttachments.length > 0
                clip: true

                Row {
                    anchors.fill: parent
                    spacing: 6
                    Repeater {
                        model: notch.chatAttachments
                        delegate: Rectangle {
                            required property var modelData
                            required property int index
                            width: 128
                            height: 46
                            radius: 10
                            color: Theme.barHover

                            Image {
                                id: attachmentImage
                                x: 4
                                anchors.verticalCenter: parent.verticalCenter
                                width: 38
                                height: 38
                                source: modelData.isImage ? "file://" + modelData.path : ""
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                                visible: status === Image.Ready
                            }
                            Text {
                                x: 8
                                anchors.verticalCenter: parent.verticalCenter
                                visible: !attachmentImage.visible
                                text: "File"
                                color: Theme.textMuted
                                font.family: Config.fontFamily
                                font.pixelSize: 11
                            }
                            Text {
                                x: 47
                                anchors.verticalCenter: parent.verticalCenter
                                width: 54
                                text: modelData.name
                                color: Theme.notchText
                                elide: Text.ElideMiddle
                                font.family: Config.fontFamily
                                font.pixelSize: 11
                            }
                            Rectangle {
                                anchors { right: parent.right; top: parent.top; rightMargin: 4; topMargin: 4 }
                                width: 18
                                height: 18
                                radius: 9
                                color: Theme.panelSurface
                                Text {
                                    anchors.centerIn: parent
                                    text: "×"
                                    color: Theme.notchText
                                    font.pixelSize: 16
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: notch.chatAttachments = notch.chatAttachments.filter(
                                        (file, position) => position !== index)
                                }
                            }
                        }
                    }
                }
            }

            Rectangle {
                id: chatComposer
                readonly property bool hasDraft: !!chatInput.text.trim() || notch.chatAttachments.length > 0
                property real sendInset: hasDraft || notch.chatBusy ? 44 : 0
                Behavior on sendInset {
                    enabled: notch.chatMode
                    NumberAnimation { duration: 240; easing.type: Easing.OutCubic }
                }
                anchors {
                    bottom: parent.bottom
                    left: parent.left
                    bottomMargin: 14
                    leftMargin: 16
                }
                width: parent.width - anchors.leftMargin - 16 - sendInset
                height: Math.max(40, Math.min(96, chatInput.contentHeight + 16))
                radius: Math.max(0, surface.radius - 10)
                gradient: Gradient {
                    GradientStop { position: 0; color: Qt.rgba(1, 1, 1, 0.10) }
                    GradientStop { position: 1; color: Qt.rgba(1, 1, 1, 0.02) }
                }

                Flickable {
                    id: chatInputScroll
                    anchors {
                        left: parent.left
                        right: screenshotButton.left
                        top: parent.top
                        bottom: parent.bottom
                        leftMargin: 15
                        rightMargin: 6
                        topMargin: 9
                        bottomMargin: 7
                    }
                    clip: true
                    contentHeight: chatInput.height
                    boundsBehavior: Flickable.StopAtBounds

                    TextEdit {
                        id: chatInput
                        width: chatInputScroll.width
                        height: contentHeight
                        color: Theme.notchText
                        selectionColor: Theme.selection
                        textFormat: TextEdit.PlainText
                        wrapMode: TextEdit.Wrap
                        font.family: Config.fontFamily
                        font.pixelSize: Math.round(15 * Config.uiScale)
                        font.weight: 600
                        onCursorRectangleChanged: {
                            chatInputScroll.contentY = Math.max(0, Math.min(
                                chatInputScroll.contentHeight - chatInputScroll.height,
                                cursorRectangle.y + cursorRectangle.height - chatInputScroll.height));
                        }
                        Keys.onPressed: function(event) {
                            if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
                                    && !(event.modifiers & Qt.ShiftModifier)) {
                                const question = chatInput.text;
                                if (!notch.chatBusy && (question.trim() || notch.chatAttachments.length)) {
                                    chatInput.clear();
                                    notch.submitChat(question);
                                }
                                event.accepted = true;
                            } else if (event.key === Qt.Key_Escape) {
                                if (notch.chatBusy)
                                    notch.cancelChat();
                                else
                                    notch.toggleMenu();
                                event.accepted = true;
                            }
                        }
                        Text {
                            anchors.left: parent.left
                            anchors.top: parent.top
                            text: "Ask Pi"
                            color: Theme.notchText
                            visible: !chatInput.text
                            font: chatInput.font
                        }
                    }
                }

                Rectangle {
                    id: screenshotButton
                    anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                    width: 28
                    height: 28
                    radius: 14
                    color: screenshotMouse.containsMouse ? Theme.barHover : "transparent"
                    opacity: notch.chatCapturing ? 0.5 : 1
                    Image {
                        anchors.centerIn: parent
                        width: 18
                        height: 18
                        source: Icon.getPath("pi-screenshot")
                    }
                    MouseArea {
                        id: screenshotMouse
                        anchors.fill: parent
                        enabled: !notch.chatCapturing
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            notch.chatCapturing = true;
                            captureProcess.running = true;
                        }
                    }
                }
            }

            Rectangle {
                id: sendButton
                anchors {
                    right: parent.right
                    rightMargin: 16
                    verticalCenter: chatComposer.verticalCenter
                }
                width: 36
                height: 36
                radius: 18
                color: Theme.notchText
                opacity: chatComposer.hasDraft || notch.chatBusy ? 1 : 0
                scale: chatComposer.hasDraft || notch.chatBusy ? 1 : 0.7
                visible: opacity > 0
                Behavior on opacity {
                    NumberAnimation { duration: 190; easing.type: Easing.OutCubic }
                }
                Behavior on scale {
                    NumberAnimation { duration: 240; easing.type: Easing.OutCubic }
                }
                Image {
                    id: sendIcon
                    anchors.centerIn: parent
                    width: 16
                    height: 16
                    source: Icon.getPath("pi-send")
                    visible: !notch.chatBusy && status === Image.Ready
                }
                Text {
                    anchors.centerIn: parent
                    visible: !notch.chatBusy && sendIcon.status !== Image.Ready
                    text: "↑"
                    color: Theme.panelSurface
                    font.family: Config.fontFamily
                    font.pixelSize: 19
                    font.weight: 600
                }
                Rectangle {
                    anchors.centerIn: parent
                    width: 10
                    height: 10
                    radius: 2
                    color: Theme.panelSurface
                    visible: notch.chatBusy
                }
                MouseArea {
                    anchors.fill: parent
                    enabled: notch.chatBusy || chatComposer.hasDraft
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (notch.chatBusy)
                            notch.cancelChat();
                        else {
                            const question = chatInput.text;
                            chatInput.clear();
                            notch.submitChat(question);
                        }
                    }
                }
            }

            DropArea {
                anchors.fill: parent
                enabled: notch.chatMode
                onDropped: function(drop) {
                    if (!drop.hasUrls)
                        return;
                    let accepted = false;
                    for (let i = 0; i < drop.urls.length; i++) {
                        const url = String(drop.urls[i]);
                        if (!url.startsWith("file:///"))
                            continue;
                        try {
                            notch.attachFile(decodeURIComponent(url.slice(7)));
                            accepted = true;
                        } catch (error) {
                            console.warn("Invalid dropped file path:", error);
                        }
                    }
                    if (accepted)
                        drop.acceptProposedAction();
                }
            }
        }

        Item {
            id: scanningLayer
            anchors.fill: parent
            visible: opacity > 0
            opacity: notch.wifiScanning ? 1 : 0
            focus: notch.wifiScanning
            enabled: notch.wifiScanning
            Behavior on opacity {
                SpringAnimation {
                    spring: 11
                    damping: 0.75
                    mass: 1.6
                    epsilon: 0.01
                }
            }
            Keys.onPressed: function(event) {
                if (event.key === Qt.Key_Escape) {
                    notch.toggleMenu();
                    event.accepted = true;
                }
            }

            Row {
                id: scanningRow
                anchors.centerIn: parent
                spacing: Config.space8

                Item {
                    width: 18
                    height: 18
                    anchors.verticalCenter: parent.verticalCenter

                    Canvas {
                        id: spinnerCanvas
                        anchors.fill: parent
                        antialiasing: true
                        onPaint: {
                            const ctx = getContext("2d");
                            ctx.reset();
                            ctx.strokeStyle = Theme.notchText;
                            ctx.lineWidth = 2.4;
                            ctx.lineCap = "round";
                            ctx.beginPath();
                            ctx.arc(width / 2, height / 2, 7,
                                -Math.PI / 2, Math.PI);
                            ctx.stroke();
                        }
                        Connections {
                            target: Theme
                            function onNotchTextChanged() { spinnerCanvas.requestPaint(); }
                        }
                        NumberAnimation on rotation {
                            from: 0
                            to: 360
                            duration: 800
                            loops: Animation.Infinite
                            running: notch.wifiScanning
                        }
                    }
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Scanning networks"
                    color: Theme.notchText
                    font.family: Config.fontFamily
                    font.pixelSize: Math.round(15 * Config.uiScale)
                    font.weight: 550
                    verticalAlignment: Text.AlignVCenter
                }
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
        height: notch.osdHeight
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
