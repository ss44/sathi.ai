import QtTest
import "../providers/acp.js" as Acp
import "../providers/codexCli.js" as Codex
import "../providers/providers.js" as Providers
import "../chatHistory.js" as History
import "../providers/context.js" as Context

TestCase {
    name: "LocalAgents"

    property var wire
    property var agent
    property var result

    function init() {
        result = null;
        wire = {
            workingDirectory: "/tmp",
            request: function(method, params, done) { wire.last = {method: method, params: params, done: done}; },
            send: function(message) { wire.sent = message; },
            fail: function(reason) { wire.error = reason; },
            unsupported: function(message) { wire.unsupportedId = message.id; }
        };
    }

    function respond(method, value) {
        compare(wire.last.method, method);
        wire.last.done(value);
    }

    function remember(value, sessionId) { result = {value: value, id: sessionId}; }

    function setupAcp() {
        agent = Acp.connect(wire);
        agent.initialize(() => {});
        respond("initialize", {protocolVersion: 1, agentCapabilities: {loadSession: true}});
    }

    function chunk(id, text) {
        agent.receive({method: "session/update", params: {sessionId: id,
            update: {sessionUpdate: "agent_message_chunk", content: {type: "text", text: text}}}});
    }

    function test_acp_discovery_and_context() {
        setupAcp();
        agent.listModels(remember);
        var options = [{category: "model", type: "select", id: "engine", currentValue: "a",
            options: [{group: "models", options: [{name: "A", value: "a"}, {name: "B", value: "b"}]}]}];
        respond("session/new", {sessionId: "one", configOptions: options});
        compare(result.value[1].name, "b");
        agent.chat("b", null, "instruction", "hello", remember);
        compare(wire.last.params.configId, "engine");
        options[0].currentValue = "b";
        respond("session/set_config_option", {configOptions: options});
        compare(wire.last.params.prompt[0].text, "instruction\n\nhello");
        chunk("other", "ignore");
        chunk("one", "first ");
        chunk("one", "answer");
        agent.receive({method: "session/request_permission", id: 5});
        compare(wire.sent.result.outcome.outcome, "cancelled");
        respond("session/prompt", {stopReason: "end_turn"});
        compare(result.value, "first answer");
        agent.chat("b", result.id, "instruction", "follow-up", remember);
        compare(wire.last.params.sessionId, "one");
        compare(wire.last.params.prompt[0].text, "follow-up");
    }

    function test_acp_thinking_depends_on_selected_model() {
        setupAcp();
        var models = {category: "model", type: "select", id: "engine", currentValue: "a",
            options: [{value: "a", name: "A"}, {value: "b", name: "B"}]};
        var thought = {category: "thought_level", type: "select", id: "budget", currentValue: "quick",
            options: [{group: "all", options: [{value: "quick", name: "Quick"}, {value: "deep", name: "Deep"}]}]};
        agent.listModels(remember);
        respond("session/new", {sessionId: "chat", configOptions: [models]});
        compare(result.value[0].thinking.levels.length, 0);
        verify(!result.value[1].thinking);

        agent.inspectThinking("b", remember);
        respond("session/new", {sessionId: "inspection", configOptions: [models]});
        compare(wire.last.params.value, "b");
        respond("session/set_config_option", {configOptions: [thought]});
        compare(result.value.levels[1].value, "deep");
        compare(result.value.current, "quick");

        agent.chat("b", null, "", "hello", remember, "deep");
        compare(wire.last.params.sessionId, "chat");
        respond("session/set_config_option", {configOptions: [thought]});
        compare(wire.last.params.configId, "budget");
        compare(wire.last.params.value, "deep");
        respond("session/set_config_option", {configOptions: [Object.assign({}, thought, {currentValue: "deep"})]});
        respond("session/prompt", {stopReason: "end_turn"});

        agent.chat("b", "chat", "", "follow-up", remember, "removed-level");
        compare(wire.last.method, "session/prompt");
        compare(wire.last.params.sessionId, "chat");
        compare(wire.last.params.prompt[0].text, "follow-up");
    }

    function test_acp_load_does_not_echo_replayed_messages() {
        setupAcp();
        agent.chat("default", "saved", "", "hello", remember);
        chunk("saved", "old answer");
        respond("session/load", {});
        chunk("saved", "new answer");
        respond("session/prompt", {stopReason: "end_turn"});
        compare(result.value, "new answer");
        agent.listModels(remember);
        respond("session/new", {sessionId: "unused"});
        compare(result.value[0].display_name, "Agent default");
    }

    function test_codex_pagination_resume_and_completion() {
        agent = Codex.connect(wire);
        agent.initialize(() => {});
        respond("initialize", {});
        compare(wire.sent.method, "initialized");
        agent.listModels(remember);
        respond("model/list", {data: [{model: "a"}], nextCursor: "more"});
        compare(wire.last.params.cursor, "more");
        respond("model/list", {data: [{model: "b", displayName: "B", defaultReasoningEffort: "low",
            supportedReasoningEfforts: [{reasoningEffort: "low"}, {reasoningEffort: "high"}]}]});
        compare(result.value.length, 2);
        compare(result.value[0].thinking.levels.length, 0);
        compare(result.value[1].thinking.levels[1].value, "high");
        agent.chat("b", "saved", "instructions", "question", remember, "high");
        compare(wire.last.params.sandbox, "read-only");
        compare(wire.last.params.threadId, "saved");
        respond("thread/resume", {thread: {id: "saved"}});
        compare(wire.last.params.effort, "high");
        compare(wire.last.params.input[0].text, "question");
        respond("turn/start", {turn: {id: "turn"}});
        for (var phase of ["commentary", "final_answer"]) {
            agent.receive({method: "item/completed", params: {threadId: "saved", turnId: "turn",
                item: {type: "agentMessage", text: phase, phase: phase}}});
        }
        agent.receive({method: "turn/completed", params: {threadId: "saved", turn: {id: "turn", status: "completed"}}});
        compare(result.value, "final_answer");
        compare(result.id, "saved");
        agent.chat("b", "saved", "", "next", remember);
        compare(wire.last.method, "turn/start");
        verify(!wire.last.params.hasOwnProperty("effort"));
    }

    function test_local_route_skips_smart_context_and_preserves_history() {
        History.setHistory([]);
        Providers.clearProviders();
        Context.setEnabled(true);
        var local = {
            listModels: cb => cb([{name: "a"}, {name: "b"}], null),
            sendChat: (model, instructions, text, cb, effort) => {
                compare(effort, "high");
                cb(text, null);
            }
        };
        Providers.addCustomProvider("acp", "Example", "", null, false, "cli", "b", local);
        Providers.fetchModelsForInstance("cli", models => compare(models[0].id, "cli|b"));
        for (var i = 0; i < 10; i++) History.addMessage("user", "earlier");
        Providers.sendMessage("follow-up", reply => compare(reply, "follow-up"), {
            model: "cli|b", effort: "high", history: History, context: Context
        });
        compare(History.getHistory().length, 11);
        Providers.sendRaw([], "cli|b", (reply, error) => verify(error.length > 0));
        Providers.clearProviders();
        Context.setEnabled(false);
        History.setHistory([]);
    }
}
