import QtQuick
import QtQuick.Layouts

Image {
    id: volume

    property real rasterScale: 1.0

    width: 20
    height: 20
    sourceSize.width: 20 * volume.rasterScale
    sourceSize.height: 20 * volume.rasterScale
    Layout.alignment: Qt.AlignVCenter
    Layout.preferredWidth: 20
    Layout.preferredHeight: 20
    smooth: true
    asynchronous: true
}
