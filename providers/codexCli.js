.import "usage.js" as Usage

// Codex app-server uses newline-delimited RPC and completes turns by notification.
function connect(wire) {
    var threadId = null;
    var turnId = null;
    var messages = [];
    var finish = null;
    var ready = false;
    var buckets = Object.create(null);
    var lastRead = 0;
    var readId = null;

    function report(result, incremental) {
        buckets = Usage.codexBuckets(result, incremental ? buckets : null, Date.now());
        wire.usageReported(buckets);
    }

    // An optional read shares the connection, never the turn's busy flag or deadline.
    function refreshUsage() {
        var now = Date.now();
        if (!ready || now - lastRead < 60000) return;
        lastRead = now;
        if (readId !== null) wire.forget(readId);
        readId = wire.request("account/rateLimits/read", undefined, result => {
            readId = null;
            if (result) report(result, false);
        }, true);
    }

    function listPage(cursor, entries, done) {
        wire.request("model/list", {cursor: cursor}, result => {
            result.data.forEach(item => {
                var levels = (item.supportedReasoningEfforts || []).map(option => {
                    var value = option.reasoningEffort;
                    return {value: value, name: value.charAt(0).toUpperCase() + value.slice(1)};
                });
                entries.push({name: item.model, display_name: item.displayName || item.model,
                    thinking: {levels: levels, current: item.defaultReasoningEffort || ""}});
            });
            if (result.nextCursor) listPage(result.nextCursor, entries, done);
            else done(entries);
        });
    }

    return {
        refreshUsage: refreshUsage,
        initialize: function(done) {
            wire.request("initialize", {clientInfo: {name: "sathi_ai", version: "1"}, capabilities: {}}, () => {
                wire.send({method: "initialized"});
                ready = true;
                done();
            });
        },
        listModels: function(done) { listPage(null, [], done); },
        chat: function(model, previousId, instructions, text, done, effort) {
            function start() {
                messages = [];
                finish = done;
                var params = {threadId: threadId, input: [{type: "text", text: text}]};
                if (effort) params.effort = effort;
                wire.request("turn/start", params, result => {
                    turnId = result.turn.id;
                });
            }
            if (previousId && previousId === threadId) {
                start();
                return;
            }
            var params = {model: model, cwd: wire.workingDirectory, sandbox: "read-only", approvalPolicy: "never"};
            if (instructions) params.developerInstructions = instructions;
            if (previousId) params.threadId = previousId;
            wire.request(previousId ? "thread/resume" : "thread/start", params, result => {
                threadId = result.thread.id;
                start();
            });
        },
        receive: function(message) {
            if (message.id !== undefined) {
                wire.unsupported(message);
                return;
            }
            var p = message.params || {};
            if (message.method === "account/rateLimits/updated" && p.rateLimits) {
                // Don't let a slower, older read overwrite this notification.
                if (readId !== null) wire.forget(readId);
                readId = null;
                report(p, true);
                return;
            }
            if (!finish || p.threadId !== threadId) return;
            if (message.method === "item/completed" && p.turnId === turnId && p.item.type === "agentMessage") {
                messages.push(p.item);
            } else if (message.method === "turn/completed" && p.turn.id === turnId) {
                var done = finish;
                finish = null;
                turnId = null;
                if (p.turn.status !== "completed") {
                    wire.fail((p.turn.error && p.turn.error.message) || "Codex turn " + p.turn.status);
                    return;
                }
                var finalMessages = messages.filter(item => item.phase !== "commentary");
                done(finalMessages.map(item => item.text).join("\n\n"), threadId);
            }
        }
    };
}
