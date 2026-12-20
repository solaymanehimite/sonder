pragma Singleton

import Quickshell
import QtQuick

import qs.src.extensions

// Ordered list of launcher actions. Each extension is a singleton exposing
// the action metadata (extensionId, title, actionName, actionIconName,
// keywords) plus, for extensions with a mode: hasMode, entries(query),
// activateEntry(entry), placeholder, busy/busyLabel and the optional hooks
// activate, enter, cancel, back, submitInput, contextAction.
Singleton {
    id: registry

    readonly property var all: [
        WallpaperExtension,
        WifiExtension,
        BluetoothExtension,
        ChatsExtension,
        ThemeExtension
    ]

    signal closeMenuRequested()

    function requestClose() {
        registry.closeMenuRequested();
    }

    function byId(extensionId) {
        for (let i = 0; i < all.length; i++) {
            const extension = all[i];
            if (extension && extension.extensionId === extensionId)
                return extension;
        }
        return null;
    }

    function forMode(mode) {
        for (let i = 0; i < all.length; i++) {
            const extension = all[i];
            if (!extension || !extension.hasMode)
                continue;
            if (extension.extensionId === mode)
                return extension;
        }
        return null;
    }

    function actionEntries(actionQuery) {
        const query = String(actionQuery || "").trim().toLowerCase();
        const result = [];
        for (let i = 0; i < all.length; i++) {
            const extension = all[i];
            if (!extension || extension.visible === false)
                continue;
            const entry = {
                name: String(extension.actionName || extension.title
                    || extension.extensionId),
                iconName: extension.actionIconName || "",
                isExtensionAction: true,
                extensionId: extension.extensionId
            };
            const haystack = [entry.name, extension.title,
                ...(extension.keywords || [])]
                .filter(Boolean).join(" ").toLowerCase();
            if (query && !haystack.includes(query))
                continue;
            result.push(entry);
        }
        return result;
    }
}
