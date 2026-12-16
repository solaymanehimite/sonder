pragma Singleton

import Quickshell
import Quickshell.Io
import QtQuick

import qs.src.services

Singleton {
    id: multiPad

    property bool connected: false
    property int sliderIndex: 0
    property real value: 0
    property real delta: 0
    property string eventName: ""
    property string focusedApp: ""

    signal sliderChanged(int sliderIndex, real value, real delta, string eventName)

    function consume(line) {
        let payload;
        try {
            payload = JSON.parse(line);
        } catch (error) {
            return;
        }

        if (payload.phase !== "update")
            return;

        const zone = Number(payload.zone);
        const nextValue = Number(payload.value);
        const nextDelta = Number(payload.delta);
        if (isNaN(zone) || isNaN(nextValue) || isNaN(nextDelta))
            return;

        multiPad.sliderIndex = zone + 1;
        multiPad.value = Math.max(0, Math.min(1, nextValue));
        multiPad.delta = nextDelta;
        multiPad.eventName = String(payload.event || "slider");
        multiPad.focusedApp = String(payload.focused_app || "");

        // multipadd sends relative, normalized deltas. Apply those to the
        // real system controls rather than treating its value as absolute.
        if (multiPad.eventName === "volume")
            Audio.adjustRelative(nextDelta);
        else if (multiPad.eventName === "brightness")
            Brightness.adjustRelative(nextDelta);

        multiPad.sliderChanged(
            multiPad.sliderIndex,
            multiPad.value,
            multiPad.delta,
            multiPad.eventName
        );
    }

    Process {
        id: listener
        command: ["python3", Quickshell.shellDir + "/scripts/multipad-listener.py"]
        running: true

        stdout: SplitParser {
            onRead: data => multiPad.consume(data)
        }

        onStarted: multiPad.connected = true
        onExited: {
            multiPad.connected = false;
            reconnect.start();
        }
    }

    Timer {
        id: reconnect
        interval: 1000
        repeat: false
        onTriggered: listener.running = true
    }
}
