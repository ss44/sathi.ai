import QtQuick
import Quickshell
import Quickshell.Io
import "../providers/acp.js" as Acp
import "../providers/codexCli.js" as Codex

Process {
    id: wire
    required property bool isCodex
    property var adapter
    property var readyCallback
    property int sequence: 0
    property var pending: ({})
    signal failed(string reason)

    // A chat widget has no project directory. Both protocols require an absolute cwd.
    workingDirectory: Quickshell.cacheDir
    stdinEnabled: true

    property Timer deadline: Timer {
        interval: 30000
        onTriggered: wire.fail("Timed out waiting for " + wire.command[0] + ". Check its path and sign-in.")
    }

    function open(done) {
        adapter = isCodex ? Codex.connect(wire) : Acp.connect(wire);
        readyCallback = done;
        deadline.start();
        running = true;
    }

    onStarted: adapter.initialize(readyCallback)
    onExited: code => fail(command[0] + " exited (code " + code + "). Check the command and CLI sign-in.")

    function send(message) {
        if (!isCodex) message.jsonrpc = "2.0";
        write(JSON.stringify(message) + "\n");
    }

    function request(method, params, callback) {
        var id = ++sequence;
        pending[id] = callback;
        send({id: id, method: method, params: params});
    }

    function unsupported(message) {
        send({id: message.id, error: {code: -32601, message: "Unsupported client method"}});
    }

    function fail(reason) { failed(reason); }

    stdout: SplitParser {
        onRead: line => {
            try {
                var message = JSON.parse(line);
                if (wire.deadline.running) wire.deadline.restart();
                if (message.method) {
                    wire.adapter.receive(message);
                } else if (wire.pending[message.id]) {
                    var callback = wire.pending[message.id];
                    delete wire.pending[message.id];
                    if (message.error) wire.fail(message.error.message || "Agent request failed");
                    else callback(message.result);
                }
            } catch (error) {
                wire.fail("Invalid response from " + wire.command[0] + ": " + error.message);
            }
        }
    }
}
