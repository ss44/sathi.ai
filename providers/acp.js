// One adapter per stdio connection. The agent owns the contents of each session.
function connect(wire) {
    var capabilities = {};
    var sessions = Object.create(null);
    var unusedSession = null;
    var activeId = null;
    var reply = "";

    function newSession(done) {
        wire.request("session/new", {cwd: wire.workingDirectory, mcpServers: []}, done);
    }

    function modelOption(session) {
        return (session.configOptions || []).find(option => option.category === "model" && option.type === "select");
    }

    function choices(option) {
        var values = [];
        (option.options || []).forEach(group => {
            (group.options || [group]).forEach(item => values.push({value: item.value, name: item.name}));
        });
        return values;
    }

    function thoughtOption(session) {
        var options = (session.configOptions || []).filter(option => option.type === "select");
        return options.find(option => option.category === "thought_level")
            || options.find(option => ["thought_level", "thinking_level", "reasoning_effort"].includes(option.id));
    }

    function thinking(session) {
        var option = thoughtOption(session);
        return option ? {levels: choices(option), current: option.currentValue} : {levels: [], current: ""};
    }

    function models(session) {
        var option = modelOption(session);
        var entries = [];
        if (option) {
            entries = choices(option).map(item => ({name: item.value, display_name: item.name}));
        } else if (session.models) {
            entries = session.models.availableModels.map(item => ({name: item.modelId, display_name: item.name}));
        }
        if (!entries.length) entries.push({name: "default", display_name: "Agent default"});
        var current = option ? option.currentValue : session.models ? session.models.currentModelId : "default";
        entries.forEach(entry => {
            if (entry.name === current) entry.thinking = thinking(session);
        });
        return entries;
    }

    function selectModel(session, model, done) {
        var option = modelOption(session);
        if (option && option.currentValue !== model) {
            wire.request("session/set_config_option", {sessionId: session.sessionId, configId: option.id, value: model}, result => {
                session.configOptions = result.configOptions;
                done();
            });
        } else if (!option && session.models && session.models.availableModels.length && session.models.currentModelId !== model) {
            wire.request("session/set_model", {sessionId: session.sessionId, modelId: model}, () => {
                session.models.currentModelId = model;
                done();
            });
        } else {
            done();
        }
    }

    function prompt(session, message, effort, done) {
        function send() {
            activeId = session.sessionId;
            reply = "";
            wire.request("session/prompt", {sessionId: activeId, prompt: [{type: "text", text: message}]}, result => {
                activeId = null;
                if (result.stopReason !== "end_turn" && result.stopReason !== "max_tokens") {
                    wire.fail("Agent stopped the turn (" + result.stopReason + ")");
                    return;
                }
                done(reply, session.sessionId);
            });
        }
        var option = thoughtOption(session);
        if (effort && option && option.currentValue !== effort && choices(option).some(item => item.value === effort)) {
            wire.request("session/set_config_option", {sessionId: session.sessionId, configId: option.id, value: effort}, result => {
                session.configOptions = result.configOptions;
                send();
            });
        } else {
            send();
        }
    }

    return {
        initialize: function(done) {
            wire.request("initialize", {protocolVersion: 1, clientCapabilities: {}}, result => {
                if (result.protocolVersion !== 1) {
                    wire.fail("Unsupported ACP version " + result.protocolVersion);
                    return;
                }
                capabilities = result.agentCapabilities || {};
                done();
            });
        },
        listModels: function(done) {
            newSession(session => {
                unusedSession = session;
                done(models(session));
            });
        },
        inspectThinking: function(model, done) {
            newSession(session => {
                sessions[session.sessionId] = session;
                selectModel(session, model, () => done(thinking(session)));
            });
        },
        chat: function(model, previousId, instructions, text, done, effort) {
            function start(session) {
                sessions[session.sessionId] = session;
                var message = !previousId && instructions ? instructions + "\n\n" + text : text;
                selectModel(session, model, () => prompt(session, message, effort, done));
            }
            if (previousId && sessions[previousId]) {
                start(sessions[previousId]);
            } else if (previousId && capabilities.loadSession) {
                wire.request("session/load", {sessionId: previousId, cwd: wire.workingDirectory, mcpServers: []}, result => {
                    result.sessionId = previousId;
                    start(result);
                });
            } else if (previousId) {
                wire.fail("This agent cannot reload the previous session. Clear chat to start a new conversation.");
            } else if (unusedSession) {
                var session = unusedSession;
                unusedSession = null;
                start(session);
            } else {
                newSession(start);
            }
        },
        receive: function(message) {
            var p = message.params || {};
            if (message.method === "session/request_permission") {
                wire.send({id: message.id, result: {outcome: {outcome: "cancelled"}}});
            } else if (message.id !== undefined) {
                wire.unsupported(message);
            } else if (message.method === "session/update" && p.update.sessionUpdate === "config_option_update") {
                var session = sessions[p.sessionId];
                if (session) session.configOptions = p.update.configOptions;
            } else if (activeId && p.sessionId === activeId && message.method === "session/update") {
                var update = p.update;
                if (update.sessionUpdate === "agent_message_chunk" && update.content.type === "text")
                    reply += update.content.text;
            }
        }
    };
}
