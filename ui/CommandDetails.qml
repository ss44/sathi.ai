import QtQuick
import QtQuick.Controls

Column {
    id: details
    property string records: "[]"
    readonly property var steps: JSON.parse(records || "[]")
    visible: steps.length > 0
    Button {
        id: toggle
        text: "Commands (" + details.steps.length + ")"
        checkable: true
    }
    Repeater {
        model: toggle.checked ? details.steps : []
        delegate: TextEdit {
            required property var modelData
            width: details.width
            readOnly: true
            selectByMouse: true
            textFormat: TextEdit.PlainText
            wrapMode: TextEdit.Wrap
            color: toggle.palette.text
            text: {
                var s = modelData;
                return s.name + " · " + s.status + " · " + (s.duration ?? "—") + " ms" +
                    (s.exitCode == null ? "" : " · exit " + s.exitCode) +
                    "\n" + s.command + "\n/folder = " + JSON.stringify(s.folder) +
                    "\nstdout\n" + s.stdout + "\nstderr\n" + s.stderr + "\n";
            }
        }
    }
}
