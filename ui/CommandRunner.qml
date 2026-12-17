import QtQuick
import Quickshell.Io

Item {
    id: root
    property var job: null
    readonly property string executable: decodeURIComponent(Qt.resolvedUrl("../commands/runner").toString().slice(7))

    function start(args, done) {
        if (job) return done({status: "unavailable", stderr: "Runner busy."});
        job = factory.createObject(root, {command: [executable].concat(args), callback: done});
        job.deadline.start();
        job.running = true;
    }

    function stop() {
        if (!job) return;
        var old = job;
        job = null;
        old.deadline.stop();
        old.running = false;
        old.destroy();
    }

    Component {
        id: factory
        Process {
            id: process
            property var callback
            property var result: null
            property Timer deadline: Timer {
                interval: 10000
                onTriggered: process.finish()
            }
            stdout: SplitParser {
                onRead: line => {
                    try { process.result = JSON.parse(line); } catch (e) {}
                }
            }
            stderr: SplitParser { onRead: line => {} }
            onExited: Qt.callLater(finish)
            function finish() {
                if (root.job !== process) return;
                var done = callback;
                var value = result || {status: "unavailable", stdout: "", exitCode: null,
                    stderr: "Check the installed runner and folder identity."};
                root.stop();
                done(value);
            }
        }
    }
}
