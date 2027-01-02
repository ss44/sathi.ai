import QtQuick
import Quickshell.Io

// A fixed reader, independent of the provider and any instructions in its files.
Item {
    id: root
    required property bool personalEnabled
    property var activeJob: null
    onPersonalEnabledChanged: if (!personalEnabled && activeJob) activeJob.finish(null)

    function read(action, key, callback) {
        if (!personalEnabled) return callback(null);
        if (activeJob) activeJob.finish(null);
        activeJob = reader.createObject(root, { callback: callback, command: [
            "python3", "-I", "-S",
            decodeURIComponent(Qt.resolvedUrl("../personal_agents.py").toString().replace(/^file:\/\//, "")),
            action, key
        ] });
        activeJob.running = true;
    }

    Component {
        id: reader
        Process {
            id: job
            required property var callback
            property Timer timeout: Timer {
                interval: 5000
                running: true
                onTriggered: job.finish(null)
            }
            stdout: StdioCollector {
                onStreamFinished: {
                    let data = null;
                    try { data = JSON.parse(text); } catch (e) {}
                    job.finish(data);
                }
            }
            function finish(data) {
                if (!callback) return;
                root.activeJob = null;
                const done = callback;
                callback = null;
                timeout.stop();
                running = false;
                destroy();
                done(data);
            }
        }
    }
}
