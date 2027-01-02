import QtQuick
import QtTest
import "../ui"
import "../providers/providers.js" as Providers
import "../providers/httpClient.js" as Http
import "../chatHistory.js" as History

Item {
    width: 500
    height: 600
    property var post
    property var reply
    property var original
    property bool sandbox: true
    property int launches: 0

    QtObject {
        id: runner
        function stop() {}
        function start(args, done) {
            if (args[0] === "probe") return done(sandbox ? {status: "completed"} :
                {status: "unavailable", stderr: "User namespaces disabled"});
            if (args[0] === "identify") return done({identity: "1-2"});
            ++launches;
            done({status: "completed", stdout: launches === 1 ? "photos\nsecret-name" : "400 ./photos",
                  stderr: "", duration: 3, exitCode: 0});
        }
    }
    ChatBackendChat {
        id: backend
        commandRunner: runner
        onNewMessage: (text, error, metadata) => {
            reply = text;
            details.records = metadata.commandRecords || "[]";
        }
    }
    CommandPanel { id: panel; controller: backend.commands; supported: backend.supportsCommands; width: 460 }
    CommandDetails { id: details; width: 460; y: 230 }
    TestCase {
        name: "CommandBackend"
        when: windowShown

        function initTestCase() {
            original = Http.request;
            Http.request = function(method, url, cb, data) {
                if (method === "GET") cb({data: [{id: "model"}]}, null);
                else post = {url: url, data: JSON.parse(JSON.stringify(data)), done: cb};
                return {abort: function() {}};
            };
            Providers.clearProviders();
            Providers.addCustomProvider("openai", "Fixture", "", "https://fixture.invalid", false, "test");
            Providers.fetchModelsForInstance("test", function() {});
            backend.model = "test|model";
        }
        function cleanupTestCase() {
            Http.request = original;
            Providers.clearProviders();
            History.setHistory([]);
        }
        function init() {
            History.setHistory([]);
            backend.allowCommandTools = false;
            launches = 0;
            sandbox = true;
        }
        function test_missing_sandbox() {
            sandbox = false;
            backend.allowCommandTools = true;
            verify(!backend.commands.ready);
            verify(backend.commands.problem.includes("User namespaces disabled"));
            backend.sendMessage("hello");
            verify(!post.data.tools);
            post.done({choices: [{message: {content: "ordinary"}}]}, null);
            compare(reply, "ordinary");
        }
        function test_chat() {
            verify(!backend.commands.allowed);
            backend.allowCommandTools = true;
            backend.commands.choose("/tmp/private-folder");
            backend.sendMessage("What’s taking up space in this folder?");
            compare(post.data.tools.length, 2);
            compare(post.url, "https://fixture.invalid/v1/chat/completions");
            verify(!JSON.stringify(post.data).includes("/tmp/private-folder"));
            var ops = ["list_entries", "summarize_sizes"];
            for (var i = 0; i < 2; ++i) {
                post.done({choices: [{finish_reason: "tool_calls", message: {role: "assistant",
                    tool_calls: [{type: "function", id: "step"+i, function: {name: ops[i], arguments: "{}"}}]}}]}, null);
                wait(20);
                compare(launches, i);
                var actions = panel.children.filter(child => child.visible && child.modelData);
                compare(actions.length, 1);
                mouseClick(actions[0].children[0]);
                compare(launches, i+1);
                var last = post.data.messages[post.data.messages.length-1];
                compare(last.role, "tool");
                compare(last.tool_call_id, "step"+i);
            }
            verify(last.content.includes("400 ./photos"));
            post.done({choices: [{message: {role: "assistant", content: "Photos use 400 KiB."}}]}, null);
            compare(reply, "Photos use 400 KiB.");
            compare(details.steps.length, 2);
            compare(History.getHistory().length, 2);
            verify(!JSON.stringify(History.getHistory()).includes("secret-name"));
            backend.sendMessage("ordinary");
            verify(!post.data.tools);
            verify(!JSON.stringify(post.data).includes("secret-name"));
        }
    }
}
