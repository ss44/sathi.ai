import QtQuick
import qs.Common
import qs.DCommon.Widgets
import qs.Widgets as DmsWidgets

DmsWidgets.DSlideout {
    id: panel

    required property Component chatComponent
    property real savedWidth: 480
    readonly property real screenWidth: modelData?.width || 960
    property int dragWidth: 0
    signal widthSelected(int value)
    signal detachRequested()

    layerNamespace: "dms:sathi-ai"
    slideoutWidth: Math.min(screenWidth, Math.max(350, dragWidth || savedWidth))
    expandedWidthValue: Math.min(screenWidth, Math.max(960, slideoutWidth * 2))
    expandable: !dragWidth && expandedWidthValue > slideoutWidth
    // Keep the Wayland surface stationary during a drag. DSlideout masks the area outside the panel.
    implicitWidth: screenWidth
    onRevealed: loadedItem?.focusInput()

    content: Item {
        function focusInput() {
            chat.item?.focusInput();
        }

        DWindowHeader {
            id: header
            width: parent.width
            title: "Sathi.AI"
            titleAlignment: Text.AlignLeft
            horizontalPadding: 0
            verticalPadding: Theme.spacingXS
            controls: null
            onCloseRequested: panel.hide()

            DActionButton {
                iconName: "open_in_new"
                tooltipText: "Open as window"
                Accessible.name: tooltipText
                onClicked: panel.detachRequested()
            }

            DActionButton {
                visible: panel.expandable
                iconName: panel.expandedWidth ? "unfold_less" : "unfold_more"
                rotation: 90
                tooltipText: panel.expandedWidth ? "Collapse" : "Expand"
                Accessible.name: tooltipText
                onClicked: panel.expandedWidth = !panel.expandedWidth
            }
        }

        Loader {
            id: chat
            anchors.top: header.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            sourceComponent: panel.chatComponent
        }

        MouseArea {
            id: grip
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.right: parent.left
            width: Theme.spacingL
            cursorShape: Qt.SizeHorCursor
            hoverEnabled: true
            preventStealing: true
            property real startX
            property real startWidth

            onPressed: mouse => {
                startX = mapToItem(panel.contentItem, mouse.x, mouse.y).x;
                startWidth = panel.alignedWidth;
            }
            onPositionChanged: mouse => {
                if (!pressed)
                    return;
                const delta = startX - mapToItem(panel.contentItem, mouse.x, mouse.y).x;
                if (delta || panel.dragWidth)
                    panel.dragWidth = Math.min(panel.screenWidth, Math.max(350, Math.round(startWidth + delta)));
            }
            onReleased: {
                if (panel.dragWidth) {
                    panel.expandedWidth = false;
                    panel.widthSelected(panel.dragWidth);
                    panel.dragWidth = 0;
                }
            }
            onCanceled: panel.dragWidth = 0

            Rectangle {
                anchors.centerIn: parent
                width: 3
                height: Theme.spacingXL
                radius: width / 2
                color: grip.containsMouse || grip.pressed ? Theme.primary : Theme.outlineVariant
            }
        }
    }
}
