import QtQuick
import Quickshell
import Quickshell.Io
import "../providers/antigravityUsage.js" as AgUsage

Process {
    id: probe
    required property string executable
    required property var models
    property bool supported: false
    property double lastRead: 0
    signal usageReported(var buckets)
    workingDirectory: Quickshell.cacheDir

    function refresh() {
        if (running || Date.now() - lastRead < 60000) return;
        lastRead = Date.now();
        // Older builds don't have the non-interactive usage subcommand.
        exec([executable, supported ? "usage" : "--version"]);
    }

    property Timer deadline: Timer {
        running: probe.running
        interval: 15000
        onTriggered: probe.running = false
    }

    stdout: StdioCollector { id: output }
    onExited: code => {
        if (code !== 0) return;
        if (!supported) {
            if (AgUsage.supportsUsage(output.text)) {
                supported = true;
                exec([executable, "usage"]);
            }
            return;
        }
        const buckets = AgUsage.parse(output.text, models, Date.now());
        if (Object.keys(buckets).length) usageReported(buckets);
    }
}
