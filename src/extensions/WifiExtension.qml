pragma Singleton

import Quickshell
import Quickshell.Networking
import QtQuick

// Native NetworkManager-backed Wi-Fi actions and network list.
Singleton {
    id: extension

    readonly property string extensionId: "wifi"
    readonly property string title: "Wi-Fi"
    readonly property bool hasMode: true
    readonly property string actionName: "Wi-Fi"
    readonly property string actionIconName: "wifi/full"
    readonly property var keywords: ["wifi", "wi-fi", "wireless", "network",
        "networks", "internet"]

    readonly property var wifiDevice: {
        const devices = Networking.devices.values || [];
        return devices.find(device => device.type === DeviceType.Wifi) || null;
    }
    readonly property bool available:
        Networking.backend === NetworkBackendType.NetworkManager
    readonly property int rowHeight: 36
    readonly property string busyLabel: "Scanning networks"
    readonly property string placeholder: passwordMode
        ? "Password for " + pendingNetworkName : "Search Wi-Fi networks"
    readonly property bool secureInput: passwordMode
    readonly property bool readOnly: false

    property bool busy: false
    property bool waitingForScan: false
    property bool passwordMode: false
    property string inputText: ""
    property string error: ""
    property string pendingNetworkName: ""
    property var pendingNetwork: null

    signal closeRequested()

    function activate() {
        return "mode";
    }

    function entries(query) {
        const text = String(query || "").trim().toLowerCase();
        const result = [];
        if (!extension.available) {
            result.push({ name: "Wi-Fi needs NetworkManager",
                isWifiInfo: true, iconName: "wifi/unknown" });
            return result;
        }
        if (!Networking.wifiHardwareEnabled) {
            result.push({ name: "Wi-Fi disabled by hardware",
                isWifiInfo: true, iconName: "wifi/none" });
            return result;
        }
        const wifiEnabled = Networking.wifiEnabled;
        const toggleName = wifiEnabled ? "Turn Wi-Fi off" : "Turn Wi-Fi on";
        if (!text || toggleName.toLowerCase().includes(text)
                || "wifi wi-fi wireless adapter power".includes(text)) {
            result.push({
                name: toggleName,
                description: wifiEnabled ? "Enabled" : "Disabled",
                isWifiToggle: true,
                iconName: wifiEnabled ? "wifi/full" : "wifi/none"
            });
        }

        if (!wifiEnabled) {
            if (!text || "wifi is off enable wireless".includes(text))
                result.push({ name: "Wi-Fi is off", isWifiInfo: true,
                    iconName: "wifi/none" });
            return result;
        }
        if (extension.passwordMode) {
            if (extension.error)
                result.push({ name: extension.error, isWifiInfo: true,
                    iconName: "wifi/unknown" });
            return result;
        }
        if (extension.busy) {
            result.push({ name: extension.busyLabel + "…", isWifiInfo: true,
                iconName: "wifi/unknown" });
            return result;
        }
        if (extension.error) {
            result.push({ name: extension.error, isWifiInfo: true,
                iconName: "wifi/unknown" });
            return result;
        }

        const device = extension.wifiDevice;
        if (!device) {
            result.push({ name: "No Wi-Fi adapter found", isWifiInfo: true,
                iconName: "wifi/none" });
            return result;
        }
        const networks = device ? (device.networks.values || []) : [];
        const filtered = networks.filter(network => !text
            || String(network.name || "").toLowerCase().includes(text));
        const sorted = filtered.slice().sort((a, b) => {
            if (!!a.connected !== !!b.connected)
                return a.connected ? -1 : 1;
            return (b.signalStrength || 0) - (a.signalStrength || 0)
                || String(a.name || "").localeCompare(String(b.name || ""));
        });
        for (const network of sorted) {
            result.push({
                name: String(network.name || "Hidden network"),
                description: network.connected ? "Connected"
                    : (network.known ? "Saved" : ""),
                network: network,
                known: !!network.known,
                connected: !!network.connected,
                secure: network.security !== WifiSecurityType.Open,
                isWifiNetwork: true,
                iconName: network.connected ? "wifi/full" : "wifi/half_full"
            });
        }
        if (result.length === 1 && !text)
            result.push({ name: "No networks found", isWifiInfo: true,
                iconName: "wifi/none" });
        return result;
    }

    function activateEntry(entry) {
        if (!entry)
            return;
        if (entry.isWifiToggle) {
            toggleWifi();
            return;
        }
        if (entry.isWifiNetwork)
            connect(entry);
    }

    function enter() {
        extension.passwordMode = false;
        extension.inputText = "";
        extension.error = "";
        extension.pendingNetwork = null;
        extension.pendingNetworkName = "";
        extension.waitingForScan = false;
        extension.busy = false;
        if (!Networking.wifiEnabled)
            return;
        extension.beginScan();
    }

    function beginScan() {
        if (!extension.available || !Networking.wifiEnabled)
            return;
        extension.passwordMode = false;
        extension.error = "";
        extension.waitingForScan = true;
        extension.busy = true;
        const device = extension.wifiDevice;
        if (device)
            device.scannerEnabled = true;
        scanTimer.restart();
    }

    function finishScan() {
        scanTimer.stop();
        const device = extension.wifiDevice;
        if (device)
            device.scannerEnabled = false;
        extension.waitingForScan = false;
        extension.busy = false;
    }

    function cancel() {
        scanTimer.stop();
        const device = extension.wifiDevice;
        if (device)
            device.scannerEnabled = false;
        extension.waitingForScan = false;
        extension.busy = false;
        extension.passwordMode = false;
        extension.inputText = "";
        extension.pendingNetwork = null;
        extension.pendingNetworkName = "";
    }

    function toggleWifi() {
        if (!extension.available || !Networking.wifiHardwareEnabled)
            return;
        const enabled = !Networking.wifiEnabled;
        Networking.wifiEnabled = enabled;
        extension.error = "";
        if (enabled) {
            extension.beginScan();
        } else {
            extension.cancel();
        }
    }

    function connect(entry) {
        const network = entry ? entry.network : null;
        if (!network || network.connected)
            return;
        extension.pendingNetwork = network;
        extension.pendingNetworkName = String(network.name || "Wi-Fi network");
        extension.error = "";
        if (entry.known || !entry.secure) {
            extension.passwordMode = false;
            network.connect();
            return;
        }
        extension.passwordMode = true;
        extension.inputText = "";
    }

    function submitInput(text) {
        if (!extension.passwordMode || !extension.pendingNetwork)
            return false;
        const password = String(text !== undefined && text !== null
            ? text : extension.inputText);
        if (!password)
            return true;
        extension.inputText = "";
        extension.passwordMode = false;
        extension.error = "Connecting to " + extension.pendingNetworkName + "…";
        extension.pendingNetwork.connectWithPsk(password);
        return true;
    }

    function back() {
        if (!extension.passwordMode)
            return false;
        extension.passwordMode = false;
        extension.inputText = "";
        extension.pendingNetwork = null;
        extension.pendingNetworkName = "";
        extension.error = "";
        return true;
    }

    Connections {
        target: extension.wifiDevice ? extension.wifiDevice.networks : null
        ignoreUnknownSignals: true
        function onValuesChanged() {
            if (extension.waitingForScan && extension.wifiDevice
                    && extension.wifiDevice.networks.values.length > 0)
                extension.finishScan();
        }
    }

    Connections {
        target: Networking
        function onWifiEnabledChanged() {
            if (!Networking.wifiEnabled) {
                extension.cancel();
            } else if (extension.waitingForScan) {
                const device = extension.wifiDevice;
                if (device)
                    device.scannerEnabled = true;
            }
        }
    }

    Connections {
        target: extension.pendingNetwork
        ignoreUnknownSignals: true
        function onConnectionFailed(reason) {
            extension.error = "Could not connect to " + extension.pendingNetworkName;
            extension.passwordMode = false;
            extension.pendingNetwork = null;
            extension.pendingNetworkName = "";
        }
        function onStateChanged() {
            if (extension.pendingNetwork
                    && extension.pendingNetwork.state === ConnectionState.Connected) {
                extension.pendingNetwork = null;
                extension.pendingNetworkName = "";
                extension.error = "";
                extension.closeRequested();
            }
        }
    }

    Timer {
        id: scanTimer
        interval: 5000
        onTriggered: extension.finishScan()
    }
}
