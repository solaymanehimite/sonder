import Quickshell
import QtQuick

import qs.src.services

Item {
    id: strip

    required property var hostWindow
    readonly property string outputName: hostWindow.screen ? hostWindow.screen.name : ""
    readonly property var visibleWorkspaces: Workspaces.workspaces
        .filter(ws => !outputName || ws.output === outputName)
        .sort((a, b) => a.idx - b.idx)
    readonly property int activeIndex: visibleWorkspaces.findIndex(ws => ws.is_active)
    readonly property int iconSize: Math.round(17 * Config.uiScale)
    readonly property int iconSpacing: 16
    readonly property int workspaceSpacing: 4
    readonly property int cellHeight: Math.round(28 * Config.uiScale)
    readonly property int containerInset: Math.round(3 * Config.uiScale)
    readonly property int containerRadius: Math.round((cellHeight + 2 * containerInset) / 2)
    readonly property int workspaceRadius: Math.round(cellHeight / 2)
    readonly property int windowHighlightSize: cellHeight
    readonly property int windowHighlightPaddingX: Math.round(8 * Config.uiScale)
    readonly property int windowTitleGap: Math.round(6 * Config.uiScale)
    readonly property string focusedWindowTitle: focusedWindow
        ? String(focusedWindow.title || "") : ""
    readonly property int windowTitleWidth: focusedWindowTitle.length === 0
        ? 0 : Math.ceil(windowTitleLabel.implicitWidth)
    readonly property int windowHighlightWidth: iconSize + 2 * windowHighlightPaddingX
        + (windowTitleWidth > 0 ? windowTitleGap + windowTitleWidth : 0)
    readonly property int windowRadius: Math.round(windowHighlightSize / 2)
    readonly property int activeX: {
        let x = 0;
        for (let i = 0; i < activeIndex; i++)
            x += workspaceWidth(visibleWorkspaces[i]) + workspaceSpacing;
        return x;
    }
    readonly property int activeWidth: activeIndex < 0
        ? 0 : workspaceWidth(visibleWorkspaces[activeIndex])
    readonly property int contentExtent: Math.max(workspaceRow.implicitWidth,
        focusedWindowX + windowHighlightWidth)
    readonly property var focusedWindow: Workspaces.windows.find(
        window => window.id === Workspaces.focusedWindowId) || null
    readonly property int focusedWorkspaceIndex: focusedWindow
        ? visibleWorkspaces.findIndex(ws => ws.id === focusedWindow.workspace_id) : -1
    readonly property int focusedIconIndex: focusedWorkspaceIndex < 0 ? -1
        : windowsFor(visibleWorkspaces[focusedWorkspaceIndex].id)
            .findIndex(window => window.id === Workspaces.focusedWindowId)
    readonly property int focusedWindowX: {
        if (focusedIconIndex < 0)
            return 0;
        let x = 0;
        for (let i = 0; i < focusedWorkspaceIndex; i++)
            x += workspaceWidth(visibleWorkspaces[i]) + workspaceSpacing;
        const openWindows = windowsFor(visibleWorkspaces[focusedWorkspaceIndex].id);
        for (let i = 0; i < focusedIconIndex; i++)
            x += windowItemWidth(openWindows[i]) + iconSpacing;
        return x;
    }

    onActiveIndexChanged: Qt.callLater(function() { workspaceViewport.revealActive(); })

    anchors.left: parent.left
    anchors.leftMargin: 16
    anchors.verticalCenter: parent.verticalCenter
    width: contentExtent + 2 * containerInset
    height: cellHeight + 2 * containerInset
    Behavior on width {
        NumberAnimation { duration: 260; easing.type: Easing.OutCubic }
    }
    visible: visibleWorkspaces.length > 0

    function windowsFor(id) {
        return Workspaces.windows.filter(window => window.workspace_id === id);
    }

    function windowItemWidth(window) {
        return iconSize + 2 * windowHighlightPaddingX
            + (window.id === Workspaces.focusedWindowId && windowTitleWidth > 0
                ? windowTitleGap + windowTitleWidth : 0);
    }

    function workspaceWidth(ws) {
        const openWindows = windowsFor(ws.id);
        if (openWindows.length === 0)
            return iconSize + 2 * windowHighlightPaddingX;
        let width = 0;
        for (let i = 0; i < openWindows.length; i++) {
            width += windowItemWidth(openWindows[i]);
            if (i > 0)
                width += iconSpacing;
        }
        return width;
    }

    function windowIcon(appId) {
        if (!appId)
            return Icon.getPath("window-generic");
        const entries = DesktopEntries.applications.values || [];
        const key = String(appId).toLowerCase().replace(/\.desktop$/, "");
        const entry = entries.find(app => app && String(app.id || "")
            .toLowerCase().replace(/\.desktop$/, "") === key);
        return Quickshell.iconPath(entry && entry.icon ? entry.icon : appId, true)
            || Icon.getPath("window-generic");
    }

    Rectangle {
        anchors.fill: parent
        radius: strip.containerRadius
        color: "#99000000"
    }

    Flickable {
        id: workspaceViewport
        anchors.fill: parent
        anchors.leftMargin: strip.containerInset
        anchors.rightMargin: strip.containerInset
        contentWidth: strip.contentExtent
        contentHeight: height
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentWidth > width
        onContentWidthChanged: contentX = 0
        onWidthChanged: if (contentX > 0) contentX = 0

        function revealActive() {
            if (strip.activeIndex < 0 || width <= 0)
                return;
            if (strip.activeX < contentX)
                contentX = strip.activeX;
            else if (strip.activeX + strip.activeWidth > contentX + width)
                contentX = strip.activeX + strip.activeWidth - width;
        }

        Rectangle {
            id: activeHighlight
            x: strip.activeX
            y: (workspaceViewport.height - height) / 2
            width: strip.activeWidth
            height: strip.cellHeight
            radius: strip.workspaceRadius
            color: "#38ffffff"
            visible: strip.activeIndex >= 0
            Behavior on x {
                NumberAnimation { duration: 260; easing.type: Easing.OutCubic }
            }
            Behavior on width {
                NumberAnimation { duration: 260; easing.type: Easing.OutCubic }
            }
        }

        Rectangle {
            x: strip.focusedWindowX
            y: (workspaceViewport.height - height) / 2
            width: strip.windowHighlightWidth
            height: strip.windowHighlightSize
            radius: strip.windowRadius
            color: "#44ffffff"
            visible: strip.focusedIconIndex >= 0
            Behavior on x {
                NumberAnimation { duration: 260; easing.type: Easing.OutCubic }
            }
            Behavior on width {
                NumberAnimation { duration: 260; easing.type: Easing.OutCubic }
            }

            Text {
                id: windowTitleLabel
                text: strip.focusedWindowTitle
                visible: false
                renderType: Text.NativeRendering
                font.family: Config.fontFamily
                font.pixelSize: Math.round(12 * Config.uiScale)
                font.weight: 550
            }
        }

        Row {
            id: workspaceRow
            x: 0
            height: parent.height
            spacing: strip.workspaceSpacing

            Repeater {
                model: strip.visibleWorkspaces

                Rectangle {
                    id: workspaceItem
                    required property var modelData
                    readonly property var openWindows: strip.windowsFor(modelData.id)
                    readonly property bool active: modelData.is_active
                    width: strip.workspaceWidth(modelData)
                    height: strip.cellHeight
                    anchors.verticalCenter: parent.verticalCenter
                    radius: strip.workspaceRadius
                    color: !active && mouse.containsMouse ? "#22ffffff" : "transparent"

                    Rectangle {
                        width: Math.round(4 * Config.uiScale)
                        height: width
                        anchors.centerIn: parent
                        visible: workspaceItem.openWindows.length === 0
                        radius: width / 2
                        color: Theme.notchText
                    }

                    Row {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        visible: workspaceItem.openWindows.length > 0
                        spacing: strip.iconSpacing

                        Repeater {
                            model: workspaceItem.openWindows
                            Item {
                                required property var modelData
                                width: strip.windowItemWidth(modelData)
                                height: strip.iconSize

                                Image {
                                    width: strip.iconSize
                                    height: strip.iconSize
                                    anchors.left: parent.left
                                    anchors.leftMargin: strip.windowHighlightPaddingX
                                    anchors.verticalCenter: parent.verticalCenter
                                    source: strip.windowIcon(modelData.app_id)
                                    sourceSize: Qt.size(36, 36)
                                    fillMode: Image.PreserveAspectFit
                                    smooth: true
                                    asynchronous: true
                                }

                                Text {
                                    id: appTitleLabel
                                    anchors.left: parent.left
                                    anchors.leftMargin: strip.windowHighlightPaddingX
                                        + strip.iconSize + strip.windowTitleGap
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: strip.windowTitleWidth
                                    visible: modelData.id === Workspaces.focusedWindowId
                                        && width > 0
                                    text: visible ? strip.focusedWindowTitle : ""
                                    color: Theme.notchText
                                    renderType: Text.NativeRendering
                                    font.family: Config.fontFamily
                                    font.pixelSize: Math.round(12 * Config.uiScale)
                                    font.weight: 550
                                }
                            }
                        }
                    }

                    MouseArea {
                        id: mouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: Workspaces.focus(workspaceItem.modelData.idx)
                    }
                }
            }
        }
    }
}
