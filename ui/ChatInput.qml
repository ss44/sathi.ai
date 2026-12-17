pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Column {
    id: root
    required property var draft
    required property var theme
    required property real pickerHeight
    spacing: theme.spacingS

    function focusInput() {
        editor.forceActiveFocus();
        editor.cursorPosition = editor.length;
    }

    function choose(skill) {
        draft.choose(skill);
        focusInput();
    }

    Rectangle {
        visible: root.draft.picking
        width: parent.width
        height: Math.min(root.pickerHeight, Math.max(56, results.contentHeight + 8))
        radius: root.theme.cornerRadius
        color: root.theme.surfaceContainerHigh
        border.color: root.theme.outlineVariant

        Text {
            anchors.fill: parent
            anchors.margins: root.theme.spacingS
            visible: !results.count
            text: root.draft.problem || (root.draft.discovering ? "Looking for skills…"
                : root.draft.skills.length ? "No matching skills" : "No skills installed in ~/.agents/skills")
            font.pixelSize: root.theme.fontSizeSmall
            color: root.theme.onSurfaceVariant
            wrapMode: Text.Wrap
            verticalAlignment: Text.AlignVCenter
            horizontalAlignment: Text.AlignHCenter
        }

        ListView {
            id: results
            objectName: "skillsList"
            anchors.fill: parent
            anchors.margins: 4
            clip: true
            model: root.draft.matches
            onModelChanged: currentIndex = count ? 0 : -1
            keyNavigationWraps: true
            highlightMoveDuration: 0
            ScrollBar.vertical: ScrollBar {}
            delegate: Rectangle {
                id: row
                required property var modelData
                width: ListView.view.width
                height: details.height + 2 * root.theme.spacingS
                radius: root.theme.cornerRadius
                color: ListView.isCurrentItem || mouse.containsMouse ? root.theme.primaryContainer : "transparent"
                Column {
                    id: details
                    x: root.theme.spacingM
                    width: parent.width - 2 * x
                    anchors.verticalCenter: parent.verticalCenter
                    Text {
                        width: parent.width
                        textFormat: Text.PlainText
                        text: row.modelData.name
                        color: root.theme.surfaceText
                        font.pixelSize: root.theme.fontSizeMedium
                        font.bold: true
                        elide: Text.ElideRight
                    }
                    Text {
                        width: parent.width
                        textFormat: Text.PlainText
                        text: row.modelData.description
                        color: root.theme.onSurfaceVariant
                        font.pixelSize: root.theme.fontSizeSmall
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                    }
                }
                MouseArea {
                    id: mouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.choose(row.modelData)
                }
            }
        }
    }

    Button {
        id: chip
        objectName: "removeSkill"
        visible: !!root.draft.selected && !root.draft.picking
        enabled: !root.draft.preparing
        width: Math.min(implicitWidth, parent.width)
        text: root.draft.selected?.name || ""
        Accessible.name: "Remove skill " + text
        contentItem: Text {
            text: chip.text + "  ×"
            textFormat: Text.PlainText
            color: root.theme.surfaceText
            font.pixelSize: root.theme.fontSizeMedium
            elide: Text.ElideMiddle
        }
        background: Rectangle {
            color: root.theme.primaryContainer
            radius: height / 2
        }
        onClicked: {
            root.draft.selected = null;
            root.draft.problem = "";
            root.focusInput();
        }
    }

    Text {
        visible: !root.draft.picking && !!text
        width: parent.width
        text: root.draft.problem
        textFormat: Text.PlainText
        color: root.theme.error
        font.pixelSize: root.theme.fontSizeSmall
        wrapMode: Text.Wrap
    }

    RowLayout {
        width: parent.width
        spacing: root.theme.spacingS

        TextArea {
            id: editor
            Layout.fillWidth: true
            readOnly: root.draft.preparing
            text: root.draft.text
            onTextChanged: root.draft.text = text
            color: root.theme.surfaceText
            font.pixelSize: root.theme.fontSizeMedium
            selectedTextColor: root.theme.onPrimary
            selectionColor: root.theme.primary
            wrapMode: TextEdit.Wrap
            padding: root.theme.spacingM
            placeholderText: root.draft.selected ? "Add task details…" : root.draft.personalEnabled
                ? "Type a message or /skills…" : "Type a message…"
            placeholderTextColor: activeFocus ? root.theme.primary : root.theme.onSurfaceVariant

            background: Rectangle {
                implicitHeight: root.theme.fieldHeight
                color: root.theme.chipSurface
                radius: root.theme.cornerRadius
                border.width: editor.activeFocus ? root.theme.outlineWidthFocused : root.theme.outlineWidth
                border.color: editor.activeFocus ? root.theme.primary : root.theme.outlineVariant
            }

            Keys.onPressed: event => {
                const enter = event.key === Qt.Key_Return || event.key === Qt.Key_Enter;
                if (root.draft.picking) {
                    if (event.key === Qt.Key_Escape) root.choose(null);
                    else if (event.key === Qt.Key_Down) results.incrementCurrentIndex();
                    else if (event.key === Qt.Key_Up) results.decrementCurrentIndex();
                    else if (enter) {
                        if (results.currentItem) root.choose(results.currentItem.modelData);
                    } else return;
                    event.accepted = true;
                } else if (enter && !(event.modifiers & Qt.ShiftModifier)) {
                    event.accepted = true;
                    root.draft.submit();
                }
            }
        }

        Button {
            id: send
            objectName: "sendSkill"
            visible: root.draft.personalEnabled && !root.draft.picking
            enabled: root.draft.canSend
            text: "Send"
            contentItem: Text {
                text: send.text
                font.pixelSize: root.theme.fontSizeMedium
                color: send.enabled ? root.theme.onPrimary : root.theme.onSurfaceVariant
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
            }
            background: Rectangle {
                implicitHeight: root.theme.fieldHeight
                color: send.enabled ? root.theme.primary : root.theme.chipSurface
                radius: root.theme.cornerRadius
            }
            onClicked: {
                root.draft.submit();
                root.focusInput();
            }
        }
    }
}
