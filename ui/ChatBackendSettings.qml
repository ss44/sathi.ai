import QtQuick
import "../providers/providers.js" as Providers
import "../providers/crypto.js" as Crypto

Item {
    id: root
    property var customProviders: []
    
    // Legacy properties for backward compatibility
    property string geminiApiKey: ""
    property string openaiApiKey: ""
    property string ollamaUrl: ""
    property string lmstudioUrl: ""
    property string anthropicApiKey: ""

    property bool chatVisible: false
    property var modelUsage: Object.create(null)
    property var accountUsage: Object.create(null)
    readonly property var usage: ({models: modelUsage, accounts: accountUsage})

    function refreshUsage() { localAgents.refreshUsage(); }

    property string selectedModel: ""
    property var thinkingInfo: null
    property var _inspectedModel: null
    property var _stopInspection: null

    onSelectedModelChanged: refreshThinking()
    Component.onDestruction: {
        Providers.setUsageSink(null);
        if (_stopInspection) _stopInspection();
    }

    function refreshThinking() {
        var selected = selectedModel ? Providers.resolveInstance(selectedModel) : null;
        var model = selected && selected.model;
        if (model === _inspectedModel) return;
        _inspectedModel = model;
        if (_stopInspection) _stopInspection();
        _stopInspection = null;
        thinkingInfo = null;
        if (selected && selected.instance.localAgent) {
            _stopInspection = selected.instance.localAgent.thinkingForModel(model.name, info => {
                if (model === _inspectedModel) thinkingInfo = info;
            });
        }
    }

    signal newModels(string modelData)
    signal clearingModels()
    signal localAgentError(string provider, string reason)

    LocalAgents {
        id: localAgents
        usageVisible: root.chatVisible
        onUsageReported: (id, buckets) => {
            root.accountUsage[id] = buckets;
            root.accountUsageChanged();
        }
    }
    
    property string _lastHash: ""
    
    Timer {
        id: loadTimer
        interval: 2000 // Increased to 2 seconds for a better debounce when typing filters or keys
        running: false
        repeat: false
        onTriggered: doLoadProviders()
    }

    onCustomProvidersChanged: loadTimer.restart()
    onGeminiApiKeyChanged: loadTimer.restart()
    onOpenaiApiKeyChanged: loadTimer.restart()
    onOllamaUrlChanged: loadTimer.restart()
    onLmstudioUrlChanged: loadTimer.restart()
    onAnthropicApiKeyChanged: loadTimer.restart()
    
    Component.onCompleted: {
        Providers.setUsageSink((id, windows) => {
            root.modelUsage[id] = windows;
            root.modelUsageChanged();
        });
        loadTimer.restart();
    }
    
    function doLoadProviders() {
        let currentHash = JSON.stringify(customProviders) + "|" + geminiApiKey + "|" + openaiApiKey + "|" + ollamaUrl + "|" + lmstudioUrl + "|" + anthropicApiKey;
        if (currentHash === _lastHash) {
            console.info("[ChatBackendSettings] Settings unchanged, skipping reload");
            return;
        }
        _lastHash = currentHash;
        
        console.info("[ChatBackendSettings] Debounced doLoadProviders triggered. Settings changed.");
        Providers.clearProviders();
        modelUsage = Object.create(null);
        accountUsage = Object.create(null);
        refreshThinking();
        clearingModels();
        
        let hasCustom = customProviders && customProviders.length > 0;
        
        localAgents.configure(customProviders || []);
        if (hasCustom) {
            console.info("[ChatBackendSettings] Loading " + customProviders.length + " custom providers");
            for (let i = 0; i < customProviders.length; i++) {
                let p = customProviders[i];
                if (!p || !p.type || p.enabled === false) continue;
                
                if (p.type === "acp" && (!p.command || !p.command.length)) continue;

                // Decrypt credential
                let rawCred = Crypto.decodeKey(p.credential);
                let pid = p.id || p.name;
                
                Providers.addCustomProvider(p.type, p.name, rawCred, p.url, p.useGrounding, pid, p.modelFilter, localAgents.clients[pid]);
                Providers.fetchModelsForInstance(pid, (models, error) => {
                    if (error && localAgents.clients[pid]) localAgentError(p.name, error);
                    processModels(models, error);
                });
            }
        } else {
            console.info("[ChatBackendSettings] No custom providers found, checking legacy keys");
            // Legacy loading
            if (geminiApiKey !== "") {
                Providers.addCustomProvider("gemini", "Gemini", geminiApiKey, null, true, "legacy_gemini");
                Providers.fetchModelsForInstance("legacy_gemini", processModels);
            }
            if (openaiApiKey !== "") {
                Providers.addCustomProvider("openai", "OpenAI", openaiApiKey, "https://api.openai.com", false, "legacy_openai");
                Providers.fetchModelsForInstance("legacy_openai", processModels);
            }
            if (anthropicApiKey !== "") {
                Providers.addCustomProvider("anthropic", "Anthropic", anthropicApiKey, null, false, "legacy_anthropic");
                Providers.fetchModelsForInstance("legacy_anthropic", processModels);
            }
            if (ollamaUrl !== "") {
                Providers.addCustomProvider("openai", "Ollama", "", ollamaUrl, false, "legacy_ollama");
                Providers.fetchModelsForInstance("legacy_ollama", processModels);
            }
            if (lmstudioUrl !== "") {
                Providers.addCustomProvider("openai", "LM Studio", "", lmstudioUrl, false, "legacy_lmstudio");
                Providers.fetchModelsForInstance("legacy_lmstudio", processModels);
            }
        }
    }

    function processModels (models, error) {
        refreshThinking();
        if (models) {
            newModels(JSON.stringify(models));
        } else {
            newModels("[]");
        }
    }

    function clearLocalSessions(tabId) {
        for (var id in localAgents.clients) localAgents.clients[id].clearSession(tabId);
    }

    function isModelAvailable(modelName) {
        return Providers.isModelLoaded(modelName);
    }

    function fetchModels() {
        Providers.listModels(function(models, error) {
             if (models) {
                 newModels(JSON.stringify(models), false);
             } else {
                 newModels("[]", false);
             }
        });
    }

    function sendMessage(text) {
        // No-op
    }
}
