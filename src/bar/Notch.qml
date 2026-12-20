import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import Quickshell.Wayland

import qs.src.bar.notch_widgets
import qs.src.services
import qs.src.extensions

// One top surface hosts transient OSDs and several focused menu modes.
PanelWindow {
    id: notch

    component NotchOsd: Item {
        required property string mode
        readonly property bool active: notch.osdMode === mode
            && !notch.menuOpen && !notch.osdClosing

        anchors.top: parent.top
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.max(0, parent.width - notch.osdContentInset * 2)
        height: parent.height
        visible: !notch.menuState && (active || opacity > 0)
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
    property bool chatLoading: false
    property bool chatReturnToBrowser: false
    property string chatReply: ""
    property string chatError: ""
    property var chatMessages: []
    property var chatToolNotes: []
    property var chatAttachments: []
    property bool chatCapturing: false
    property string chatCommandPicker: ""
    property int chatCommandIndex: 0
    property bool chatCommandBusy: false
    property string chatCommandAction: ""
    property var chatModels: []
    property string chatModel: ""
    property string chatThinking: ""
    property string chatDisplayName: ""
    property string chatNotice: ""
    readonly property bool chatCommandOpen: chatCommandPicker !== ""
        || chatInput.text.startsWith("/")
    readonly property var chatCommands: [
        { key: "new", detail: "Start a new chat" },
        { key: "resume", detail: "Open a saved chat" },
        { key: "name", detail: "Name this chat" },
        { key: "model", detail: "Choose a model" },
        { key: "thinking", detail: "Set reasoning effort" },
        { key: "compact", detail: "Summarize older context" },
        { key: "session", detail: "Show session stats" },
        { key: "copy", detail: "Copy the last answer" },
        { key: "export", detail: "Save chat as HTML" },
        { key: "screenshot", detail: "Attach a screenshot" },
        { key: "theme", detail: "Switch light or dark" },
        { key: "wallpaper", detail: "Choose a wallpaper" },
        { key: "help", detail: "Browse chat commands" }
    ]
    readonly property var chatCommandEntries: {
        const mode = chatCommandPicker;
        const query = (mode ? chatInput.text : chatInput.text.slice(1)).trim().toLowerCase();
        let entries = [];
        if (!mode || mode === "help")
            entries = chatCommands.map(command => ({ key: command.key,
                name: "/" + command.key, detail: command.detail }));
        else if (mode === "resume")
            entries = ChatStore.chats.map(chat => ({ key: "resume", name: chatTitle(chat),
                detail: chatSubtitle(chat), value: chat.id, displayName: chat.name || "" }));
        else if (mode === "model")
            entries = chatModels.map(model => ({ key: "model", name: model.name,
                detail: model.provider, value: model.id }));
        else if (mode === "thinking")
            entries = ["off", "minimal", "low", "medium", "high", "xhigh", "max"]
                .map(level => ({ key: "thinking", name: level, detail: "", value: level }));
        return entries.filter(entry => !query || entry.name.toLowerCase().includes(query)
            || entry.detail.toLowerCase().includes(query));
    }
    property bool chatGeometrySettled: false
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
    property int menuItemEntranceRevision: 0
    property bool menuItemEntrancePending: false
    signal wallpaperSwitcherRequested()
    readonly property bool wifiMode: launcherMode === WifiExtension.extensionId
    readonly property bool wifiPasswordMode: wifiMode && WifiExtension.passwordMode
    readonly property bool chatsMode: launcherMode === ChatsExtension.extensionId
        && ChatsExtension.view === "chats"
    readonly property bool chatActionsMode: launcherMode === ChatsExtension.extensionId
        && ChatsExtension.view === "actions"
    readonly property bool chatRenameMode: launcherMode === ChatsExtension.extensionId
        && ChatsExtension.view === "rename"
    readonly property bool chatDeleteMode: launcherMode === ChatsExtension.extensionId
        && ChatsExtension.view === "delete"
    readonly property var selectedChat: ChatsExtension.selectedChat
    readonly property int launcherRowHeight: {
        const modeExtension = ExtensionRegistry.forMode(launcherMode);
        return modeExtension ? modeExtension.rowHeight : 36;
    }
    readonly property int menuWidth: Math.round(320 * Config.uiScale)
    readonly property string searchPlaceholder: {
        const modeExtension = ExtensionRegistry.forMode(notch.launcherMode);
        if (modeExtension)
            return modeExtension.placeholder;
        if (notch.appActionsMode)
            return "Actions for " + (notch.selectedAppEntry
                ? notch.selectedAppEntry.name : "");
        return "Search applications";
    }
    readonly property bool actionSearch: notch.searchQuery.startsWith(">")
    readonly property bool calculatorActive: !appActionsMode && Calculator.active
        && Calculator.query === notch.searchQuery.trim()
        && !/^(what|why|how|explain|tell|write|summarize|can|please|who|where|when)\b/i
            .test(notch.searchQuery.trim())
    readonly property var launcherEntries: {
        const query = notch.searchQuery.trim().toLowerCase();
        const modeExtension = ExtensionRegistry.forMode(notch.launcherMode);
        if (modeExtension)
            return modeExtension.entries(query);
        if (notch.appActionsMode) {
            if (!notch.selectedAppEntry)
                return [];
            const actions = [{
                name: "Launch app",
                isAppLaunchAction: true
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
        if (query.startsWith(">"))
            return ExtensionRegistry.actionEntries(query.slice(1));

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
            68 + Math.max(1, launcherEntries.length) * launcherRowHeight)))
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
            scheduleMenuItemEntrance();
            Qt.callLater(function() {
                appListView.positionViewAtBeginning();
                searchInput.forceActiveFocus();
            });
        }
    }

    onLauncherModeChanged: scheduleMenuItemEntrance()
    onChatsModeChanged: if (chatsMode) scheduleMenuItemEntrance()
    onChatActionsModeChanged: if (chatActionsMode) scheduleMenuItemEntrance()
    onChatRenameModeChanged: if (chatRenameMode) scheduleMenuItemEntrance()
    onChatDeleteModeChanged: if (chatDeleteMode) scheduleMenuItemEntrance()
    onWifiPasswordModeChanged: if (wifiPasswordMode) scheduleMenuItemEntrance()

    function scheduleMenuItemEntrance() {
        if (!menuOpen)
            return;
        menuItemEntrancePending = true;
        menuItemEntranceTimer.restart();
    }

    function moveSelection(delta) {
        const count = notch.launcherEntries.length;
        if (count === 0)
            return;
        notch.selectedIndex = Math.max(0, Math.min(count - 1, notch.selectedIndex + delta));
        appListView.positionViewAtIndex(notch.selectedIndex, ListView.Contain);
    }

    function chatTitle(chat) { return ChatsExtension.chatTitle(chat); }
    function chatSubtitle(chat) { return ChatsExtension.chatSubtitle(chat); }
    function relativeTime(iso) { return ChatsExtension.relativeTime(iso); }

    function launcherIcon(entry) {
        if (entry.isAskPi)
            return "";
        if (entry.isAppLaunchAction)
            return Quickshell.iconPath(notch.selectedAppEntry.icon, true)
                || Icon.getPath("window-generic");
        if (entry.isCalculatorResult)
            return Icon.getPath("calculator");
        if (entry.isExtensionAction || entry.iconName)
            return Icon.getPath(entry.iconName);
        if (entry.isWifiNetwork)
            return Icon.getPath("wifi/full");
        if (entry.isChatOpenAction)
            return Icon.getPath("chat");
        if (entry.isChatRenameAction)
            return Icon.getPath("rename");
        if (entry.isChatDeleteAction || entry.isChatDeleteConfirm)
            return Icon.getPath("trash");
        if (entry.isNewChat)
            return Icon.getPath("plus");
        if (entry.isChatDeleteCancel)
            return Icon.getPath("pi-back");
        if (entry.isActionPrefix)
            return Icon.getPath("actions");
        return Quickshell.iconPath(entry.icon, true);
    }

    function activateLauncherEntry(entry) {
        if (!entry || entry.isChatError || entry.isChatLoading || entry.isChatEmpty)
            return;
        if (entry.isExtensionAction) {
            const extension = ExtensionRegistry.byId(entry.extensionId);
            if (!extension)
                return;
            const result = extension.activate();
            if (result === "mode") {
                notch.launcherMode = extension.extensionId;
                extension.enter();
                notch.searchQuery = "";
                notch.selectedIndex = 0;
                Qt.callLater(function() { searchInput.forceActiveFocus(); });
            } else if (result === "wallpaper") {
                notch.toggleMenu();
                wallpaperSwitcherRequested();
            } else if (result === "close") {
                notch.toggleMenu();
            }
            return;
        }
        const modeExtension = ExtensionRegistry.forMode(notch.launcherMode);
        if (modeExtension) {
            modeExtension.activateEntry(entry);
            return;
        }
        if (entry.isAskPi) {
            notch.openChat();
            return;
        }
        if (entry.isAppLaunchAction) {
            notch.selectedAppEntry.execute();
            notch.toggleMenu();
            return;
        }
        if (entry.isCalculatorResult) {
            if (Calculator.result) {
                Calculator.copy();
                notch.toggleMenu();
            }
            return;
        }
        if (entry.isActionPrefix)
            notch.openActionSearch();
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
            const modeExtension = ExtensionRegistry.forMode(notch.launcherMode);
            if (modeExtension && typeof modeExtension.cancel === "function")
                modeExtension.cancel();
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
        const modeExtension = ExtensionRegistry.forMode(notch.launcherMode);
        if (modeExtension && typeof modeExtension.cancel === "function")
            modeExtension.cancel();
        notch.launcherMode = "apps";
        if (searchInput.text)
            searchInput.text = "";
        notch.menuClosing = false;
        notch.menuOpening = true;
        notch.menuOpen = true;
        menuAnimationTimer.restart();
    }

    function returnToAppMenu() {
        const modeExtension = ExtensionRegistry.forMode(notch.launcherMode);
        if (modeExtension && typeof modeExtension.cancel === "function")
            modeExtension.cancel();
        notch.launcherMode = "apps";
        notch.searchQuery = "";
        notch.selectedIndex = 0;
        Qt.callLater(function() {
            appListView.positionViewAtBeginning();
            searchInput.forceActiveFocus();
        });
    }

    function newChatSessionId() {
        return "notch-" + Date.now() + "-" + Math.floor(Math.random() * 100000);
    }

    function beginChat(sessionId, fromBrowser) {
        chatExitTimer.stop();
        chatGeometrySettled = false;
        chatProcess.running = false;
        captureProcess.running = false;
        chatCommandAction = "";
        chatCommandProcess.running = false;
        chatCapturing = false;
        chatSession = sessionId;
        chatScroll.followOutput = true;
        chatMessages = [];
        chatToolNotes = [];
        chatAttachments = [];
        chatReply = "";
        chatError = "";
        chatNotice = "";
        chatCommandPicker = "";
        chatCommandIndex = 0;
        chatCommandBusy = false;
        chatDisplayName = "";
        chatBusy = false;
        chatLoading = false;
        chatMode = true;
        chatReturnToBrowser = fromBrowser;
        chatOffsetX = 0;
        chatOffsetY = 0;
        chatInput.clear();
        menuAnimationTimer.restart();
        Qt.callLater(function() { chatInput.forceActiveFocus(); });
    }

    function openChat() {
        const question = searchQuery.trim();
        if (!question || !askPiAvailable)
            return;
        beginChat(newChatSessionId(), false);
        submitChat(question);
    }

    function startNewChat() {
        beginChat(newChatSessionId(), true);
    }

    function openSavedChat(chat) {
        if (!chat || !chat.id)
            return;
        beginChat(String(chat.id), true);
        chatDisplayName = String(chat.name || "");
        chatLoading = true;
        ChatStore.loadChat(String(chat.id));
    }

    function backToChats() {
        leaveChat();
        openChatsMode();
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

    function closeChatCommands() {
        chatCommandPicker = "";
        chatCommandIndex = 0;
        chatInput.clear();
        chatInput.forceActiveFocus();
    }

    function runChatCommand(action, instructions) {
        if (chatCommandBusy)
            return;
        chatCommandBusy = true;
        chatCommandAction = action;
        chatNotice = action === "compact" ? "Compacting older context…" : "";
        chatError = "";
        chatCommandProcess.command = ["python3", Quickshell.shellDir + "/scripts/chat-commands.py",
            action, chatSession, chatModel, chatThinking,
            ...(instructions ? [instructions] : [])];
        chatCommandProcess.running = true;
    }

    function chooseChatCommand(entry, argument) {
        if (!entry || chatCommandBusy)
            return;
        const key = entry.key;
        if (key === "resume" && entry.value) {
            openSavedChat({ id: entry.value, name: entry.displayName });
            return;
        }
        if (key === "model" && entry.value) {
            chatModel = entry.value;
            chatNotice = "Model: " + entry.value;
            closeChatCommands();
            return;
        }
        if (key === "thinking" && entry.value) {
            chatThinking = entry.value;
            chatNotice = "Thinking: " + entry.value;
            closeChatCommands();
            return;
        }
        if (["resume", "model", "thinking", "name", "help"].includes(key)) {
            chatCommandPicker = key;
            chatCommandIndex = 0;
            chatInput.clear();
            if (argument)
                chatInput.text = argument;
            if (key === "resume")
                ChatStore.refresh();
            else if (key === "model") {
                chatModels = [];
                runChatCommand("models");
            }
            chatInput.forceActiveFocus();
            return;
        }
        closeChatCommands();
        if (key === "new")
            startNewChat();
        else if (["compact", "session", "export"].includes(key)) {
            if (chatBusy || chatLoading) {
                chatError = "Wait for the current reply to finish.";
                return;
            }
            runChatCommand(key, key === "compact" ? argument : "");
        } else if (key === "copy") {
            const answers = chatMessages.filter(message => message.role === "assistant" && message.text);
            if (!answers.length)
                chatError = "No answer to copy yet.";
            else {
                chatCommandBusy = true;
                chatCommandAction = "copy";
                chatCommandProcess.command = ["python3", Quickshell.shellDir + "/scripts/chat-commands.py",
                    "copy", answers[answers.length - 1].text];
                chatCommandProcess.running = true;
            }
        } else if (key === "screenshot") {
            if (!chatCapturing) {
                chatCapturing = true;
                captureProcess.running = true;
            }
        } else if (key === "theme")
            Theme.toggle();
        else if (key === "wallpaper") {
            toggleMenu();
            wallpaperSwitcherRequested();
        }
    }

    function acceptChatCommand() {
        if (chatCommandBusy)
            return;
        if (chatCommandPicker === "name") {
            const name = chatInput.text.trim().slice(0, 120);
            if (!name) {
                chatError = "Enter a name for this chat.";
                return;
            }
            chatDisplayName = name;
            closeChatCommands();
            chatCommandBusy = true;
            chatCommandAction = "name";
            chatCommandProcess.command = ["python3", Quickshell.shellDir + "/scripts/chat-commands.py",
                "name", chatSession, name];
            chatCommandProcess.running = true;
            return;
        }
        const entry = chatCommandEntries[chatCommandIndex];
        if (entry) {
            chooseChatCommand(entry);
            return;
        }
        if (!chatCommandPicker) {
            const match = chatInput.text.trim().match(/^\/([a-z-]+)(?:\s+(.+))?$/i);
            if (match) {
                const command = chatCommands.find(item => item.key === match[1].toLowerCase());
                if (command) {
                    if (command.key === "name" && match[2]) {
                        chatInput.text = match[2];
                        chatCommandPicker = "name";
                        acceptChatCommand();
                    } else if (command.key === "thinking" && match[2]
                            && ["off", "minimal", "low", "medium", "high", "xhigh", "max"]
                                .includes(match[2].toLowerCase()))
                        chooseChatCommand({ key: "thinking", value: match[2].toLowerCase() });
                    else
                        chooseChatCommand(command, match[2] || "");
                    return;
                }
            }
        }
        chatError = "No matching command. Type /help to browse.";
    }

    function submitChat(question) {
        const text = question.trim();
        const files = chatAttachments.slice();
        if ((!text && files.length === 0) || chatBusy || chatLoading
                || chatCommandBusy || !chatMode)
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
        chatNotice = "";
        chatBusy = true;
        chatProcess.command = ["python3", Quickshell.shellDir + "/scripts/ask-pi.py",
            chatSession, prompt, chatModel, chatThinking, chatDisplayName];
        chatProcess.running = true;
        chatScroll.followOutput = true;
        Qt.callLater(function() { chatScroll.positionViewAtEnd(); });
    }

    function answerHtml(text, notes) {
        const escape = value => String(value || "").replace(/&/g, "&amp;")
            .replace(/</g, "&lt;").replace(/>/g, "&gt;")
            .replace(/\n/g, "<br/>");
        const tools = notes.length
            ? notes.map(note => {
                let label = String(note.text || "").replace(/\s+/g, " ").trim();
                let time = String(note.time || note.duration || "");
                if (!time) {
                    const match = label.match(/\s+(\d+(?:\.\d+)?(?:ms|s))$/);
                    if (match) {
                        time = match[1];
                        label = label.slice(0, match.index).trimEnd();
                    }
                }
                const failed = !!note.isError || /\s+Failed$/.test(label);
                label = label.replace(/\s+Failed$/, "");
                if (time.endsWith("ms"))
                    time = (Number(time.slice(0, -2)) / 1000).toFixed(1) + "s";
                const maxLabelLength = Math.max(18, Math.min(42,
                    Math.floor((notch.chatWidth - 106) / 6.5) - (failed ? 8 : 0)));
                if (label.length > maxLabelLength)
                    label = label.slice(0, maxLabelLength - 1).trimEnd() + "…";
                return "<span style='white-space:nowrap;color:#9da4b0;font-size:12px'>"
                    + escape(label)
                    + (failed ? " <span style='color:#f4f5f7'>Failed</span>" : "")
                    + (time ? " <span style='color:#f4f5f7'>"
                        + escape(time) + "</span>" : "") + "</span>";
            }).join("<br/>")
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
        chatCommandAction = "";
        chatCommandProcess.running = false;
        chatCapturing = false;
        chatGeometrySettled = false;
        chatMode = false;
        chatLoading = false;
        chatReturnToBrowser = false;
        chatReply = "";
        chatError = "";
        chatMessages = [];
        chatToolNotes = [];
        chatAttachments = [];
        chatSession = "";
        chatCommandPicker = "";
        chatCommandBusy = false;
        chatNotice = "";
        chatInput.clear();
        chatOffsetX = 0;
        chatOffsetY = 0;
    }

    Behavior on chatOffsetX {
        enabled: !chatGeometrySettled
        NumberAnimation { duration: 300; easing.type: Easing.OutCubic }
    }
    Behavior on chatOffsetY {
        enabled: !chatGeometrySettled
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
                            id: event.id, text: event.value + detail,
                            running: true, time: "", isError: false
                        }];
                    } else if (event.type === "tool_end") {
                        const duration = Number(event.durationMs);
                        const time = Number.isFinite(duration)
                            ? (duration / 1000).toFixed(1) + "s" : "";
                        notch.chatToolNotes = notch.chatToolNotes.map(note =>
                            note.id === event.id
                                ? { id: note.id, text: note.text, running: false,
                                    time: time, isError: !!event.isError }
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
        id: chatCommandProcess
        stdout: SplitParser {
            onRead: function(line) {
                if (!notch.chatMode || !notch.chatCommandAction)
                    return;
                try {
                    const result = JSON.parse(line);
                    if (result.error)
                        notch.chatError = result.error;
                    else if (result.items)
                        notch.chatModels = result.items;
                    else if (result.ok && notch.chatCommandAction === "name") {
                        notch.chatNotice = "Named " + result.name;
                        ChatStore.refresh();
                    }
                    else if (result.path)
                        notch.chatNotice = "Saved to " + result.path;
                    else if (result.message)
                        notch.chatNotice = result.message;
                    else if (notch.chatCommandAction === "compact")
                        notch.chatNotice = "Older context compacted.";
                    else if (notch.chatCommandAction === "session" && result.data)
                        notch.chatNotice = result.data.userMessages + " messages · "
                            + result.data.tokens.total + " tokens";
                } catch (error) {
                    console.warn("Invalid chat command response:", error);
                }
            }
        }
        onExited: function(exitCode) {
            if (notch.chatMode && notch.chatCommandAction
                    && exitCode !== 0 && !notch.chatError)
                notch.chatError = "Command failed. Try again.";
            notch.chatCommandAction = "";
            notch.chatCommandBusy = false;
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

    function openChatsMode() {
        notch.launcherMode = ChatsExtension.extensionId;
        ChatsExtension.enter();
        notch.searchQuery = "";
        notch.selectedIndex = 0;
        if (searchInput.text)
            searchInput.text = "";
        Qt.callLater(function() {
            appListView.positionViewAtBeginning();
            searchInput.forceActiveFocus();
        });
    }

    function openChatActions(chat, chatIndex) {
        ChatsExtension.openChatActions(chat,
            Number.isInteger(chatIndex) ? chatIndex : selectedIndex, searchQuery);
        notch.searchQuery = "";
        if (searchInput.text)
            searchInput.text = "";
        notch.selectedIndex = 0;
        Qt.callLater(function() { searchInput.forceActiveFocus(); });
    }

    function closeChatActions() { ChatsExtension.closeChatActions(); }
    function beginRenameChat() { ChatsExtension.beginRename(); }
    function confirmRenameChat() { ChatsExtension.submitInput(searchQuery); }
    function cancelRenameChat() { ChatsExtension.cancelRename(); }
    function beginDeleteChat() { ChatsExtension.beginDelete(); }
    function confirmDeleteChat() { ChatsExtension.confirmDelete(); }
    function cancelChatDelete() { ChatsExtension.cancelDelete(); }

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
            notch.chatGeometrySettled = notch.menuOpen && notch.chatMode;
        }
    }

    Timer {
        id: menuItemEntranceTimer
        interval: 16
        onTriggered: {
            notch.menuItemEntranceRevision++;
            notch.menuItemEntrancePending = false;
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

    Connections {
        target: ChatStore
        function onChatLoaded(id, messages) {
            if (!notch.chatMode || notch.chatSession !== id)
                return;
            notch.chatMessages = messages;
            notch.chatLoading = false;
            chatScroll.followOutput = true;
            Qt.callLater(function() {
                if (notch.chatMode && notch.chatSession === id)
                    chatScroll.positionViewAtEnd();
            });
        }
        function onChatLoadFailed(id, message) {
            if (!notch.chatMode || notch.chatSession !== id)
                return;
            notch.chatLoading = false;
            notch.chatError = message;
        }
        function onChatDeleted(id) {
        }
        function onChatsChanged() {
            if (!notch.chatsMode)
                return;
            notch.selectedIndex = Math.max(0, Math.min(notch.selectedIndex,
                Math.max(0, notch.launcherEntries.length - 1)));
        }
    }

    Connections {
        target: ChatsExtension
        function onOpenChatRequested(chat) {
            if (chat)
                notch.openSavedChat(chat);
            else
                notch.startNewChat();
        }
        function onQueryRequested(text, selectAll) {
            notch.searchQuery = text;
            if (searchInput.text !== text)
                searchInput.text = text;
            if (selectAll)
                searchInput.selectAll();
            searchInput.forceActiveFocus();
        }
        function onSelectionRequested(index) {
            Qt.callLater(function() {
                notch.selectedIndex = Math.max(0, Math.min(index,
                    Math.max(0, notch.launcherEntries.length - 1)));
                appListView.positionViewAtIndex(notch.selectedIndex, ListView.Contain);
                searchInput.forceActiveFocus();
            });
        }
    }

    Connections {
        target: WifiExtension
        function onCloseRequested() { notch.toggleMenu(); }
    }

    Rectangle {
        id: surface
        anchors.horizontalCenter: parent.horizontalCenter
        // Keep the top edge fixed while the notch changes state. The shared
        // position centers the mini states in the reserved top zone.
        y: notch.centeredTopPadding
        Behavior on y {
            enabled: !notch.chatGeometrySettled
            SpringAnimation {
                spring: 9
                damping: 0.75
                mass: 1.6
                epsilon: 0.01
            }
        }
        width: notch.menuOpen || notch.menuOpening
            ? (notch.chatMode ? notch.chatWidth : notch.menuWidth)
            : (notch.osdLayoutState ? 280 : Math.max(132,
                Math.round(idleClock.implicitWidth + 32)))
        Behavior on width {
            enabled: !notch.chatGeometrySettled
            NumberAnimation { duration: 300; easing.type: Easing.OutCubic }
        }
        height: notch.menuOpen || notch.menuOpening
            ? notch.menuHeight : notch.osdHeight
        radius: notch.chatMode ? notch.menuCornerRadius : notch.notchCornerRadius
        Behavior on radius {
            enabled: !notch.chatGeometrySettled
            NumberAnimation { duration: 300; easing.type: Easing.OutCubic }
        }
        color: "#E6000000"
        border.width: 0

        clip: true
        opacity: 1

        Behavior on height {
            enabled: !notch.chatGeometrySettled
            NumberAnimation { duration: 300; easing.type: Easing.OutCubic }
        }

        Column {
            id: launcher
            readonly property bool active: notch.menuOpen && !notch.chatMode
                && (notch.launcherMode === "apps" || notch.appActionsMode
                    || notch.wifiMode || notch.chatsMode || notch.chatActionsMode
                    || notch.chatRenameMode || notch.chatDeleteMode
                    || !!ExtensionRegistry.forMode(notch.launcherMode))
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
            // The long app list keeps its final layout; focused modes reflow
            // with the pill's animated geometry.
            x: Math.round((parent.width - width) / 2)
            y: 14
            width: notch.launcherMode === "apps"
                ? Math.max(0, notch.menuWidth - 24)
                : Math.max(0, parent.width - 24)
            height: notch.launcherMode === "apps"
                ? Math.max(0, notch.menuHeight - 14)
                : Math.max(0, parent.height - 14)
            spacing: Config.space8

            TextInput {
                id: searchInput
                width: parent.width
                height: 34
                leftPadding: 12
                rightPadding: 12
                text: notch.wifiPasswordMode ? WifiExtension.inputText : notch.searchQuery
                color: Theme.textPrimary
                echoMode: notch.wifiPasswordMode && WifiExtension.secureInput
                    ? TextInput.Password : TextInput.Normal
                readOnly: !!ExtensionRegistry.forMode(notch.launcherMode)?.readOnly
                selectionColor: Theme.selection
                clip: true
                focus: launcher.active
                font.family: Config.fontFamily
                font.pixelSize: Math.round(17 * Config.uiScale)
                font.weight: 550
                verticalAlignment: Text.AlignVCenter
                onTextChanged: {
                    const modeExtension = ExtensionRegistry.forMode(notch.launcherMode);
                    if (modeExtension && modeExtension.secureInput)
                        modeExtension.inputText = text;
                    else if (notch.chatDeleteMode)
                        return;
                    else {
                        notch.searchQuery = text;
                        notch.selectedIndex = 0;
                        appListView.positionViewAtBeginning();
                        if (notch.launcherMode === "apps")
                            Calculator.evaluate(text);
                    }
                }
                Keys.onPressed: function(event) {
                    if (notch.chatRenameMode) {
                        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                            ChatsExtension.submitInput(searchInput.text);
                            event.accepted = true;
                        } else if (event.key === Qt.Key_Escape) {
                            ChatsExtension.back();
                            event.accepted = true;
                        }
                        return;
                    }
                    if (notch.chatDeleteMode) {
                        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                            if (notch.launcherEntries.length > 0)
                                notch.activateLauncherEntry(
                                    notch.launcherEntries[notch.selectedIndex]);
                        } else if (event.key === Qt.Key_Escape) {
                            ChatsExtension.back();
                        } else if (event.key === Qt.Key_Down) {
                            notch.moveSelection(1);
                        } else if (event.key === Qt.Key_Up) {
                            notch.moveSelection(-1);
                        }
                        event.accepted = true;
                        return;
                    }
                    if (event.key === Qt.Key_B && (event.modifiers & Qt.ControlModifier)) {
                        if (notch.appActionsMode)
                            notch.closeAppActions();
                        else if (notch.chatActionsMode)
                            notch.closeChatActions();
                        else if (notch.chatsMode)
                            notch.openChatActions(notch.launcherEntries[notch.selectedIndex]);
                        else
                            notch.openAppActions(notch.launcherEntries[notch.selectedIndex]);
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                        const modeExtension = ExtensionRegistry.forMode(notch.launcherMode);
                        if (modeExtension && modeExtension.secureInput)
                            modeExtension.submitInput(searchInput.text);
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
                        const modeExtension = ExtensionRegistry.forMode(notch.launcherMode);
                        if (modeExtension && modeExtension.back()) {
                            // The extension emits its own restored query.
                        } else if (notch.appActionsMode) {
                            notch.closeAppActions();
                        } else if (notch.chatActionsMode) {
                            notch.closeChatActions();
                        } else if (modeExtension) {
                            notch.returnToAppMenu();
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
                    text: notch.searchPlaceholder
                    color: Theme.textQuiet
                    visible: !searchInput.text
                    font: searchInput.font
                }
            }

            Item {
                id: launcherListViewport
                width: launcher.width
                height: Math.max(0, launcher.height - searchInput.height - launcher.spacing)
                clip: true

                Rectangle {
                    id: selectedItemHighlight
                    x: 0
                    y: notch.selectedIndex * (notch.chatsMode ? 48 : 36)
                        - appListView.contentY
                    width: launcherListViewport.width
                    height: notch.chatsMode ? 48 : 36
                    radius: Math.min(height / 2, notch.menuCornerRadius - 12)
                    color: Theme.barHover
                    visible: notch.selectedIndex >= 0
                        && notch.selectedIndex < appListView.count
                    Behavior on y {
                        NumberAnimation {
                            duration: 160
                            easing.type: Easing.OutCubic
                        }
                    }
                }

                ListView {
                    id: appListView
                    anchors.fill: parent
                    clip: true
                    currentIndex: notch.selectedIndex
                    model: ScriptModel {
                        values: notch.launcherEntries
                        onValuesChanged: {
                            if (notch.chatsMode) {
                                Qt.callLater(function() {
                                    if (notch.chatsMode)
                                        appListView.positionViewAtIndex(
                                            notch.selectedIndex, ListView.Contain);
                                });
                                return;
                            }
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
                        id: launcherEntry
                        required property var modelData
                        required property int index
                        width: appListView.width
                        height: notch.chatsMode ? 48 : 36
                            // Keep the highlight concentric with the inset menu edge.
                            radius: Math.min(height / 2, notch.menuCornerRadius - 12)
                            color: launcherMouse.containsMouse || chatRowHover.hovered
                                || chatMoreMouse.containsMouse
                                ? Theme.barHover : "transparent"

                        function playEntrance() {
                            if (!launcher.active)
                                return;
                            entranceAnimation.stop();
                            opacity = 0;
                            scale = 0.96;
                            entranceAnimation.start();
                        }

                        Component.onCompleted: {
                            if (notch.menuItemEntrancePending)
                                playEntrance();
                        }

                        Connections {
                            target: notch
                            function onMenuItemEntranceRevisionChanged() {
                                launcherEntry.playEntrance();
                            }
                        }

                        SequentialAnimation {
                            id: entranceAnimation
                            PauseAnimation {
                                duration: Math.max(0,
                                    Math.min(launcherEntry.index * 26, 208))
                            }
                            ParallelAnimation {
                                NumberAnimation {
                                    target: launcherEntry
                                    property: "opacity"
                                    from: 0
                                    to: 1
                                    duration: 160
                                    easing.type: Easing.OutCubic
                                }
                                NumberAnimation {
                                    target: launcherEntry
                                    property: "scale"
                                    from: 0.96
                                    to: 1
                                    duration: 160
                                    easing.type: Easing.OutCubic
                                }
                            }
                        }

                    Row {
                        visible: !notch.chatsMode
                        anchors.fill: parent
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        spacing: Config.space10

                        Text {
                            visible: !!modelData.isCalculatorResult
                            width: visible ? 20 : 0
                            height: parent.height
                            Image {
                                anchors.centerIn: parent
                                width: 16
                                height: 16
                                source: Icon.getPath("equal")
                                sourceSize: Qt.size(16, 16)
                                fillMode: Image.PreserveAspectFit
                                smooth: true
                            }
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
                            Image {
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                width: 16
                                height: 16
                                source: Icon.getPath("check")
                                sourceSize: Qt.size(16, 16)
                                fillMode: Image.PreserveAspectFit
                                smooth: true
                            }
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

                    Item {
                        visible: notch.chatsMode
                        anchors.fill: parent

                        Rectangle {
                            visible: !!modelData.isChat
                            x: 8
                            anchors.verticalCenter: parent.verticalCenter
                            width: 22
                            height: 22
                            radius: 11
                            color: Theme.barHover
                            Text {
                                anchors.centerIn: parent
                                text: "Pi"
                                color: Theme.notchText
                                font.family: Config.fontFamily
                                font.pixelSize: Math.round(11 * Config.uiScale)
                                font.weight: 600
                            }
                        }

                        Image {
                            visible: !!modelData.isNewChat
                            x: 9
                            anchors.verticalCenter: parent.verticalCenter
                            width: 20
                            height: 20
                            source: Icon.getPath("plus")
                            fillMode: Image.PreserveAspectFit
                            smooth: true
                        }

                        Column {
                            visible: !!modelData.isChat
                            anchors {
                                left: parent.left
                                leftMargin: 38
                                right: parent.right
                                rightMargin: 84
                                verticalCenter: parent.verticalCenter
                            }
                            spacing: 1
                            Text {
                                width: parent.width
                                text: notch.chatTitle(modelData)
                                color: Theme.textPrimary
                                elide: Text.ElideRight
                                font.family: Config.fontFamily
                                font.pixelSize: Math.round(15 * Config.uiScale)
                                font.weight: 550
                            }
                            Text {
                                width: parent.width
                                text: notch.chatSubtitle(modelData)
                                color: Theme.textQuiet
                                elide: Text.ElideRight
                                font.family: Config.fontFamily
                                font.pixelSize: Math.round(12 * Config.uiScale)
                                font.weight: 550
                            }
                        }

                        Text {
                            visible: !modelData.isChat
                            anchors {
                                left: parent.left
                                leftMargin: modelData.isNewChat ? 38 : 10
                                right: parent.right
                                rightMargin: 10
                                verticalCenter: parent.verticalCenter
                            }
                            text: String(modelData.name || "")
                            color: modelData.isChatError ? Theme.danger
                                : (modelData.isChatLoading || modelData.isChatEmpty
                                    ? Theme.textQuiet : Theme.textPrimary)
                            elide: Text.ElideRight
                            font.family: Config.fontFamily
                            font.pixelSize: Math.round((modelData.isChatError ? 13 : 15)
                                * Config.uiScale)
                            font.weight: 550
                        }

                        Text {
                            visible: !!modelData.isChat
                            anchors {
                                right: parent.right
                                rightMargin: 34
                                top: parent.top
                                topMargin: 9
                            }
                            text: notch.relativeTime(modelData.updated)
                            color: Theme.textQuiet
                            font.family: Config.fontFamily
                            font.pixelSize: Math.round(11 * Config.uiScale)
                            font.weight: 550
                        }
                    }

                            Keys.onPressed: function(event) {
                                if (event.key === Qt.Key_B
                                        && (event.modifiers & Qt.ControlModifier)) {
                                    if (notch.appActionsMode)
                                        notch.closeAppActions();
                                    else if (notch.chatActionsMode)
                                        notch.closeChatActions();
                                    else if (notch.chatsMode)
                                        notch.openChatActions(modelData, index);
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
                                    else if (notch.chatActionsMode)
                                        notch.closeChatActions();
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

                            HoverHandler {
                                id: chatRowHover
                                enabled: notch.chatsMode && !!modelData.isChat
                            }

                            Rectangle {
                                visible: notch.chatsMode && !!modelData.isChat
                                    && opacity > 0
                                anchors {
                                    right: parent.right
                                    rightMargin: 6
                                    verticalCenter: parent.verticalCenter
                                }
                                width: 24
                                height: 24
                                radius: 12
                                color: chatMoreMouse.containsMouse
                                    ? Theme.barHover : "transparent"
                                opacity: launcherMouse.containsMouse
                                    || chatRowHover.hovered
                                    || chatMoreMouse.containsMouse
                                    || index === notch.selectedIndex ? 1 : 0
                                Behavior on opacity {
                                    NumberAnimation { duration: 120 }
                                }
                                Image {
                                    anchors.centerIn: parent
                                    width: 18
                                    height: 18
                                    source: Icon.getPath("more_horiz")
                                    sourceSize: Qt.size(18, 18)
                                    fillMode: Image.PreserveAspectFit
                                    smooth: true
                                }
                                MouseArea {
                                    id: chatMoreMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: notch.openChatActions(modelData, index)
                                }
                            }
                    }
                }

            }
        }

        Item {
            id: chatLayer
            // Let the conversation layout follow the expanding and shrinking
            // surface just like the other menu modes.
            x: 0
            y: 0
            width: parent.width
            height: parent.height
            visible: notch.chatMode && opacity > 0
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
                    Image {
                        anchors.centerIn: parent
                        visible: backIcon.status !== Image.Ready
                        width: 18
                        height: 18
                        source: Icon.getPath("pi-back")
                        sourceSize: Qt.size(18, 18)
                        fillMode: Image.PreserveAspectFit
                        smooth: true
                    }
                    MouseArea {
                        id: backMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: notch.chatReturnToBrowser
                            ? notch.backToChats() : notch.toggleMenu()
                    }
                }

                Item {
                    id: chatDragArea
                    anchors { left: backButton.right; right: parent.right; top: parent.top; bottom: parent.bottom }
                    DragHandler {
                        enabled: notch.chatGeometrySettled
                        target: null
                        cursorShape: Qt.OpenHandCursor

                        function pointerPosition() {
                            // Global fields are not exposed by this Quickshell DragHandler.
                            return chatDragArea.mapToGlobal(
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
                property bool followOutput: true
                onContentHeightChanged: {
                    if (!followOutput)
                        return;
                    Qt.callLater(function() {
                        if (chatScroll.followOutput)
                            chatScroll.positionViewAtEnd();
                    });
                }
                onMovementStarted: followOutput = false
                onMovementEnded: followOutput = contentY + height >= contentHeight - 4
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
                            visible: !!notch.chatNotice && !notch.chatError
                            width: parent.width
                            text: notch.chatNotice
                            color: Theme.textMuted
                            wrapMode: Text.WrapAnywhere
                            font.family: Config.fontFamily
                            font.pixelSize: Math.round(12 * Config.uiScale)
                        }

                        Text {
                            visible: notch.chatLoading
                            width: parent.width
                            text: "Loading chat…"
                            color: Theme.textQuiet
                            font.family: Config.fontFamily
                            font.pixelSize: Math.round(15 * Config.uiScale)
                            font.weight: 550
                        }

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
                            visible: notch.chatBusy && !notch.chatReply
                                && !notch.chatError && !notch.chatLoading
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
                                Image {
                                    anchors.centerIn: parent
                                    width: 12
                                    height: 12
                                    source: Icon.getPath("close")
                                    sourceSize: Qt.size(12, 12)
                                    fillMode: Image.PreserveAspectFit
                                    smooth: true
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
                readonly property bool hasDraft: (!!chatInput.text.trim() && !notch.chatCommandOpen)
                    || notch.chatAttachments.length > 0
                property real sendInset: (hasDraft || notch.chatBusy || notch.chatCommandOpen)
                    && !notch.chatLoading ? 44 : 0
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
                height: inputRow.height + commandPanel.height
                radius: Math.max(0, surface.radius - 10)
                clip: true
                gradient: Gradient {
                    GradientStop { position: 0; color: Qt.rgba(1, 1, 1, 0.10) }
                    GradientStop { position: 1; color: Qt.rgba(1, 1, 1, 0.02) }
                }

                Item {
                    id: commandPanel
                    width: parent.width
                    height: notch.chatCommandOpen
                        ? Math.min(5, Math.max(1, notch.chatCommandEntries.length)) * 36 + 34 : 0
                    clip: true
                    Behavior on height {
                        NumberAnimation { duration: 210; easing.type: Easing.OutCubic }
                    }

                    Text {
                        id: commandHeading
                        anchors { top: parent.top; left: parent.left; right: parent.right
                            topMargin: 10; leftMargin: 15; rightMargin: 15 }
                        text: notch.chatCommandPicker === "resume" ? "Saved chats"
                            : notch.chatCommandPicker === "model" ? "Models"
                            : notch.chatCommandPicker === "thinking" ? "Thinking level"
                            : notch.chatCommandPicker === "name" ? "Name this chat · Enter to save"
                            : notch.chatCommandPicker === "help" ? "Chat commands"
                            : "Commands"
                        color: Theme.textMuted
                        font.family: Config.fontFamily
                        font.pixelSize: Math.round(11 * Config.uiScale)
                        font.weight: 600
                    }
                    ListView {
                        id: commandList
                        anchors { top: commandHeading.bottom; bottom: parent.bottom
                            left: parent.left; right: parent.right; topMargin: 8; bottomMargin: 4 }
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        model: ScriptModel { values: notch.chatCommandEntries }
                        delegate: Rectangle {
                            required property var modelData
                            required property int index
                            width: commandList.width
                            height: 36
                            radius: 9
                            color: index === notch.chatCommandIndex ? Theme.barHover : "transparent"
                            Text {
                                anchors { left: parent.left; verticalCenter: parent.verticalCenter
                                    leftMargin: 15 }
                                width: Math.min(155, parent.width * 0.46)
                                text: modelData.name
                                elide: Text.ElideRight
                                color: Theme.notchText
                                font.family: Config.fontFamily
                                font.pixelSize: Math.round(13 * Config.uiScale)
                                font.weight: 600
                            }
                            Text {
                                anchors { right: parent.right; verticalCenter: parent.verticalCenter
                                    rightMargin: 15 }
                                width: parent.width * 0.46
                                horizontalAlignment: Text.AlignRight
                                text: modelData.detail
                                elide: Text.ElideRight
                                color: Theme.textMuted
                                font.family: Config.fontFamily
                                font.pixelSize: Math.round(11 * Config.uiScale)
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: notch.chooseChatCommand(modelData)
                            }
                        }
                    }
                    Text {
                        anchors { top: commandHeading.bottom; left: parent.left
                            leftMargin: 15; topMargin: 9 }
                        visible: notch.chatCommandEntries.length === 0
                        text: notch.chatCommandPicker === "name" ? "Give this conversation a name"
                            : notch.chatCommandBusy || (notch.chatCommandPicker === "resume" && ChatStore.refreshing)
                                ? "Loading…"
                            : notch.chatCommandPicker === "resume" && ChatStore.error
                                ? ChatStore.error : "No matches"
                        color: Theme.textMuted
                        font.family: Config.fontFamily
                        font.pixelSize: Math.round(12 * Config.uiScale)
                    }
                }

                Item {
                    id: inputRow
                    anchors.bottom: parent.bottom
                    width: parent.width
                    height: Math.max(40, Math.min(96, chatInput.contentHeight + 16))
                }

                Flickable {
                    id: chatInputScroll
                    anchors {
                        left: parent.left
                        right: screenshotButton.left
                        top: inputRow.top
                        bottom: inputRow.bottom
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
                        onTextChanged: {
                            notch.chatCommandIndex = 0;
                            if (notch.chatCommandOpen) {
                                commandList.positionViewAtBeginning();
                                if (notch.chatError === "No matching command. Type /help to browse.")
                                    notch.chatError = "";
                            }
                        }
                        onCursorRectangleChanged: {
                            chatInputScroll.contentY = Math.max(0, Math.min(
                                chatInputScroll.contentHeight - chatInputScroll.height,
                                cursorRectangle.y + cursorRectangle.height - chatInputScroll.height));
                        }
                        Keys.onPressed: function(event) {
                            if (notch.chatCommandOpen
                                    && (event.key === Qt.Key_Up || event.key === Qt.Key_Down)) {
                                const last = notch.chatCommandEntries.length - 1;
                                if (last >= 0) {
                                    notch.chatCommandIndex = Math.max(0, Math.min(last,
                                        notch.chatCommandIndex + (event.key === Qt.Key_Down ? 1 : -1)));
                                    commandList.positionViewAtIndex(notch.chatCommandIndex, ListView.Contain);
                                }
                                event.accepted = true;
                            } else if (notch.chatCommandOpen && event.key === Qt.Key_Tab) {
                                notch.acceptChatCommand();
                                event.accepted = true;
                            } else if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
                                    && !(event.modifiers & Qt.ShiftModifier)) {
                                if (notch.chatCommandOpen)
                                    notch.acceptChatCommand();
                                else {
                                    const question = chatInput.text;
                                    if (!notch.chatBusy && !notch.chatLoading
                                            && !notch.chatCommandBusy
                                            && (question.trim() || notch.chatAttachments.length)) {
                                        chatInput.clear();
                                        notch.submitChat(question);
                                    }
                                }
                                event.accepted = true;
                            } else if (event.key === Qt.Key_Escape) {
                                if (notch.chatCommandOpen)
                                    notch.closeChatCommands();
                                else if (notch.chatBusy)
                                    notch.cancelChat();
                                else if (notch.chatReturnToBrowser)
                                    notch.backToChats();
                                else
                                    notch.toggleMenu();
                                event.accepted = true;
                            }
                        }
                        Text {
                            anchors.left: parent.left
                            anchors.top: parent.top
                            text: notch.chatCommandPicker === "name" ? "Chat name"
                                : notch.chatCommandPicker ? "Search " + notch.chatCommandPicker
                                : "Ask Pi"
                            color: Theme.notchText
                            visible: !chatInput.text
                            font: chatInput.font
                        }
                    }
                }

                Rectangle {
                    id: screenshotButton
                    anchors { right: parent.right; rightMargin: 6; verticalCenter: inputRow.verticalCenter }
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
                            if (notch.chatCommandOpen)
                                notch.closeChatCommands();
                            notch.chatCapturing = true;
                            notch.chatError = "";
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
                }
                y: chatComposer.y + chatComposer.height - (inputRow.height + height) / 2
                width: 36
                height: 36
                radius: 18
                color: Theme.notchText
                opacity: (chatComposer.hasDraft || notch.chatBusy || notch.chatCommandOpen)
                    && !notch.chatLoading ? 1 : 0
                scale: (chatComposer.hasDraft || notch.chatBusy || notch.chatCommandOpen)
                    && !notch.chatLoading ? 1 : 0.7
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
                    visible: (!notch.chatBusy || notch.chatCommandOpen) && status === Image.Ready
                }
                Image {
                    anchors.centerIn: parent
                    visible: (!notch.chatBusy || notch.chatCommandOpen) && sendIcon.status !== Image.Ready
                    width: 16
                    height: 16
                    source: Icon.getPath("pi-send")
                    sourceSize: Qt.size(16, 16)
                    fillMode: Image.PreserveAspectFit
                    smooth: true
                }
                Rectangle {
                    anchors.centerIn: parent
                    width: 10
                    height: 10
                    radius: 2
                    color: Theme.panelSurface
                    visible: notch.chatBusy && !notch.chatCommandOpen
                }
                MouseArea {
                    anchors.fill: parent
                    enabled: !notch.chatLoading && !notch.chatCommandBusy
                        && (notch.chatBusy || chatComposer.hasDraft || notch.chatCommandOpen)
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (notch.chatLoading)
                            return;
                        if (notch.chatCommandOpen)
                            notch.acceptChatCommand();
                        else if (notch.chatBusy)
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

        NotchOsd { mode: "volume" }
        NotchOsd { mode: "brightness" }
    }

    // Keep the idle clock layer aligned to the animated surface so its
    // contents follow the same geometry transition as OSDs and menus.
    Item {
        id: idleClockLayer
        x: surface.x
        y: surface.y
        width: surface.width
        height: surface.height
        z: 2
        visible: !notch.menuState && opacity > 0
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
