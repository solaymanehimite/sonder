pragma Singleton

import Quickshell
import Quickshell.Io
import QtQuick

// Reads and mutates the private Pi sessions used by the notch chat UI.
Singleton {
    id: store

    readonly property string scriptPath: Quickshell.shellDir + "/scripts/notch-chats.py"
    property var chats: []
    property bool refreshing: false
    property string error: ""
    property bool refreshPending: false
    property string pendingLoadId: ""
    property string runningLoadId: ""
    property string pendingRenameId: ""
    property string pendingRenameName: ""
    property string runningRenameId: ""
    property string runningRenameName: ""
    property string pendingDeleteId: ""
    property string runningDeleteId: ""

    signal chatLoaded(string id, var messages)
    signal chatLoadFailed(string id, string message)
    signal chatRenamed(string id, string name)
    signal chatDeleted(string id)

    function errorFrom(output, fallback) {
        try {
            const parsed = JSON.parse(output || "");
            if (parsed && parsed.error)
                return String(parsed.error);
        } catch (error) {
            // Fall through to the caller's friendlier message.
        }
        return fallback;
    }

    function refresh() {
        if (listProcess.running) {
            refreshPending = true;
            return;
        }
        refreshing = true;
        listProcess.running = true;
    }

    function loadChat(id) {
        if (!id)
            return;
        pendingLoadId = id;
        if (loadProcess.running) {
            runningLoadId = "";
            loadProcess.running = false;
            loadTimer.restart();
            return;
        }
        startLoad();
    }

    function startLoad() {
        if (!pendingLoadId)
            return;
        if (loadProcess.running) {
            loadTimer.restart();
            return;
        }
        runningLoadId = pendingLoadId;
        pendingLoadId = "";
        loadProcess.command = ["python3", scriptPath, "load", runningLoadId];
        loadProcess.running = true;
    }

    function renameChat(id, name) {
        if (!id)
            return;
        pendingRenameId = id;
        pendingRenameName = String(name || "").replace(/[\r\n]+/g, " ")
            .trim().slice(0, 120);
        if (renameProcess.running) {
            runningRenameId = "";
            renameProcess.running = false;
            renameTimer.restart();
            return;
        }
        startRename();
    }

    function startRename() {
        if (!pendingRenameId)
            return;
        if (renameProcess.running) {
            renameTimer.restart();
            return;
        }
        runningRenameId = pendingRenameId;
        runningRenameName = pendingRenameName;
        pendingRenameId = "";
        renameProcess.command = ["python3", scriptPath, "rename",
            runningRenameId, runningRenameName];
        renameProcess.running = true;
    }

    function deleteChat(id) {
        if (!id)
            return;
        pendingDeleteId = id;
        if (deleteProcess.running) {
            runningDeleteId = "";
            deleteProcess.running = false;
            deleteTimer.restart();
            return;
        }
        startDelete();
    }

    function startDelete() {
        if (!pendingDeleteId)
            return;
        if (deleteProcess.running) {
            deleteTimer.restart();
            return;
        }
        runningDeleteId = pendingDeleteId;
        pendingDeleteId = "";
        deleteProcess.command = ["python3", scriptPath, "delete", runningDeleteId];
        deleteProcess.running = true;
    }

    Process {
        id: listProcess
        command: ["python3", store.scriptPath, "list"]
        stdout: StdioCollector {
            id: listOutput
        }
        onExited: function(exitCode) {
            store.refreshing = false;
            if (exitCode !== 0) {
                store.error = store.errorFrom(listOutput.text,
                    "Couldn't load chats.");
            } else {
                try {
                    const parsed = JSON.parse(listOutput.text || "[]");
                    if (!Array.isArray(parsed))
                        throw new Error("Invalid chat list");
                    store.chats = parsed;
                    store.error = "";
                } catch (error) {
                    store.error = "Couldn't read chats.";
                    console.warn("Invalid chat list:", error);
                }
            }
            if (store.refreshPending) {
                store.refreshPending = false;
                store.refresh();
            }
        }
    }

    Timer {
        id: loadTimer
        interval: 60
        onTriggered: store.startLoad()
    }

    Process {
        id: loadProcess
        command: ["python3", store.scriptPath, "list"]
        stdout: StdioCollector {
            id: loadOutput
        }
        onExited: function(exitCode) {
            const id = store.runningLoadId;
            store.runningLoadId = "";
            if (!id)
                return;
            if (exitCode !== 0) {
                store.chatLoadFailed(id, store.errorFrom(loadOutput.text,
                    "Couldn't load this chat."));
                return;
            }
            try {
                const parsed = JSON.parse(loadOutput.text || "{}");
                if (!Array.isArray(parsed.messages))
                    throw new Error("Invalid chat");
                store.chatLoaded(id, parsed.messages);
            } catch (error) {
                console.warn("Invalid chat contents:", error);
                store.chatLoadFailed(id, "Couldn't read this chat.");
            }
        }
    }

    Timer {
        id: renameTimer
        interval: 60
        onTriggered: store.startRename()
    }

    Process {
        id: renameProcess
        command: ["python3", store.scriptPath, "list"]
        stdout: StdioCollector {
            id: renameOutput
        }
        onExited: function(exitCode) {
            const id = store.runningRenameId;
            const name = store.runningRenameName;
            store.runningRenameId = "";
            if (!id)
                return;
            if (exitCode !== 0) {
                store.error = store.errorFrom(renameOutput.text,
                    "Couldn't rename this chat.");
                return;
            }
            store.chats = store.chats.map(chat => chat.id === id
                ? Object.assign({}, chat, { name: name }) : chat);
            store.error = "";
            store.chatRenamed(id, name);
        }
    }

    Timer {
        id: deleteTimer
        interval: 60
        onTriggered: store.startDelete()
    }

    Process {
        id: deleteProcess
        command: ["python3", store.scriptPath, "list"]
        stdout: StdioCollector {
            id: deleteOutput
        }
        onExited: function(exitCode) {
            const id = store.runningDeleteId;
            store.runningDeleteId = "";
            if (!id)
                return;
            if (exitCode !== 0) {
                store.error = store.errorFrom(deleteOutput.text,
                    "Couldn't delete this chat.");
                return;
            }
            store.chats = store.chats.filter(chat => chat.id !== id);
            store.error = "";
            store.chatDeleted(id);
        }
    }
}
