import QtQuick
import QtQuick.Shapes
import QtQuick.Templates as T
import Quickshell
import qs.Common
import qs.Services
import qs.DCommon.Widgets
import qs.Modals.Common
import "../providers/usage.js" as Usage

Column {
    id: columnBottomSection

    property var availableAisModel
    property var usage: ({models: {}, accounts: {}})
    property bool chatVisible: false
    property double usageNow: Date.now()
    property var thinkingInfo
    property string thinkingLevel
    signal thinkingLevelSelected(string level)
    property string aiModel
    property bool isModelAvailable
    property string pendingInputText
    property bool showPinButton: true
    property bool popoutSticky
    property real popoutHeight
    property string pluginId
    property var pluginService
    property string resizeCorner: "right"
    property real resizeGripSize: 0

    signal refreshUsage()
    signal processMessage(string message)
    signal clearChat()
    signal toggleSticky()
    signal checkModelAvailability()

    readonly property real resizeGripInset: Math.max(0, resizeGripSize - Theme.spacingL)
    readonly property real leftInset: resizeCorner === "left" ? resizeGripInset : 0
    readonly property real rightInset: resizeCorner === "right" ? resizeGripInset : 0

    Timer {
        interval: 1000
        repeat: true
        triggeredOnStart: true
        running: columnBottomSection.chatVisible
        onTriggered: columnBottomSection.usageNow = Date.now()
    }
    onUsageChanged: usageNow = Date.now()
    onChatVisibleChanged: if (!chatVisible) usagePopup.close()
    onVisibleChanged: if (!visible) usagePopup.close()

    function focusInput() {
        chatInput.forceActiveFocus();
        chatInput.cursorPosition = chatInput.length;
    }

    anchors.left: parent.left
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    anchors.leftMargin: Theme.spacingL
    anchors.rightMargin: Theme.spacingL
    anchors.bottomMargin: Theme.spacingXS
    visible: availableAisModel.count > 0

    spacing: Theme.spacingM
    width: parent.width

    component ChatSelector: AiSelector {
        id: selector
        showTrigger: false
        implicitHeight: triggerHeight
        popupAnchorItem: labelButton
        focusReturnTarget: labelButton
        popupWidth: 0

        T.Button {
            id: labelButton
            anchors.fill: parent
            focusPolicy: Qt.StrongFocus
            hoverEnabled: true
            text: selector.currentValue ? selector.labelOf(selector.currentValue) : selector.emptyText
            Accessible.role: Accessible.ComboBox
            Accessible.name: selector.text + ", " + text

            contentItem: StyledText {
                id: label
                text: labelButton.text
                font.pixelSize: Theme.fontSizeMedium
                color: labelButton.hovered || labelButton.visualFocus ? Theme.primary : Theme.surfaceText
                verticalAlignment: Text.AlignVCenter
                wrapMode: Text.NoWrap
                elide: Text.ElideRight

                Shape {
                    id: underline
                    width: Math.min(label.contentWidth, label.width)
                    height: 1
                    x: label.effectiveHorizontalAlignment === Text.AlignRight ? label.width - width : 0
                    y: Math.ceil((label.height + label.contentHeight) / 2)
                    opacity: labelButton.hovered || labelButton.visualFocus ? 1 : 0.6

                    ShapePath {
                        strokeColor: label.color
                        strokeWidth: 1
                        strokeStyle: ShapePath.DashLine
                        dashPattern: [3, 2]
                        capStyle: ShapePath.FlatCap
                        startX: 0
                        startY: 0.5
                        PathLine { x: underline.width; y: 0.5 }
                    }
                }
            }

            HoverHandler { cursorShape: Qt.PointingHandCursor }
            onClicked: selector.openDropdownMenu()
            Keys.onDownPressed: selector.showDropdownMenu()
            Keys.onReturnPressed: selector.openDropdownMenu()
            Keys.onEnterPressed: selector.openDropdownMenu()
        }
    }

    ChatInput {
        id: chatInput
        width: parent.width
        text: columnBottomSection.pendingInputText
        onTextChanged: columnBottomSection.pendingInputText = text

        onAccepted: {
            columnBottomSection.processMessage(text);

            text = "";
            columnBottomSection.pendingInputText = "";
        }
    }

    Row {
        id: bottomModelSelectorRow
        readonly property real selectorWidth: Math.max(0, width - btnUsage.width - btnSettings.width - rowBottomRowActions.width
                                                       - spacing * (effortSelector.visible ? 4 : 3))
        x: columnBottomSection.leftInset
        width: parent.width - columnBottomSection.leftInset - columnBottomSection.rightInset
        height: Theme.buttonHeightXS
        spacing: Theme.spacingS

        DActionButton {
            id: btnUsage
            anchors.verticalCenter: parent.verticalCenter
            readonly property var quota: Usage.limiting(Usage.active(
                Usage.windowsFor(columnBottomSection.usage, columnBottomSection.aiModel), columnBottomSection.usageNow))
            tooltipText: Usage.tooltip(quota, columnBottomSection.usageNow)
            Accessible.name: "Usage, " + tooltipText
            onClicked: usagePopup.visible ? usagePopup.close() : usagePopup.open()

            UsagePie {
                anchors.centerIn: parent
                width: btnUsage.iconSize
                height: width
                percent: btnUsage.quota?.percent ?? -1
            }
            UsagePopup {
                id: usagePopup
                models: columnBottomSection.availableAisModel
                selectedId: columnBottomSection.aiModel
                usage: columnBottomSection.usage
                now: columnBottomSection.usageNow
                maxHeight: columnBottomSection.popoutHeight * 0.6
                width: Math.min(360, bottomModelSelectorRow.width)
                onAboutToShow: columnBottomSection.refreshUsage()
            }
        }

        DActionButton {
            id: btnSettings
            anchors.verticalCenter: parent.verticalCenter

            iconName: "settings"
            tooltipText: "Settings"

            onClicked: () => {
                Quickshell.execDetached(["dms", "ipc", "call", "settings", "openWith", "plugins"]);
            }
        }

        ChatSelector {
            id: cbModelSelector
            text: "Model"
            anchors.verticalCenter: parent.verticalCenter
            width: bottomModelSelectorRow.selectorWidth - (effortSelector.visible ? effortSelector.width : 0)

            maxPopupHeight: popoutHeight * 0.6
            model: availableAisModel

            currentValueId: columnBottomSection.aiModel

            onCurrentValueIdChanged: {
                if (currentValueId !== columnBottomSection.aiModel && pluginService) {
                    columnBottomSection.aiModel = currentValueId;
                    pluginService.savePluginData(pluginId, "aiModel", currentValueId);
                    columnBottomSection.checkModelAvailability();
                }
            }
        }

        ChatSelector {
            id: effortSelector
            readonly property var levels: columnBottomSection.thinkingInfo?.levels || []
            visible: levels.length > 0
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(112, Math.round(bottomModelSelectorRow.selectorWidth * 0.4))
            maxPopupHeight: columnBottomSection.popoutHeight * 0.6
            text: "Thinking level"
            openUpwards: true
            options: levels.map(level => level.name)
            optionValues: levels.map(level => level.value)
            emptyText: "Agent default"
            Binding {
                target: effortSelector
                property: "currentValue"
                value: columnBottomSection.thinkingLevel || columnBottomSection.thinkingInfo?.current || ""
            }
            onValueChanged: value => columnBottomSection.thinkingLevelSelected(value)
        }

        Row {
            id: rowBottomRowActions
            anchors.verticalCenter: parent.verticalCenter
            spacing: bottomModelSelectorRow.spacing

            DActionButton {
                anchors.verticalCenter: parent.verticalCenter

                iconName: "history_off"
                tooltipText: "Clear chat"

                ConfirmModal {
                    id: clearChatConfirm
                }

                onClicked: () => {
                    clearChatConfirm.showWithOptions({
                        title: "Clear Chat",
                        message: "Are you sure you want to clear the current chat history? This action cannot be undone.",
                        confirmText: "Clear",
                        confirmColor: Theme.error,
                        onConfirm: () => columnBottomSection.clearChat()
                    });
                }
            }

            DActionButton {
                anchors.verticalCenter: parent.verticalCenter

                visible: columnBottomSection.showPinButton
                iconName: "push_pin"
                tooltipText: columnBottomSection.popoutSticky ? "Unpin popout" : "Keep popout open"

                iconColor: columnBottomSection.popoutSticky ? Theme.onPrimary : Theme.onSurfaceVariant
                backgroundColor: columnBottomSection.popoutSticky ? Theme.primary : "transparent"

                onClicked: () => {
                    columnBottomSection.toggleSticky()
                }
            }
        }
    }

    StyledText {
        visible: !columnBottomSection.isModelAvailable && columnBottomSection.aiModel !== "" && availableAisModel.count > 0
        color: Theme.error
        font.pixelSize: Theme.fontSizeSmall
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.WordWrap
        anchors.bottomMargin: Theme.spacingM

        function getText() {
            if (availableAisModel.count === 0) {
                return "⚠️ No models are currently available. Please check your API keys and connection.";
            } else {
                return "⚠️ Selected model \"" + columnBottomSection.aiModel + "\" is currently not available";
            }
        }

        text: getText()
    }
}
