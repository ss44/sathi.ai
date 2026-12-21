import QtQuick

import "../providers/providers.js" as Providers
import "../chatHistory.js" as ChatHistory

Item {
    id: root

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
        runner: root.commandRunner
        allowed: root.allowCommandTools
        onFinished: (text, error, records) => {
            if (!error) ChatHistory.addMessage("model", text, {});
            root.newMessage(text, error, {commandRecords: JSON.stringify(records)});
        }
    }

    property int maxHistory: 20

    property bool running: false
    property string thinkingLevel: ""
    property string model: ""
    property bool useGrounding: false
    property string systemPrompt: ""

    property bool persistChatHistory: false
    property string pluginId
    property var pluginService

    property bool smartContext: false
    property string fastModel: ""

    signal newMessage(string text, bool isError, var metadata)
    signal chatHistoryLoaded(var chatHistory)
    signal routingStatus(string status)

    Component.onCompleted: {
        Providers.setRoutingStatusSink(function(status) {
            console.debug("[ChatBackendChat] Routing status: " + status);
            root.routingStatus(status);
        });
    }

    Component.onDestruction: {
        Providers.setRoutingStatusSink(null);
    }

    // We only ever want to try and load chat once.
    QtObject {
        id: internal
        property bool tryToLoadChat: true
    }

    onMaxHistoryChanged: {
        ChatHistory.setMaxHistory(maxHistory);
    }

    onPersistChatHistoryChanged: {
        ChatHistory.setPersistChatHistory(persistChatHistory);
        tryToLoadChatHistory();       
    }

    onSmartContextChanged: {
        Providers.setSmartContext(smartContext);
    }

    onFastModelChanged: {
        Providers.setFastModel(fastModel);
    }

    onModelChanged: {
        if (commands) commands.reset();
        refreshCommands();
        if (model !== "") {
            console.debug("Model changed: " + model);
            Providers.setModel(model);
        }
    }

    onUseGroundingChanged: {
        Providers.setUseGrounding(useGrounding);
    }

    onSystemPromptChanged: {
        if (commands) commands.reset();
        console.log("System prompt changed: " + systemPrompt);
        Providers.setSystemPrompt(systemPrompt);
    }

    property var currentRequest: null
    property int currentRequestId: 0

    function abortCurrentRequest() {
        commands.cancel();
        root.currentRequestId = root.currentRequestId + 1;
        var req = root.currentRequest;
        root.currentRequest = null;
        if (req && typeof req.abort === 'function') {
            try {
                req.abort();
            } catch (e) {
                console.error("Error aborting XHR: " + e);
            }
        }
    }

    function sendMessage(text, personal) {
        root.currentRequestId = root.currentRequestId + 1;
        var reqId = root.currentRequestId;
        if (model) Providers.setModel(model);
        if (personal && (!personalEnabled || !personal.current())) {
            newMessage("Personal request cancelled because the model or settings changed.", true, {});
            return;
        }
        if (commands.allowed && commands.ready && commands.identity) {
            var provider = Providers.folderProvider(model);
            if (provider) {
                const turn = personal ? Providers.personalTurn(text, personal, Providers.resolveInstance(model), true) : null;
                ChatHistory.addMessage("user", text, turn?.metadata);
                commands.begin(provider, systemPrompt, Providers.requestHistory(turn), turn);
                return;
            }
        }
        var req = Providers.sendMessage(text, function(response, error, metadata) {
            if (reqId !== root.currentRequestId) {
                console.debug("Ignoring response from aborted request. reqId: " + reqId + " current: " + root.currentRequestId);
                return;
            }
            root.currentRequest = null;
            if (error) {
                newMessage("Error: " + error, true, {});
            } else {
                // Smart context orchestration persists both turns itself; adding the
                // model message here would duplicate it in history.
                // Stateful agents (hermes, openclaw) bypass masterHistory internally
                // but we still want to render them in the UI.
                if (!metadata || metadata.smartContext !== true) {
                    ChatHistory.addMessage("model", response, metadata);
                }
                newMessage(response, false, metadata);
            }
        }, thinkingLevel, personal);
        root.currentRequest = req;
    }

    onPluginIdChanged: {
        ChatHistory.setPluginId(pluginId);
        tryToLoadChatHistory()
    }

    onPluginServiceChanged: {
        ChatHistory.setPluginService(pluginService);
        tryToLoadChatHistory()
    }

    /**
     * Attempt to load chat history if we have access to:
     *  - pluginId is set.
     *  - pluginService is set
     *  - persistChatHistory is enabled
     *  - and we haven't attempted to already load chat history previously.
     **/
    
    function tryToLoadChatHistory() {
        console.debug("Trying to load chat history...", pluginId, pluginService, persistChatHistory, internal.tryToLoadChat);

        if (!pluginId || !pluginService || !persistChatHistory || !internal.tryToLoadChat) {
            return;
        }

        try {
            chatHistoryLoaded(ChatHistory.loadChatHistory());
        } catch (e) {
            console.error("Error loading chat history: " + e);
        }

        // Regardless of if we loaded or not based on the persistChatHistory setting,
        // we only want to try it the once at load which is the only time
        // these variables should get set.
        internal.tryToLoadChat = false;
    }

    function clearChat() {
        commands.reset();
        console.debug("Clearing chat history as requested.");
        var currentInstanceId = Providers.resolveInstance() ? Providers.resolveInstance().instance.id : null;
        if (currentInstanceId) {
             ChatHistory.clearSessionForInstance(currentInstanceId);
        }
        ChatHistory.clearChatHistory();
        chatModel.clear();
    }
}
