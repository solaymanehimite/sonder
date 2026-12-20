pragma Singleton

import Quickshell
import Quickshell.Bluetooth
import QtQuick

// Bluetooth launcher mode: adapter power, discovery, pairing and device
// connect/disconnect actions, rendered by the shared extension-mode list.
Singleton {
    id: extension

    readonly property string extensionId: "bluetooth"
    readonly property string title: "Bluetooth"
    readonly property bool hasMode: true
    readonly property string actionName: "Bluetooth"
    readonly property string actionIconName: adapter && adapter.enabled
        ? "bluetooth/on" : "bluetooth/off"
    readonly property var keywords: ["bluetooth", "bluetooth", "devices",
        "pair", "headphones", "buds", "speaker", "wireless"]

    readonly property var adapter: Bluetooth.defaultAdapter
    readonly property int rowHeight: 36
    property bool busy: false
    readonly property string busyLabel: "Searching for Bluetooth devices"
    readonly property string placeholder: "Search Bluetooth devices"

    property bool startedDiscovery: false

    function activate() {
        return "mode";
    }

    function entries(query) {
        const text = String(query || "").trim().toLowerCase();
        const result = [];
        const currentAdapter = extension.adapter;
        if (!currentAdapter) {
            if (!text || "bluetooth unavailable".includes(text))
                result.push({
                    name: "Bluetooth is unavailable",
                    isBluetoothInfo: true,
                    iconName: "bluetooth/off"
                });
            return result;
        }

        const toggleName = currentAdapter.enabled
            ? "Turn Bluetooth off" : "Turn Bluetooth on";
        if (!text || toggleName.toLowerCase().includes(text)
                || "bluetooth adapter power".includes(text)) {
            result.push({
                name: toggleName,
                isBluetoothToggle: true,
                iconName: currentAdapter.enabled ? "bluetooth/off" : "bluetooth/on"
            });
        }
        if (!currentAdapter.enabled) {
            if (!text || "bluetooth is off enable".includes(text))
                result.push({ name: "Bluetooth is off", isBluetoothInfo: true,
                    iconName: "bluetooth/off" });
            return result;
        }
        if (extension.busy) {
            result.push({ name: extension.busyLabel + "…",
                isBluetoothInfo: true, iconName: "bluetooth/on" });
            return result;
        }

        const devices = currentAdapter.devices.values || [];
        const ordered = devices.slice().sort((a, b) => {
            if (!!a.connected !== !!b.connected)
                return a.connected ? -1 : 1;
            if (!!a.paired !== !!b.paired)
                return a.paired ? -1 : 1;
            return String(a.name || a.deviceName || a.address)
                .localeCompare(String(b.name || b.deviceName || b.address));
        });
        for (const device of ordered) {
            const name = String(device.name || device.deviceName || device.address
                || "Unknown device");
            if (text && !name.toLowerCase().includes(text))
                continue;
            const description = device.connected ? "Connected · click to disconnect"
                : (device.pairing ? "Pairing…"
                    : (device.paired ? "Paired · click to connect" : "Click to pair"));
            result.push({
                name: name,
                description: description,
                address: device.address,
                isBluetoothDevice: true,
                connected: !!device.connected,
                paired: !!device.paired,
                iconName: device.connected ? "bluetooth/on" : "bluetooth/off"
            });
        }
        if (result.length === 0 && currentAdapter.discovering) {
            result.push({
                name: "Searching for devices…",
                isBluetoothInfo: true,
                iconName: "bluetooth/on"
            });
        }
        return result;
    }

    function enter() {
        const currentAdapter = extension.adapter;
        extension.startedDiscovery = !!currentAdapter
            && currentAdapter.enabled && !currentAdapter.discovering;
        extension.busy = !!currentAdapter && currentAdapter.enabled;
        if (extension.startedDiscovery)
            currentAdapter.discovering = true;
        discoveryTimer.restart();
    }

    function finishDiscovery() {
        discoveryTimer.stop();
        const currentAdapter = extension.adapter;
        if (extension.startedDiscovery && currentAdapter)
            currentAdapter.discovering = false;
        extension.startedDiscovery = false;
        extension.busy = false;
    }

    function cancel() {
        discoveryTimer.stop();
        extension.busy = false;
        const currentAdapter = extension.adapter;
        if (extension.startedDiscovery && currentAdapter)
            currentAdapter.discovering = false;
        extension.startedDiscovery = false;
    }

    function back() {
        return false;
    }

    function activateEntry(entry) {
        const currentAdapter = extension.adapter;
        if (!entry || !currentAdapter)
            return;
        if (entry.isBluetoothToggle) {
            const enabled = !currentAdapter.enabled;
            currentAdapter.enabled = enabled;
            if (enabled)
                extension.enter();
            else
                extension.cancel();
            return;
        }
        if (!entry.isBluetoothDevice)
            return;
        const devices = currentAdapter.devices.values || [];
        const device = devices.find(item => item.address === entry.address);
        if (!device)
            return;
        if (device.connected)
            device.disconnect();
        else if (device.paired)
            device.connect();
        else
            device.pair();
    }

    Timer {
        id: discoveryTimer
        interval: 8000
        onTriggered: extension.finishDiscovery()
    }

    Connections {
        target: extension.adapter
        ignoreUnknownSignals: true
        function onEnabledChanged() {
            if (extension.adapter && !extension.adapter.enabled)
                extension.cancel();
        }
    }
}
