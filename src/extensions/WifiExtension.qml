pragma Singleton

import Quickshell
import Quickshell.Io
import QtQuick

// Wi-Fi mode: scans with nmcli, lists networks and handles the saved-network
// fallback / password prompt. The launcher UI is driven entirely through the
// generic extension contract in ExtensionRegistry.
Singleton {
    id: extension

    readonly property string extensionId: "wifi"
    readonly property string title: "Wi-Fi"
    readonly property bool hasMode: true
    readonly property string actionName: "Wi-Fi"
    readonly property string actionIconName: "wifi/full"
    readonly property var keywords: ["wifi", "wi-fi", "wireless", "network",
        "networks", "internet"]

    property var networks: []
    property string pendingSsid: ""
    property string error: ""
    property bool tryingSaved: false
    property bool busy: false
    property bool passwordMode: false
    property string inputText: ""
    property bool scanOutputDone: false
    property bool scanExited: false
    property bool scanReady: false

    readonly property string busyLabel: "Scanning networks"
    readonly property string placeholder: passwordMode
        ? "Password for " + pendingSsid : "Search Wi-Fi networks"
    readonly property bool secureInput: passwordMode
    readonly property bool readOnly: false
    readonly property string rowStyle: ""
    readonly property int rowHeight: 36
    signal closeRequested()

    function entries(query) {
        const text = String(query || "").trim().toLowerCase();
        const filtered = extension.networks.filter(network => !text
            || String(network.ssid || "").toLowerCase().includes(text));
        const result = filtered.map(network => ({
            name: network.ssid,
            ssid: network.ssid,
            security: network.security,
            signal: network.signal,
            connected: network.connected,
            isWifiNetwork: true,
            iconName: "wifi/full"
        }));
        if (result.length === 0 && extension.error && !text)
            result.push({
                name: extension.error,
                isWifiInfo: true,
                iconName: "wifi/full"
            });
        return result;
    }

    function activate() {
        return "mode";
    }

    function enter() {
        extension.passwordMode = false;
        extension.inputText = "";
        extension.pendingSsid = "";
        extension.error = "";
        extension.networks = [];
        extension.scanOutputDone = false;
        extension.scanExited = false;
        extension.scanReady = false;
        extension.busy = true;
        extension.scanMinTimer.restart();
        extension.scanProcess.running = true;
    }

    function cancel() {
        if (!extension.busy && !extension.passwordMode && !extension.pendingSsid)
            return;
        extension.busy = false;
        extension.passwordMode = false;
        extension.inputText = "";
        extension.pendingSsid = "";
        extension.scanMinTimer.stop();
        extension.scanProcess.running = false;
    }

    function maybeFinishScan() {
        if (!extension.busy || !extension.scanReady || extension.scanMinTimer.running)
            return;
        extension.busy = false;
    }

    function connect(network) {
        if (!network || !network.ssid)
            return;
        extension.pendingSsid = network.ssid;
        extension.error = "";
        extension.tryingSaved = network.security !== "" && network.security !== "--";
        extension.connectProcess.command = extension.tryingSaved
            ? ["nmcli", "connection", "up", "id", network.ssid]
            : ["nmcli", "device", "wifi", "connect", network.ssid];
        extension.connectProcess.running = true;
    }

    function activateEntry(entry) {
        if (!entry || entry.isWifiInfo)
            return;
        if (entry.isWifiNetwork)
            extension.connect(entry);
    }

    function submitInput(text) {
        if (!extension.secureInput)
            return false;
        const password = String(text !== undefined && text !== null
            ? text : extension.inputText);
        if (!password)
            return true;
        extension.inputText = password;
        extension.connectProcess.command = ["nmcli", "device", "wifi", "connect",
            extension.pendingSsid, "password", password];
        extension.connectProcess.running = true;
        return true;
    }

    function back() {
        if (!extension.passwordMode)
            return false;
        extension.passwordMode = false;
        extension.inputText = "";
        return true;
    }

    function contextAction(entry, index, query) {
        return false;
    }

    Timer {
        id: scanMinTimer
        interval: 550
        onTriggered: extension.maybeFinishScan()
    }

    Process {
        id: scanProcess
        command: ["nmcli", "-t", "--escape", "no",
            "-f", "SSID,SECURITY,SIGNAL,IN-USE", "device", "wifi", "list"]
        stdout: StdioCollector {
            id: scanOutput
            onStreamFinished: {
                if (!extension.busy)
                    return;
                const found = {};
                const lines = scanOutput.text.trim().split("\n");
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
                extension.networks = Object.values(found).sort((a, b) =>
                    b.signal - a.signal || a.ssid.localeCompare(b.ssid));
                extension.scanOutputDone = true;
                if (extension.scanExited)
                    extension.scanReady = true;
                extension.maybeFinishScan();
            }
        }
        onExited: function(exitCode) {
            if (!extension.busy)
                return;
            if (exitCode !== 0 && extension.networks.length === 0)
                extension.error = "Unable to scan for networks";
            extension.scanExited = true;
            if (extension.scanOutputDone)
                extension.scanReady = true;
            extension.maybeFinishScan();
        }
    }

    Process {
        id: connectProcess
        stdout: StdioCollector { id: connectOutput }
        stderr: StdioCollector { id: connectError }
        onExited: function(exitCode) {
            if (exitCode === 0) {
                extension.passwordMode = false;
                extension.inputText = "";
                extension.pendingSsid = "";
                extension.closeRequested();
                return;
            }
            if (extension.tryingSaved) {
                extension.tryingSaved = false;
                extension.passwordMode = true;
                extension.inputText = "";
                return;
            }
            extension.error = "Could not connect to " + extension.pendingSsid;
        }
    }
}
