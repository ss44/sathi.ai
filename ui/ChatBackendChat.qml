import QtQuick
import "../providers/providers.js" as Providers
import "../providers/context.js" as Context
import "../chatHistory.js" as ChatHistory

// Lives for the lifetime of a tab, even when its view is unloaded or detached.
Item {
    id: root

    required property int tabId
    property string model: ""
    property var personalFiles
    property alias draft: draft
    ChatDraft {
        id: draft
        model: root.model
        personalEnabled: root.personalEnabled
        readFiles: (action, key, callback) => root.personalFiles.read(action, key, callback)
        onSubmitted: (text, personal) => root.sendMessage(text, personal)
    }

    property bool personalEnabled: false
    onPersonalEnabledChanged: {
        if (!personalEnabled && commands?.turn?.personal) commands.cancel();
    }
    property bool allowCommandTools: false
    property alias commands: commands
    property bool supportsCommands: false

    function refreshCommands() {
        supportsCommands = !!Providers.folderProvider(model);
    }

    required property var commandRunner
    CommandTurn {
        id: commands
        tabId: root.tabId
        runner: root.commandRunner
        allowed: root.allowCommandTools
        onFinished: (text, error, records) => {
            root.finish(text, error, {commandRecords: JSON.stringify(records)});
        }
    }

    onModelChanged: {
        if (commands) commands.reset();
        refreshCommands();
    }
    onSystemPromptChanged: if (commands) commands.reset()

    property string preview: ""
    property bool unread: false
    property bool active: false
    property bool running: false
    property ListModel messages: ListModel {}
    readonly property var history: ChatHistory
    property var currentRequest: null
    property int requestId: 0

    property int maxHistory: 20
    property string systemPrompt: ""
    property bool smartContext: false
    property string fastModel: ""
    property string thinkingLevel: ""
    signal newMessage(string text, bool isError, var metadata)

    onMaxHistoryChanged: ChatHistory.setMaxHistory(maxHistory)
    onActiveChanged: if (active) unread = false

    function initialize(pluginService, pluginId, persist, restore) {
        ChatHistory.setTabId(tabId);
        ChatHistory.setPluginService(pluginService);
        ChatHistory.setPluginId(pluginId);
        ChatHistory.setMaxHistory(maxHistory);
        if (!persist) return;
        ChatHistory.setPersistChatHistory(true);
        if (restore) {
            for (const message of ChatHistory.loadChatHistory())
                append(message.content, message.role === "user", false, false, message.metadata);
        } else {
            // A reused slot must start empty even after an interrupted close.
            ChatHistory.clearSavedChatHistory();
        }
    }

    function append(text, user, thinking, animate, metadata) {
        if (user && !preview) preview = text.trim().replace(/\s+/g, " ").slice(0, 60);
        messages.append({
            text: text, isUser: user, isThinking: thinking, shouldAnimate: animate,
            thinkingStartTime: thinking ? Date.now() : 0, thinkingStatus: "",
            commandRecords: metadata?.commandRecords || "[]", metadata: metadata || {}
        });
        if (messages.count > 500) messages.remove(0);
    }

    function stopThinking() {
        running = false;
        if (messages.count && messages.get(messages.count - 1).isThinking)
            messages.remove(messages.count - 1);
    }

    function abortCurrentRequest() {
        commands.cancel();
        ++requestId;
        const request = currentRequest;
        currentRequest = null;
        stopThinking();
        if (request && typeof request.abort === "function") {
            try {
                request.abort();
            } catch (e) {
                console.warn("[ChatBackendChat] Error aborting request:", e);
            }
        }
    }

    function finish(text, error, metadata) {
        currentRequest = null;
        stopThinking();
        // Smart context persists the final exchange in a single batch.
        if (!error && !metadata?.smartContext)
            ChatHistory.addMessage("model", text, metadata?.commandRecords ? {} : metadata);
        append(text, false, false, active, metadata);
        unread = !active;
        newMessage(text, error, metadata || {});
    }

    function sendMessage(text, personal) {
        if (!text.trim() && !personal?.skill) return;
        if (running) abortCurrentRequest();
        const id = ++requestId;
        append(text, true, false, false, personal?.skill ? {skillName: personal.skill.name} : {});
        running = true;
        append("", false, true, false);
        if (personal && (!personalEnabled || !personal.current())) {
            finish("Personal request cancelled because the model or settings changed.", true, {});
            return;
        }
        if (commands.allowed && commands.ready && commands.identity) {
            var provider = Providers.folderProvider(model);
            if (provider) {
                const turn = personal ? Providers.personalTurn(text, personal, Providers.resolveInstance(model), true) : null;
                ChatHistory.addMessage("user", text, turn?.metadata);
                commands.begin(provider, systemPrompt, Providers.requestHistory(history, turn), turn);
                return;
            }
        }
        Context.setEnabled(smartContext);
        Context.setFastModel(fastModel);
        const request = Providers.sendMessage(text, (response, error, metadata) => {
            if (id !== root.requestId) return;
            root.finish(error ? "Error: " + error : response, !!error, metadata);
        }, {
            tabId, model, history, context: Context, systemPrompt, effort: thinkingLevel,
            onStatus: status => {
                if (id === root.requestId && root.running)
                    root.messages.setProperty(root.messages.count - 1, "thinkingStatus", status);
            }
        }, personal);
        // Local validation can complete synchronously.
        if (running && id === requestId) currentRequest = request;
    }

    function clearChat() {
        draft.cancel();
        abortCurrentRequest();
        commands.reset();
        ChatHistory.clearChatHistory();
        messages.clear();
        preview = "";
        unread = false;
    }

    Component.onDestruction: abortCurrentRequest()
}
