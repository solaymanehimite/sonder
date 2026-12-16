import QtQuick
import QtQuick.Layouts
import Quickshell.Networking

import qs.src.services

Image {
    id: networkIcon

    property real rasterScale: 1.0
    property string iconSuffix: ""
    readonly property string iconName: {
        const dev = NetworkStatus.connectedDevice;
        if (!dev)
            return "wifi/none";

        if (dev.type === DeviceType.Wifi) {
            if (!dev.connected)
                return "wifi/none";
            if (dev.state === ConnectionState.Unknown)
                return "wifi/unknown";
            if (dev.stateChanging)
                return "wifi/portal";
            if (dev.state === ConnectionState.Disconnected)
                return "wifi/no_signal";

            const connected = NetworkStatus.connectedNetwork;
            if (connected) {
                const roundedStrength = Math.round(connected.signalStrength * 4);
                if (roundedStrength <= 1)
                    return "wifi/no_signal";
                if (roundedStrength <= 2)
                    return "wifi/weak";
                if (roundedStrength <= 3)
                    return "wifi/half_full";
                return "wifi/full";
            }
            return "wifi/unknown";
        }
        if (dev.type === DeviceType.Wired) {
            if (dev.hasLink || dev.network)
                return "lan/connected";
            return "lan/no_internet";
        }
        return "wifi/unknown";
    }

    source: Icon.getPath(iconName + iconSuffix)
    width: 16
    height: 16
    sourceSize.width: 15 * rasterScale
    sourceSize.height: 15 * rasterScale
    Layout.preferredWidth: 16
    Layout.preferredHeight: 16
    smooth: true
}
