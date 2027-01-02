pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Templates as T
import qs.Common
import qs.DCommon.Widgets
import qs.Modals.Common

Item {
    id: bar
    required property ChatSessions sessions
    required property var models
    property bool vertical: false
    readonly property int size: Math.max(32, Theme.buttonHeightXS)
    readonly property var icons: ["💬", "🌱", "🚀", "🌙", "🧩", "🐙", "🎨", "🍋",
                                  "🪐", "🌊", "🦊", "💡", "🌵", "🦋", "🍉", "🎧"]
    signal focusRequested()

    function description(tab) {
        let name = tab.model.split("|").pop() || "Select a model";
        for (let i = 0; i < models.count; ++i) {
            const model = models.get(i);
            if (model.id === tab.model) {
                name = model.providerName + " · " + model.display_name;
                break;
            }
        }
        return name + "\n" + (tab.preview || "New chat")
            + (tab.running ? "\nWaiting for reply" : tab.unread ? "\nNew reply" : "");
    }

    function requestClose(tab) {
        if (!tab || sessions.tabs.length < 2) return;
        if (!tab.messages.count && !tab.draft.text && !tab.draft.selected) {
            sessions.close(tab);
            focusRequested();
            return;
        }
        confirm.showWithOptions({
            title: "Close chat?",
            message: "This removes the conversation and its draft from Sathi. Any pending reply will be cancelled.",
            confirmText: "Close chat",
            confirmColor: Theme.error,
            onConfirm: () => {
                sessions.close(tab);
                bar.focusRequested();
            }
        });
    }

    ConfirmModal { id: confirm }

    ListView {
        id: list
        readonly property real extent: Math.max(0, Math.min(count * bar.size,
            bar.vertical ? bar.height - actions.height : bar.width - actions.width))
        width: bar.vertical ? bar.size : extent
        height: bar.vertical ? extent : bar.size
        orientation: bar.vertical ? ListView.Vertical : ListView.Horizontal
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        model: bar.sessions.tabs
        currentIndex: bar.sessions.tabs.indexOf(bar.sessions.current)
        keyNavigationEnabled: false
        highlightMoveDuration: 0
        onOrientationChanged: Qt.callLater(revealCurrent)
        onExtentChanged: Qt.callLater(revealCurrent)

        function revealCurrent() {
            if (currentIndex >= 0) positionViewAtIndex(currentIndex, ListView.Contain);
        }

        delegate: T.Button {
            id: button
            required property var modelData
            width: bar.size
            height: bar.size
            hoverEnabled: true
            focusPolicy: Qt.StrongFocus
            Accessible.role: Accessible.PageTab
            Accessible.name: bar.description(modelData)
            Accessible.selected: modelData.active
            ToolTip.visible: hovered || visualFocus
            ToolTip.delay: 450
            // Keep user-supplied preview text out of Qt's rich-text parser.
            ToolTip.text: Accessible.name.replace(/</g, "‹")
            background: Rectangle {
                anchors.fill: parent
                anchors.margins: 2
                radius: Theme.cornerRadius
                color: button.modelData.active ? Theme.primary : button.hovered ? Theme.chipSurface : "transparent"
                border.width: button.visualFocus ? 1 : 0
                border.color: Theme.surfaceText
            }
            contentItem: Text {
                readonly property int number: button.modelData.tabId
                text: bar.icons[number] || String(number + 1)
                textFormat: Text.PlainText
                font.pixelSize: Theme.fontSizeMedium
                color: button.modelData.active ? Theme.onPrimary : Theme.surfaceText
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
            }
            Rectangle {
                anchors.right: parent.right
                anchors.top: parent.top
                width: 8
                height: 8
                radius: 4
                border.width: 2
                border.color: Theme.primary
                color: button.modelData.unread ? Theme.primary : Theme.chipSurface
                visible: button.modelData.unread || button.modelData.running
            }
            HoverHandler { cursorShape: Qt.PointingHandCursor }
            onClicked: {
                bar.sessions.select(modelData);
                bar.focusRequested();
            }
            TapHandler {
                acceptedButtons: Qt.MiddleButton
                onTapped: bar.requestClose(button.modelData)
            }
        }
    }

    Grid {
        id: actions
        x: bar.vertical ? 0 : list.width
        y: bar.vertical ? list.height : 0
        columns: bar.vertical ? 1 : 2

        DActionButton {
            width: bar.size
            height: bar.size
            iconName: "add"
            tooltipText: "New chat (Ctrl+T)"
            Accessible.name: tooltipText
            onClicked: {
                bar.sessions.add();
                bar.focusRequested();
            }
        }
        DActionButton {
            visible: bar.sessions.tabs.length > 1
            width: bar.size
            height: bar.size
            iconName: "close"
            tooltipText: "Close current chat"
            Accessible.name: tooltipText
            onClicked: bar.requestClose(bar.sessions.current)
        }
    }
}
