import QtQuick
import QtQuick.Controls
import qs.Common
import qs.DCommon.Widgets
import "../providers/usage.js" as Usage

Popup {
    id: panel
    required property var models
    required property var usage
    required property string selectedId
    required property double now
    required property real maxHeight

    y: -height - Theme.spacingS
    height: Math.min(maxHeight, heading.height + Theme.spacingS + list.contentHeight + 2 * padding)
    padding: Theme.spacingM
    focus: true
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutsideParent
    background: Rectangle {
        color: Theme.surfaceContainerHigh
        radius: Theme.cornerRadius
        border.color: Theme.outlineVariant
    }

    contentItem: Item {
        StyledText {
            id: heading
            text: "Usage"
            font.pixelSize: Theme.fontSizeMedium
            font.bold: true
            color: Theme.surfaceText
        }
        StyledText {
            anchors.right: parent.right
            anchors.baseline: heading.baseline
            text: "Remaining"
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.onSurfaceVariant
        }

        ListView {
            id: list
            anchors.top: heading.bottom
            anchors.topMargin: Theme.spacingS
            anchors.bottom: parent.bottom
            width: parent.width
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar {}
            model: panel.visible ? Usage.entries(panel.models, panel.usage.accounts) : []
            delegate: Column {
                id: entry
                required property var modelData
                width: list.width - Theme.spacingS
                bottomPadding: Theme.spacingS
                spacing: Theme.spacingXS
                readonly property var windows: modelData.bucket
                    ? panel.usage.accounts[modelData.provider]?.[modelData.bucket]?.windows || []
                    : Usage.windowsFor(panel.usage, modelData.id)
                readonly property var current: Usage.active(windows, panel.now)
                readonly property bool shared: !!panel.usage.accounts[modelData.provider] && !modelData.bucket

                StyledText {
                    visible: text.length > 0
                    width: parent.width
                    text: entry.modelData.heading || ""
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    font.pixelSize: Theme.fontSizeSmall
                    font.bold: true
                    color: Theme.primary
                }
                StyledText {
                    visible: entry.current.length > 0
                    width: parent.width
                    text: entry.modelData.name
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    font.pixelSize: Theme.fontSizeMedium
                    color: entry.modelData.id === panel.selectedId ? Theme.primary : Theme.surfaceText
                }

                Repeater {
                    model: Math.max(1, entry.current.length)
                    delegate: Row {
                        id: detail
                        required property int index
                        readonly property var quota: entry.current[index] || null
                        width: entry.width
                        spacing: Theme.spacingS

                        StyledText {
                            width: detail.width - pie.width - amount.width - 2 * detail.spacing
                            anchors.verticalCenter: parent.verticalCenter
                            text: {
                                if (!detail.quota) return entry.modelData.name;
                                var reset = Usage.countdown(detail.quota, panel.now);
                                return (entry.shared ? "Shared · " : "") + detail.quota.label + (reset ? " · " + reset : "");
                            }
                            textFormat: Text.PlainText
                            wrapMode: detail.quota ? Text.WordWrap : Text.NoWrap
                            elide: Text.ElideRight
                            font.pixelSize: detail.quota ? Theme.fontSizeSmall : Theme.fontSizeMedium
                            color: detail.quota ? Theme.onSurfaceVariant
                                : entry.modelData.id === panel.selectedId ? Theme.primary : Theme.surfaceText
                        }
                        UsagePie {
                            id: pie
                            anchors.verticalCenter: parent.verticalCenter
                            percent: detail.quota?.percent ?? -1
                        }
                        StyledText {
                            id: amount
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.ceil(font.pixelSize * 3.5)
                            horizontalAlignment: Text.AlignRight
                            text: Usage.percentage(detail.quota)
                            font.pixelSize: Theme.fontSizeSmall
                            color: detail.quota?.percent != null ? Theme.surfaceText : Theme.onSurfaceVariant
                        }
                    }
                }
            }
        }
    }
}
