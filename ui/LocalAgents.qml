import QtQuick
import "../providers/antigravityUsage.js" as AgUsage
import "../chatHistory.js" as ChatHistory

Item {
    id: root
    property var clients: Object.create(null)
    property bool usageVisible: false
    signal usageReported(string providerId, var buckets)

    function refreshUsage() {
        for (var id in clients) clients[id].refreshUsage();
    }

    Timer {
        running: root.usageVisible
        triggeredOnStart: true
        repeat: true
        interval: 120000
        onTriggered: root.refreshUsage()
    }

    Component { id: factory; AgentConnection {} }
    Component { id: usageFactory; AntigravityUsage {} }

    function configure(providers) {
        var next = Object.create(null);
        providers.forEach(p => {
            if (!p || p.enabled === false || (p.type !== "codex" && p.type !== "acp")) return;
            var id = p.id || p.name;
            var key = JSON.stringify([p.type, p.command]);
            if (clients[id] && clients[id].key === key) {
                next[id] = clients[id];
            } else {
                next[id] = makeClient(p, key);
            }
        });
        for (var id in clients) {
            if (clients[id] !== next[id]) clients[id].dispose();
        }
        clients = next;
    }

    function makeClient(provider, key) {
        var wire = null;
        var pending = null;
        var catalog = null;
        var listing = [];
        var usageProbe = null;
        function refreshUsage() {
            if (wire && wire.isCodex) wire.adapter.refreshUsage();
            if (usageProbe) usageProbe.refresh();
        }

        function dispose() {
            if (usageProbe) {
                usageProbe.running = false;
                usageProbe.destroy();
                usageProbe = null;
            }
            close("Local provider configuration changed");
        }

        function close(reason) {
            if (wire) {
                var old = wire;
                wire = null;
                old.deadline.stop();
                old.running = false;
                old.destroy();
            }
            var cb = pending;
            pending = null;
            if (cb) cb(null, reason);
        }

        function run(operation, timeout, callback) {
            if (pending) {
                callback(null, "Local agent is busy");
                return;
            }
            var command = provider.command;
            if (!Array.isArray(command) || !command.length || command.some(s => typeof s !== "string") || !command[0]) {
                callback(null, "Set the executable and arguments for this local provider.");
                return;
            }
            pending = callback;
            var connection = wire;
            function start() {
                if (wire !== connection || pending !== callback) return;
                if (root.usageVisible && wire.isCodex) wire.adapter.refreshUsage();
                wire.deadline.interval = timeout;
                wire.deadline.restart();
                operation(wire.adapter, function(result, sessionId) {
                    if (wire !== connection || pending !== callback) return;
                    wire.deadline.stop();
                    pending = null;
                    callback(result, null, sessionId);
                });
            }
            if (wire) {
                start();
            } else {
                wire = factory.createObject(root, {command: command, isCodex: provider.type === "codex"});
                connection = wire;
                wire.failed.connect(reason => { if (wire === connection) close(reason); });
                wire.usageReported.connect(buckets => {
                    if (wire === connection) root.usageReported(provider.id || provider.name, buckets);
                });
                wire.open(start);
            }
            return {abort: function() { if (pending === callback) close("Request cancelled"); }};
        }

        // The registry annotates and filters models for each provider instance.
        function copyCatalog() {
            return catalog && catalog.map(model => ({name: model.name, display_name: model.display_name}));
        }

        return {
            key: key,
            dispose: dispose,
            refreshUsage: refreshUsage,
            clearSession: function() { if (catalog) close("Chat cleared"); },
            listModels: function(callback) {
                if (catalog) {
                    callback(copyCatalog(), null);
                    return;
                }
                listing.push(callback);
                if (listing.length > 1) return;
                run((agent, done) => agent.listModels(done), 30000, (entries, error) => {
                    catalog = entries;
                    var executable = provider.type === "acp" && AgUsage.executable(provider.command);
                    if (catalog && executable) {
                        usageProbe = usageFactory.createObject(root, {executable, models: catalog});
                        usageProbe.usageReported.connect(buckets => {
                            if (usageProbe) root.usageReported(provider.id || provider.name, buckets);
                        });
                        if (root.usageVisible) usageProbe.refresh();
                    }
                    var callbacks = listing;
                    listing = [];
                    callbacks.forEach(cb => cb(copyCatalog(), error));
                });
            },
            thinkingForModel: function(model, callback) {
                var entry = catalog && catalog.find(item => item.name === model);
                if (!entry || entry.thinking) {
                    callback(entry && entry.thinking);
                    return null;
                }
                // ACP capabilities can change with the model. Inspect in a separate
                // session so switching the picker cannot reconfigure an active chat.
                var probe = factory.createObject(root, {command: provider.command, isCodex: false});
                function stop() {
                    if (!probe) return;
                    var connection = probe;
                    probe = null;
                    connection.deadline.stop();
                    connection.running = false;
                    connection.destroy();
                }
                probe.failed.connect(reason => {
                    if (!probe) return;
                    stop();
                    console.warn("[LocalAgents] Thinking level discovery failed:", reason);
                    callback(null);
                });
                probe.open(() => {
                    if (!probe) return;
                    probe.adapter.inspectThinking(model, info => {
                        if (!probe) return;
                        entry.thinking = info;
                        stop();
                        callback(info);
                    });
                });
                return stop;
            },
            sendChat: function(model, instructions, text, callback, effort) {
                if (effort && provider.type === "codex") {
                    var entry = catalog && catalog.find(item => item.name === model);
                    if (!entry || !entry.thinking.levels.some(level => level.value === effort)) effort = "";
                }
                var scope = JSON.stringify([provider.id || provider.name, key, model]);
                var previous = ChatHistory.getSessionForInstance(scope);
                return run((agent, done) => agent.chat(model, previous, instructions, text, done, effort), 300000,
                    (reply, error, sessionId) => {
                        if (sessionId) ChatHistory.setSessionForInstance(scope, sessionId);
                        callback(reply, error || (reply ? null : "The agent returned no text."), {});
                    });
            }
        };
    }
}
