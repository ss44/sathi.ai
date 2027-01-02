import QtQuick
import QtTest
import "../ui" as Ui
import "../providers/providers.js" as Providers
import "../chatHistory.js" as History
import "../providers/context.js" as Context

Item {
    width: 380
    height: 320
    id: root
    property var reads
    property var requests
    property var respond
    property var pending
    property string error
    property var fixtures: [
        {id: "alpha", name: "alpha", description: "Proofread text", document: "Private alpha body"},
        {id: "beta", name: "beta", description: "Explain charts", document: "Private beta body"}
    ]

    function reader(action, key, done) {
        reads.push([action, key]);
        if (action === "list")
            done({skills: fixtures.map(s => ({id: s.id, name: s.name, description: s.description}))});
        else
            done({preferences: "Private preferences", skill: fixtures.find(s => s.id === key)});
    }

    Ui.ChatDraft {
        id: draft
        readFiles: root.reader
        onSubmitted: (message, personal) => Providers.sendMessage(message, (reply, reason) => {
            root.error = reason || "";
        }, {history: History, context: Context, systemPrompt: "System", model: draft.model}, personal)
    }

    Ui.ChatInput {
        id: composer
        width: parent.width
        draft: draft
        pickerHeight: 150
        theme: ({
            spacingS: 6, spacingM: 10, fieldHeight: 40, cornerRadius: 8,
            fontSizeMedium: 14, fontSizeSmall: 12, outlineWidth: 1, outlineWidthFocused: 2,
            primary: "blue", onPrimary: "white", onSurfaceVariant: "gray", surfaceText: "black",
            surfaceContainerHigh: "white", outlineVariant: "gray", chipSurface: "white",
            primaryContainer: "lightblue", error: "red"
        })
    }

    TestCase {
        name: "PersonalAgents"
        when: windowShown
        property var original

        function initTestCase() {
            original = Providers.ProviderRegistry.openai;
            Providers.ProviderRegistry.openai = {
                listModels: cb => cb([{name: "chat"}], null),
                setModel: () => {},
                sendChat: (messages, system, cb, config) => {
                    root.requests.push({messages, system, url: config.baseUrl});
                    root.respond(cb);
                }
            };
            Providers.clearProviders();
            Providers.addCustomProvider("openai", "Mock", "", "mock", false, "mock");
            Providers.fetchModelsForInstance("mock", () => {});
            draft.model = "mock|chat";
        }

        function cleanupTestCase() {
            Providers.ProviderRegistry.openai = original;
            Providers.clearProviders();
            Context.setEnabled(false);
            History.clearChatHistory();
        }

        function init() {
            draft.cancel();
            draft.text = "";
            draft.readFiles = root.reader;
            root.reads = [];
            root.requests = [];
            root.error = "";
            root.respond = cb => cb("OK", null, {});
            History.clearChatHistory();
            Context.setEnabled(false);
            composer.focusInput();
        }

        function cleanup() {
            draft.personalEnabled = false;
        }

        function openPicker() {
            draft.personalEnabled = true;
            draft.text = "/skills";
            tryCompare(draft, "picking", true);
            compare(draft.matches.length, 2);
            wait(1);
        }

        function test_default_off() {
            verify(!draft.personalEnabled);
            draft.text = "/skills";
            verify(!draft.picking);
            keyClick(Qt.Key_Return);
            compare(root.reads.length, 0);
            compare(root.requests[0].messages[0].content, "/skills");
        }

        function test_keyboard_and_private_send() {
            openPicker();
            keyClick(Qt.Key_Down);
            keyClick(Qt.Key_Up);
            keyClick(Qt.Key_Down);
            keyClick(Qt.Key_Return);
            compare(draft.selected.name, "beta");
            compare(draft.text, "");
            compare(root.requests.length, 0);
            compare(root.reads, [["list", ""]]);
            keyClick(Qt.Key_A);
            compare(draft.text, "a");
            const send = findChild(composer, "sendSkill");
            mouseClick(send);
            compare(root.reads[1], ["send", "beta"]);
            compare(root.requests.length, 1);
            const request = root.requests[0];
            compare(request.system, "System");
            compare(request.messages[0].role, "user");
            const sent = request.messages[0].content;
            verify(sent.includes("Private beta body"));
            verify(sent.includes("Private preferences"));
            verify(sent.endsWith("\na"));
            verify(!sent.includes("alpha"));
            verify(!sent.includes("Proofread"));
            compare(draft.selected, null);
            const history = History.getHistory();
            compare(history[0].metadata.skillName, "beta");
            compare(history[0].content, "a");
            verify(!JSON.stringify(history).includes("Private"));
            draft.personalEnabled = false;
            draft.text = "next";
            draft.submit();
            verify(!JSON.stringify(root.requests[1]).includes("Private"));
            verify(!JSON.stringify(root.requests[1]).includes("beta"));
        }

        function test_search_escape_mouse_and_remove() {
            draft.personalEnabled = true;
            draft.text = "explain /skills";
            verify(!draft.picking);
            openPicker();
            draft.text = "/skills missing";
            compare(draft.matches.length, 0);
            keyClick(Qt.Key_Return);
            verify(draft.picking);
            keyClick(Qt.Key_Escape);
            verify(!draft.picking);
            openPicker();
            draft.text = "/skills CHARTS";
            compare(draft.matches.length, 1);
            const list = findChild(composer, "skillsList");
            tryCompare(list, "count", 1);
            mouseClick(list.currentItem);
            compare(draft.selected.name, "beta");
            mouseClick(findChild(composer, "removeSkill"));
            compare(draft.selected, null);
            compare(root.requests.length, 0);
        }

        function test_disabled_before_send_and_during_read() {
            openPicker();
            keyClick(Qt.Key_Enter);
            compare(draft.selected.name, "alpha");
            draft.text = "keep this";
            draft.personalEnabled = false;
            compare(draft.selected, null);
            draft.submit();
            compare(root.reads.length, 1);
            compare(root.requests[0].messages[0].content, "keep this");

            openPicker();
            keyClick(Qt.Key_Return);
            draft.readFiles = (action, key, done) => { root.pending = done; };
            draft.submit();
            draft.personalEnabled = false;
            draft.personalEnabled = true;
            root.pending({skill: root.fixtures[0]});
            compare(root.requests.length, 1);
            compare(draft.selected, null);
        }

        function test_skill_only_then_preferences_only() {
            draft.personalEnabled = true;
            for (const letter of "/skills alpha") keyClick(letter);
            tryCompare(draft, "picking", true);
            compare(draft.matches.length, 1);
            keyClick(Qt.Key_Return);
            keyClick(Qt.Key_Return);
            compare(root.requests.length, 1);
            verify(root.requests[0].messages[0].content.includes("Private alpha body"));
            draft.text = "next";
            draft.submit();
            compare(root.requests[1].messages.length, 1);
            verify(root.requests[1].messages[0].content.includes("Private preferences"));
            verify(!JSON.stringify(root.requests[1]).includes("alpha"));
        }

        function test_delayed_discovery_after_dismissal() {
            draft.personalEnabled = true;
            draft.readFiles = (action, key, done) => { root.pending = done; };
            draft.text = "/skills";
            keyClick(Qt.Key_Escape);
            root.pending({skills: root.fixtures});
            compare(draft.skills.length, 0);
            compare(root.requests.length, 0);
        }

        function test_missing_skill_and_empty_directory() {
            openPicker();
            keyClick(Qt.Key_Return);
            draft.readFiles = (action, key, done) => done({});
            draft.text = "still here";
            draft.submit();
            verify(draft.problem.includes("alpha"));
            compare(draft.text, "still here");
            draft.text = "/skills";
            compare(draft.matches.length, 0);
            keyClick(Qt.Key_Return);
            compare(root.requests.length, 0);
        }

        function test_smart_context_and_summary() {
            Context.setEnabled(true);
            for (let i = 0; i < 6; ++i) History.addMessage(i % 2 ? "model" : "user", "old");
            const block = History.createBlock("prior");
            History.assignMessages(block.id, History.getHistory().map(m => m.id));
            root.respond = cb => cb(root.requests.length === 1 ? "[[NEED_CONTEXT: " + block.id + "]]" : "OK", null, {});
            openPicker();
            keyClick(Qt.Key_Return);
            draft.text = "task";
            draft.submit();
            compare(root.requests.length, 3);
            for (const req of root.requests.slice(0, 2)) {
                verify(JSON.stringify(req.messages).includes("Private alpha body"));
                verify(!JSON.stringify(req).includes("beta"));
            }
            verify(!JSON.stringify(root.requests[2]).includes("Private"));
            verify(!JSON.stringify(History.getHistory()).includes("Private"));
            compare(History.getHistory()[6].metadata.skillName, "alpha");
        }

        function test_agent_with_independent_tools_is_blocked() {
            const agent = {
                listModels: cb => cb([{name: "agent"}], null),
                sendChat: () => fail("Personal files must stay out of agent-owned sessions")
            };
            Providers.addCustomProvider("acp", "Agent", "", null, false, "local", "", agent);
            Providers.fetchModelsForInstance("local", () => {});
            draft.model = "local|agent";
            draft.personalEnabled = true;
            draft.text = "task";
            draft.submit();
            draft.model = "mock|chat";
            verify(root.error.includes("own tools"));
            compare(History.getHistory().length, 0);
        }

        function test_smart_fallback_keeps_one_turn() {
            Context.setEnabled(true);
            for (let i = 0; i < 6; ++i) History.addMessage("user", "old");
            root.respond = cb => root.requests.length === 1 ? cb(null, "failed") : cb("OK", null, {});
            openPicker();
            keyClick(Qt.Key_Return);
            draft.text = "use this";
            draft.submit();
            compare(root.requests.length, 2);
            verify(JSON.stringify(root.requests[1]).includes("Private alpha body"));
            compare(History.getHistory()[6].metadata.skillName, "alpha");
            verify(!JSON.stringify(History.getHistory()).includes("Private"));
        }

        function test_disabled_before_smart_fallback() {
            Context.setEnabled(true);
            for (let i = 0; i < 6; ++i) History.addMessage("user", "old");
            root.respond = cb => { root.pending = cb; };
            openPicker();
            keyClick(Qt.Key_Return);
            draft.submit();
            draft.personalEnabled = false;
            root.pending(null, "failed");
            compare(root.requests.length, 1);
            verify(root.error.includes("cancelled"));
        }
    }
}
