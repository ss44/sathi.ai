import QtQuick
import qs.Common
import qs.DCommon.Widgets
import qs.Widgets as DmsWidgets

DmsWidgets.DFloatingWindow {
    id: win

    required property Component chatComponent
    readonly property bool showing: visible && !minimized
    signal dockRequested()
    signal dismissRequested()

    function toggle() {
        if (minimized)
            minimized = false;
        else
            visible = !visible;
    }

    title: "Sathi.AI"
    minimumSize: Qt.size(350, 400)
    implicitWidth: 640
    implicitHeight: heightWithin(760, Theme.windowInset * 2)
    visible: true
    onClosed: dismissRequested()
    onVisibleChanged: if (visible) chat.item?.focusInput()

    DmsWidgets.FloatingWindowControls {
        id: windowControls
        targetWindow: win
    }

    DWindowHeader {
        id: header
        width: parent.width
        title: win.title
        // DMS also uses canMaximize for edge resizing. Limit the override to the header.
        controls: ({
            targetWindow: win,
            canMaximize: false,
            canMinimize: windowControls.canMinimize,
            tryMinimize: () => windowControls.tryMinimize(),
            tryStartMove: () => windowControls.tryStartMove(),
            tryToggleMaximize: () => windowControls.tryToggleMaximize()
        })
        onCloseRequested: win.dismissRequested()

        DActionButton {
            iconName: "dock_to_right"
            tooltipText: "Return to slideout"
            Accessible.name: tooltipText
            onClicked: win.dockRequested()
        }
    }

    Loader {
        id: chat
        anchors.top: header.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: Theme.windowInset
        sourceComponent: win.chatComponent
        onLoaded: item.focusInput()
    }
}
