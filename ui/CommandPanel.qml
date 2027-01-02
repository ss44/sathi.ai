import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Layouts

ColumnLayout {
    id: panel
    required property var controller
    property bool supported: false
    visible: controller.allowed && (supported || !!controller.turn)
    spacing: 3
    FolderDialog {
        id: picker
        property var target
        onAccepted: {
            if (target !== panel.controller) return;
            var url = selectedFolder.toString();
            if (url.startsWith("file:///")) panel.controller.choose(decodeURIComponent(url.slice(7)));
        }
    }
    ScrollView {
        Layout.fillWidth: true
        Layout.preferredHeight: Math.min(summary.implicitHeight, 128)
        visible: summary.text !== ""
        clip: true
        contentWidth: availableWidth
        Label {
            id: summary
            width: parent.width
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            text: {
                var c = panel.controller;
                var s = c.pending || c.active;
                if (s) return (s.name === "list_entries" ? "List entries, including hidden names"
                    : "Summarize sizes recursively in KiB") + "  ·  " + s.command
                    + "\nRead-only /folder = " + JSON.stringify(s.folder)
                    + "\nSend up to 8 KiB per stream to " + s.provider;
                if (c.turn) return "Waiting for provider…";
                return c.problem || (c.folder ? "Next message · " + JSON.stringify(c.folder) : "");
            }
        }
    }
    RowLayout {
        visible: !panel.controller.turn && panel.controller.ready
        Button {
            text: panel.controller.folder ? "Change folder" : "Choose folder"
            onClicked: {
                picker.target = panel.controller;
                picker.open();
            }
        }
        Button {
            visible: !!panel.controller.folder
            text: "Remove"
            onClicked: panel.controller.reset()
        }
    }
    Repeater {
        model: panel.controller.pending ? [panel.controller.pending] : []
        delegate: RowLayout {
            required property var modelData
            Button {
                text: "Run once"
                onClicked: panel.controller.decide(modelData, true)
            }
            Button {
                text: "Deny"
                onClicked: panel.controller.decide(modelData, false)
            }
        }
    }
    Button {
        visible: !!panel.controller.turn && !panel.controller.pending
        text: "Stop"
        onClicked: panel.controller.cancel()
    }
}
