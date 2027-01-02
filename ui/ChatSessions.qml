pragma ComponentBehavior: Bound
import QtQuick

Item {
    id: root

    required property Component runnerFactory
    required property Component readerFactory
    property bool allowCommandTools: false
    property bool personalEnabled: false
    property string pluginId
    property var pluginService
    property bool persist: false
    property string defaultModel: ""
    property int maxHistory: 20
    property string systemPrompt: ""
    property bool smartContext: false
    property string fastModel: ""
    property var thinkingLevels: ({})

    property var tabs: []
    property ChatBackendChat current: null
    property bool ready: false
    signal received(string text)
    signal resetLocalSessions(int tabId)

    Component {
        id: factory
        ChatBackendChat {
            id: tab
            active: root.current === tab
            commandRunner: root.runnerFactory.createObject(tab)
            personalFiles: root.readerFactory.createObject(tab)
            allowCommandTools: root.allowCommandTools
            personalEnabled: root.personalEnabled
            maxHistory: root.maxHistory
            systemPrompt: root.systemPrompt
            smartContext: root.smartContext
            fastModel: root.fastModel
            thinkingLevel: root.thinkingLevels[model] || ""
            onNewMessage: (text, error, metadata) => {
                if (!metadata.commandRecords) root.received(text);
            }
        }
    }

    function makeTab(id, model, restore = true) {
        const tab = factory.createObject(root, {tabId: id, model: model}) as ChatBackendChat;
        tab.initialize(pluginService, pluginId, persist, restore);
        return tab;
    }

    function initialize() {
        if (!ready || current || !pluginService || !pluginId) return;
        let saved = null;
        if (persist) {
            try {
                saved = JSON.parse(pluginService.loadPluginData(pluginId, "chatTabs") || "null");
            } catch (e) {
                console.warn("[ChatSessions] Invalid tab list:", e);
            }
        }
        const restored = [];
        if (Array.isArray(saved?.tabs)) {
            for (const entry of saved.tabs) {
                if (!Number.isSafeInteger(entry?.id) || entry.id < 0 || entry.id > 2147483647
                    || restored.some(tab => tab.tabId === entry.id)) continue;
                restored.push(makeTab(entry.id, typeof entry.model === "string" ? entry.model : defaultModel));
            }
        }
        tabs = restored.length ? restored : [makeTab(0, defaultModel)];
        current = tabs.find(tab => tab.tabId === saved?.active) || tabs[0];
    }

    Component.onCompleted: {
        ready = true;
        initialize();
    }
    onPluginServiceChanged: initialize()
    onPluginIdChanged: initialize()
    onPersistChanged: {
        if (!current) return;
        for (const tab of tabs) tab.history.setPersistChatHistory(persist);
        if (persist) saveTabs();
        else pluginService.savePluginData(pluginId, "chatTabs", null);
    }

    function saveTabs() {
        if (!persist || !current) return;
        pluginService.savePluginData(pluginId, "chatTabs", JSON.stringify({
            active: current.tabId,
            tabs: tabs.map(tab => ({id: tab.tabId, model: tab.model}))
        }));
    }

    function refreshCommands(reset) {
        for (const tab of tabs) {
            if (reset) tab.commands.reset();
            tab.refreshCommands();
        }
    }

    function selectModel(model) {
        if (!current || current.model === model) return;
        current.model = model;
        pluginService.savePluginData(pluginId, "aiModel", model);
        saveTabs();
    }

    function select(tab) {
        if (!tab || current === tab) return;
        current = tab;
        saveTabs();
    }

    function add() {
        let id = 0;
        while (tabs.some(tab => tab.tabId === id)) ++id;
        const tab = makeTab(id, current.model, false);
        tabs = tabs.concat([tab]);
        select(tab);
    }

    function clear(tab) {
        tab.clearChat();
        resetLocalSessions(tab.tabId);
    }

    function close(tab) {
        const index = tabs.indexOf(tab);
        if (index < 0 || tabs.length === 1) return;
        clear(tab);
        tabs = tabs.filter(item => item !== tab);
        if (current === tab) current = tabs[Math.min(index, tabs.length - 1)];
        saveTabs();
        tab.destroy();
    }

    function cycle(step) {
        select(tabs[(tabs.indexOf(current) + step + tabs.length) % tabs.length]);
    }
}
