import QtQuick
import QtTest
import "../ui"
import "../providers/providers.js" as Providers
import "../providers/httpClient.js" as Http

TestCase {
    id: root
    name: "ChatTabs"

    property var originalRequest
    property var sessions
    property var saved
    property var pending
    property var service: ({
        loadPluginData: (id, key) => saved[key],
        savePluginData: (id, key, value) => {
            if (value === null) delete saved[key];
            else saved[key] = value;
        }
    })

    Component {
        id: factory
        ChatSessions {
            runnerFactory: Component {
                QtObject {
                    function start(args, done) { done({status: "completed", identity: "folder"}); }
                    function stop() {}
                }
            }
            readerFactory: Component {
                QtObject {
                    function read(action, key, done) { done({}); }
                }
            }
            pluginId: "test"
            pluginService: root.service
            defaultModel: "cli|one"
            persist: true
        }
    }

    function init() {
        originalRequest = Http.request;
        Http.request = (method, url, done, data, headers) => {
            if (method === "GET") return done({data: [{id: "chat"}]}, null);
            pending.push({url, data, headers, respond: done, done: text => done({choices: [{message: {content: text}}]}, null)});
            return {abort: () => {}};
        };
        saved = {};
        pending = [];
        Providers.clearProviders();
        Providers.addCustomProvider("acp", "CLI", "", null, false, "cli", "", {
            listModels: cb => cb([{name: "one"}, {name: "two"}]),
            sendChat: (model, instructions, text, cb, effort, history, tabId) => {
                const request = {model, text, cb, history, tabId, aborted: false};
                pending.push(request);
                return {abort: () => request.aborted = true};
            }
        });
        Providers.fetchModelsForInstance("cli", () => {});
        sessions = createTemporaryObject(factory, root);
        verify(sessions);
    }

    function cleanup() {
        Http.request = originalRequest;
        Providers.clearProviders();
    }

    function useProvider(id, type = "openai") {
        Providers.addCustomProvider(type, id, "", "https://" + id + ".invalid", false, id);
        Providers.fetchModelsForInstance(id, () => {});
        sessions.selectModel(id + "|chat");
    }

    function test_overlapping_smart_context_and_fallback() {
        sessions.smartContext = true;
        useProvider("a");
        const first = sessions.current;
        for (let i = 0; i < 6; ++i) first.history.addMessage(i % 2 ? "model" : "user", "only-a");
        const block = first.history.createBlock("topic-a");
        first.sendMessage("question-a");
        sessions.add();
        useProvider("b");
        const second = sessions.current;
        for (let i = 0; i < 6; ++i) second.history.addMessage(i % 2 ? "model" : "user", "only-b");
        second.sendMessage("question-b");
        pending[0].done("[[NEED_CONTEXT: " + block.id + "]]");
        compare(pending[2].url, pending[0].url);
        verify(first.messages.get(1).thinkingStatus.includes("Fetching"));
        verify(second.messages.get(1).thinkingStatus.includes("Checking"));
        pending[1].done("[[NEED_CONTEXT: missing]]");
        compare(pending[3].url, pending[1].url);
        pending[3].done("answer-b");
        pending[2].done("answer-a");
        compare(first.history.getHistory()[7].content, "answer-a");
        compare(second.history.getHistory()[7].content, "answer-b");
        verify(!JSON.stringify(pending[1].data).includes("topic-a"));
        verify(!JSON.stringify(pending[3].data).includes("only-a"));
        verify(!JSON.stringify(pending[2].data).includes("question-b"));
    }

    function test_same_model_separate_history_and_draft() {
        useProvider("shared");
        const first = sessions.current;
        first.draft.text = "private";
        first.draft.submit();
        first.draft.selected = {id: "audit", name: "Audit"};
        first.draft.text = "unfinished";
        sessions.add();
        const second = sessions.current;
        compare(second.draft.selected, null);
        second.draft.text = "other";
        second.draft.submit();
        pending[1].done("reply to other");
        pending[0].done("private answer");
        second.sendMessage("follow up");
        compare(pending[2].data.messages.map(m => m.content).join("/"), "other/reply to other/follow up");
        sessions.select(first);
        compare(first.draft.text, "unfinished");
        compare(first.draft.selected.name, "Audit");
        sessions.clear(first);
        compare(second.history.getHistory().length, 3);
    }

    function test_independent_folder_approval() {
        useProvider("shared");
        sessions.allowCommandTools = true;
        const first = sessions.current;
        first.commands.choose("/first");
        first.sendMessage("list");
        sessions.add();
        const second = sessions.current;
        compare(second.commands.folder, "");
        second.commands.choose("/second");
        compare(second.commands.folder, "/second");
        verify(first.commands.runner !== second.commands.runner);
        second.sendMessage("list");
        for (const request of pending) {
            request.respond({choices: [{message: {role: "assistant", tool_calls: [
                {type: "function", id: "step", function: {name: "list_entries", arguments: "{}"}}
            ]}}]}, null);
        }
        const approval = first.commands.pending;
        verify(!!approval);
        // Force a matching generation as two tabs can advance in lockstep.
        const other = Object.assign({}, second.commands.pending, {token: approval.token});
        first.commands.decide(other, true);
        compare(first.commands.pending, approval);
        sessions.clear(second);
        verify(first.commands.turn);
        compare(first.commands.turn.folder, "/first");
    }

    function test_stateful_identifiers_are_isolated() {
        for (const type of ["hermes", "openclaw"]) {
            useProvider(type, type);
            const first = sessions.current;
            first.sendMessage("private");
            sessions.add();
            sessions.current.sendMessage("other");
            const requests = pending.splice(0);
            const identifier = req => type === "hermes" ? req.headers["X-Hermes-Session-Id"] : req.data.user;
            verify(!!identifier(requests[0]));
            verify(identifier(requests[0]) !== identifier(requests[1]));
            first.sendMessage("follow up");
            compare(identifier(pending.shift()), identifier(requests[0]));
            sessions.clear(first);
            first.sendMessage("new");
            verify(identifier(pending.shift()) !== identifier(requests[0]));
        }
    }

    function test_ollama_base_url() {
        const baseUrl = "http://localhost:11434";
        const urls = [];
        Http.request = (method, url, done, data) => {
            urls.push(url);
            if (method === "GET") done({data: [{id: "local-model"}]}, null);
            else done({choices: [{message: {content: "local answer"}}]}, null);
        };
        Providers.addCustomProvider("openai", "Ollama", "", baseUrl, false, "local");
        Providers.fetchModelsForInstance("local", () => {});
        sessions.selectModel("local|local-model");
        sessions.add();
        sessions.current.sendMessage("local");
        compare(urls[0], baseUrl + "/v1/models");
        compare(urls[1], baseUrl + "/v1/chat/completions");
        compare(sessions.current.messages.get(1).text, "local answer");
    }

    function test_switch_during_requests() {
        const first = sessions.current;
        verify(first.active);
        first.sendMessage("private");
        first.draft.text = "unfinished";
        sessions.add();
        const second = sessions.current;
        compare(second.draft.text, "");
        verify(!first.active);
        compare(second.model, "cli|one");
        sessions.selectModel("cli|two");
        second.sendMessage("other");
        compare(pending.length, 2);
        compare(pending[0].model, "one");
        compare(pending[1].model, "two");
        compare(pending[1].history.getHistory().length, 1);
        pending[0].cb("first answer");
        verify(first.unread);
        verify(second.running);
        verify(second.messages.get(1).isThinking);
        sessions.cycle(-1);
        compare(sessions.current, first);
        verify(!first.unread);
        compare(first.draft.text, "unfinished");
        compare(first.model, "cli|one");
        compare(first.messages.get(1).text, "first answer");
        pending[1].cb("second answer");
        compare(second.history.getHistory()[1].content, "second answer");
        compare(first.history.getHistory().length, 2);
    }

    function test_close_and_clear_abort_only_target() {
        const first = sessions.current;
        first.sendMessage("stay");
        sessions.add();
        const second = sessions.current;
        second.sendMessage("go");
        sessions.close(second);
        compare(sessions.current, first);
        verify(pending[1].aborted);
        verify(!pending[0].aborted);
        sessions.add();
        pending[1].cb("late");
        compare(sessions.current.messages.count, 0);
        compare(sessions.current.history.getHistory().length, 0);
        sessions.clear(first);
        verify(pending[0].aborted);
        pending[0].cb("also late");
        compare(first.messages.count, 0);
        compare(first.history.getHistory().length, 0);
        sessions.close(first);
        sessions.close(sessions.current);
        compare(sessions.tabs.length, 1);
    }

    function test_restore_and_disable_persistence() {
        const first = sessions.current;
        first.history.addMessage("user", "alpha");
        first.history.createBlock("topic A");
        const sessionA = first.history.ensureSessionId("same model");
        sessions.add();
        const second = sessions.current;
        const sessionB = second.history.ensureSessionId("same model");
        verify(sessionA !== sessionB);
        compare(second.history.getBlocks().length, 0);
        second.history.addMessage("user", "beta");
        second.history.createBlock("topic B");
        sessions.selectModel("cli|two");
        second.draft.text = "not saved";
        const restored = createTemporaryObject(factory, root);
        compare(restored.tabs.length, 2);
        compare(restored.current, restored.tabs[1]);
        compare(restored.current.model, "cli|two");
        compare(restored.current.draft.text, "");
        compare(restored.current.messages.get(0).text, "beta");
        compare(restored.current.history.getBlocks()[0].summary, "topic B");
        compare(restored.current.history.ensureSessionId("same model"), sessionB);
        restored.cycle(1);
        compare(restored.current.messages.get(0).text, "alpha");
        compare(restored.current.history.getBlocks()[0].summary, "topic A");
        compare(restored.current.history.ensureSessionId("same model"), sessionA);
        restored.persist = false;
        compare(Object.keys(saved).join(","), "aiModel");
        restored.current.sendMessage("no save");
        compare(Object.keys(saved).join(","), "aiModel");
        restored.persist = true;
        verify(saved.chatTabs);
        compare(JSON.parse(saved.chatHistory).length, 2);
    }

    function test_existing_history_loads_once() {
        saved.chatHistory = JSON.stringify([{role: "user", content: "existing"}]);
        const restored = createTemporaryObject(factory, root);
        compare(restored.current.messages.get(0).text, "existing");
        restored.add();
        compare(restored.current.messages.count, 0);
        restored.close(restored.tabs[0]);
        verify(!saved.chatHistory);
        restored.add();
        compare(restored.current.messages.count, 0);
    }
}
