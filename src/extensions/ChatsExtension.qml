pragma Singleton

import Quickshell
import QtQuick

import qs.src.services

// Chats mode: saved Pi chats, chat actions (open/rename/delete) and the
// rename/delete prompts. Opening an actual conversation is handed back to
// Notch through openChatRequested because the chat layer lives there.
Singleton {
    id: extension

    readonly property string extensionId: "chats"
    readonly property string title: "Chats"
    readonly property bool hasMode: true
    readonly property string actionName: "Chats"
    readonly property string actionIconName: "chat"
    readonly property var keywords: ["chat", "chats", "pi", "ai", "assistant",
        "conversation", "conversations"]

    // chats -> saved chat list; actions -> per-chat actions;
    // rename / delete -> prompts handled through the launcher search field.
    property string view: "chats"
    property string selectedChatId: ""
    property int previousIndex: 0
    property string previousQuery: ""

    signal openChatRequested(var chat)
    signal queryRequested(string text, bool selectAll)
    signal selectionRequested(int index)

    readonly property bool busy: false
    readonly property string busyLabel: ""
    readonly property bool secureInput: false
    readonly property bool readOnly: view === "delete"
    readonly property string rowStyle: view === "chats" ? "chats" : ""
    readonly property int rowHeight: view === "chats" ? 48 : 36
    readonly property var selectedChat: {
        if (!extension.selectedChatId)
            return null;
        return ChatStore.chats.find(chat => chat.id === extension.selectedChatId) || null;
    }
    readonly property string placeholder: {
        if (extension.view === "rename")
            return "Name for " + extension.chatTitle(extension.selectedChat);
        if (extension.view === "actions")
            return "Actions for " + extension.chatTitle(extension.selectedChat);
        if (extension.view === "delete")
            return "Delete chat?";
        return "Search chats";
    }

    function chatTitle(chat) {
        if (!chat)
            return "Untitled chat";
        const title = String(chat.name || chat.preview || "Untitled chat")
            .replace(/\s+/g, " ").trim();
        return title || "Untitled chat";
    }

    function chatSubtitle(chat) {
        if (!chat)
            return "";
        if (chat.name && chat.preview)
            return String(chat.preview).replace(/\s+/g, " ").trim();
        const count = Number(chat.messageCount) || 0;
        if (count <= 0)
            return "No messages yet";
        return count + (count === 1 ? " message" : " messages");
    }

    function relativeTime(iso) {
        const then = Date.parse(iso || "");
        if (!Number.isFinite(then))
            return "";
        const diff = Math.max(0, Date.now() - then);
        const minutes = Math.floor(diff / 60000);
        if (minutes < 1)
            return "now";
        if (minutes < 60)
            return minutes + "m";
        const hours = Math.floor(minutes / 60);
        if (hours < 24)
            return hours + "h";
        const days = Math.floor(hours / 24);
        if (days < 7)
            return days + "d";
        return Qt.formatDate(new Date(then), "MMM d");
    }

    function entries(query) {
        if (extension.view === "rename")
            return [];
        if (extension.view === "delete") {
            const title = extension.chatTitle(extension.selectedChat);
            return [{
                name: "Delete \"" + title + "\"",
                isChatDeleteConfirm: true,
                iconName: "trash"
            }, {
                name: "Cancel",
                isChatDeleteCancel: true,
                iconName: "pi-back"
            }];
        }
        if (extension.view === "actions") {
            if (!extension.selectedChat)
                return [];
            const actions = [{
                name: "Open chat",
                isChatOpenAction: true,
                iconName: "chat"
            }, {
                name: "Rename chat",
                isChatRenameAction: true,
                iconName: "rename"
            }, {
                name: "Delete chat",
                isChatDeleteAction: true,
                iconName: "trash"
            }];
            return actions.filter(action => !query
                || action.name.toLowerCase().includes(query));
        }
        const chats = ChatStore.chats
            .filter(chat => !query
                || extension.chatTitle(chat).toLowerCase().includes(query)
                || String(chat.preview || "").toLowerCase().includes(query))
            .map(chat => Object.assign({}, chat, { isChat: true }));
        const result = [];
        if (!query || "new chat".includes(query))
            result.push({ name: "New chat", isNewChat: true, iconName: "plus" });
        if (ChatStore.refreshing && chats.length === 0)
            result.push({ name: "Loading chats…", isChatLoading: true });
        result.push(...chats);
        if (ChatStore.error)
            result.push({ name: ChatStore.error, isChatError: true });
        if (result.length === 0)
            result.push({ name: "No chats found", isChatEmpty: true });
        return result;
    }

    function activate() {
        return "mode";
    }

    function activateEntry(entry) {
        if (!entry || entry.isChatError || entry.isChatLoading || entry.isChatEmpty)
            return;
        if (entry.isNewChat) {
            extension.openChatRequested(null);
            return;
        }
        if (entry.isChat) {
            extension.openChatRequested(entry);
            return;
        }
        if (entry.isChatOpenAction) {
            extension.openChatRequested(extension.selectedChat);
            return;
        }
        if (entry.isChatRenameAction) {
            extension.beginRename();
            return;
        }
        if (entry.isChatDeleteAction) {
            extension.beginDelete();
            return;
        }
        if (entry.isChatDeleteConfirm) {
            extension.confirmDelete();
            return;
        }
        if (entry.isChatDeleteCancel) {
            extension.cancelDelete();
            return;
        }
    }

    function enter() {
        extension.view = "chats";
        extension.selectedChatId = "";
        extension.previousIndex = 0;
        extension.previousQuery = "";
        ChatStore.error = "";
        ChatStore.refresh();
    }

    function cancel() {
        extension.view = "chats";
        extension.selectedChatId = "";
    }

    function openChatActions(entry, index, query) {
        if (!entry || !entry.id)
            return;
        extension.previousIndex = Number.isInteger(index) ? index : 0;
        extension.previousQuery = String(query || "");
        extension.selectedChatId = String(entry.id);
        extension.view = "actions";
        extension.queryRequested("", false);
    }

    function closeChatActions() {
        extension.view = "chats";
        extension.queryRequested(extension.previousQuery, false);
        extension.selectionRequested(extension.previousIndex);
    }

    function beginRename() {
        if (!extension.selectedChat)
            return;
        extension.view = "rename";
        const name = extension.selectedChat.name
            ? String(extension.selectedChat.name) : "";
        extension.queryRequested(name, true);
    }

    function cancelRename() {
        extension.view = "actions";
        extension.queryRequested("", false);
    }

    function beginDelete() {
        if (!extension.selectedChat)
            return;
        extension.view = "delete";
        extension.queryRequested("", false);
    }

    function confirmDelete() {
        if (!extension.selectedChatId)
            return;
        ChatStore.deleteChat(extension.selectedChatId);
        extension.selectedChatId = "";
        extension.view = "chats";
        extension.queryRequested("", false);
        extension.selectionRequested(extension.previousIndex);
    }

    function cancelDelete() {
        extension.view = "actions";
        extension.queryRequested("", false);
    }

    function submitInput(text) {
        if (extension.view !== "rename")
            return false;
        const name = String(text || "").trim().slice(0, 120);
        if (!name || !extension.selectedChatId)
            return true;
        ChatStore.renameChat(extension.selectedChatId, name);
        extension.view = "chats";
        extension.queryRequested("", false);
        extension.selectionRequested(extension.previousIndex);
        return true;
    }

    function back() {
        if (extension.view === "rename") {
            extension.cancelRename();
            return true;
        }
        if (extension.view === "delete") {
            extension.cancelDelete();
            return true;
        }
        if (extension.view === "actions") {
            extension.closeChatActions();
            return true;
        }
        return false;
    }

    function contextAction(entry, index, query) {
        if (extension.view === "chats") {
            extension.openChatActions(entry, index, query);
            return true;
        }
        if (extension.view === "actions") {
            extension.closeChatActions();
            return true;
        }
        return false;
    }

    Connections {
        target: ChatStore
        function onChatDeleted(id) {
            if (extension.selectedChatId === id)
                extension.selectedChatId = "";
        }
    }
}
