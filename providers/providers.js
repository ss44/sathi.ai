.pragma library
.import "gemini.js" as Gemini
.import "openai.js" as OpenAI
.import "anthropic.js" as Anthropic
.import "hermes.js" as Hermes
.import "openclaw.js" as OpenClaw
.import "context.js" as Context
.import "usage.js" as Usage
.import "../chatHistory.js" as ChatHistory

var ProviderRegistry = {
    "gemini": Gemini,
    "openai": OpenAI,
    "anthropic": Anthropic,
    "hermes": Hermes,
    "openclaw": OpenClaw
};

var loadedModels = {};
var modelKey = "";
var systemPrompt = "";

// customProviderInstances stores { type, name, credential }
var customProviderInstances = {};

// UI sink for smart context routing status (set by ChatBackendChat).
var routingStatusSink = null;
var usageSink = null;

function setUsageSink(sink) {
    usageSink = sink;
}

// Capture the dispatched model, including smart-context legs. Selection can change
// before the response arrives, and settings may even replace the whole instance.
function observeUsage(instance, model) {
    return function(xhr) {
        if (!usageSink || customProviderInstances[instance.id] !== instance) return;
        var windows = Usage.fromHeaders(xhr, Date.now());
        if (windows.length || xhr.status === 200 || xhr.status === 429)
            usageSink(model.id, windows);
    };
}

Context.init({
    sendRaw: sendRaw,
    calculateCost: calculateCost,
    getSystemPrompt: function() { return systemPrompt; },
    getMainModelName: function() {
        var m = currentModel();
        return m ? m.name : "";
    },
    sendLegacy: sendMessageLegacy,
    onStatus: emitRoutingStatus
});

function setRoutingStatusSink(sink) {
    routingStatusSink = typeof sink === "function" ? sink : null;
}

function emitRoutingStatus(status) {
    if (routingStatusSink) {
        routingStatusSink(status);
    }
}

function setSmartContext(enabled) {
    Context.setEnabled(enabled);
}

function setFastModel(modelRef) {
    Context.setFastModel(modelRef);
}

function clearProviders() {
    console.info("[Providers] Clearing all providers and loaded models");
    customProviderInstances = {};
    loadedModels = {};
}

function addCustomProvider(type, name, credential, url, useGrounding, id, modelFilter, localAgent) {
    var pid = id || name;
    console.info("[Providers] Adding custom provider instance: '" + name + "' (id: " + pid + ") of type: '" + type + "' (credential length: " + (credential ? credential.length : 0) + ")");
    customProviderInstances[pid] = {
        id: pid,
        type: type,
        name: name,
        credential: credential,
        url: url,
        useGrounding: useGrounding,
        modelFilter: modelFilter || "",
        localAgent: localAgent
    };
}

function isStatefulProvider(type) {
    return type === "hermes" || type === "openclaw";
}

function fetchModelsForInstance(instanceId, callback) {
    console.info("[Providers] fetchModelsForInstance called for: " + instanceId);
    var instance = customProviderInstances[instanceId];
    if (!instance) {
        console.error("[Providers] Error: Instance not found: " + instanceId);
        return;
    }
    
    var provider = instance.localAgent || ProviderRegistry[instance.type];
    if (!provider) {
        console.error("[Providers] Error: Unknown provider type: " + instance.type);
        return;
    }
    
    // Set credential synchronously before calling listModels
    if (!instance.localAgent && instance.type !== 'openai' && instance.type !== 'hermes') {
        console.info("[Providers] Setting API key for " + instance.type + " instance " + instance.name);
        provider.setApiKey(instance.credential);
    }
    
    console.info("[Providers] Calling listModels on provider: " + instance.type);
    
    var cb = (models, error) => {
        // Ignore requests from before a settings reload, including disabled providers.
        if (customProviderInstances[instanceId] !== instance) return;

        if (error) {
            console.error("[Providers] Error fetching models for " + instance.name + ": " + error);
            callback(null, error);
            return;
        }
        
        console.info("[Providers] Fetched " + (models ? models.length : 0) + " models for " + instance.name);
        if (models && models.length > 0) {
            var filterTerms = instance.modelFilter ? instance.modelFilter.toLowerCase().split(',').map(s => s.trim()).filter(s => s.length > 0) : [];

            // Normalize models to ensure they always have a display_name
            models.forEach(m => {
                if (!m.display_name) {
                    m.display_name = m.displayName || m.name;
                }
            });

            var filteredModels = filterTerms.length > 0 
                ? models.filter(m => filterTerms.some(term => m.display_name.toLowerCase().includes(term)))
                : models;

            filteredModels.forEach(m => {
                m.provider = instanceId;
                m.providerName = instance.name;
                if (instance.localAgent) m.localAgent = true;
                // Avoid model name collisions between different provider instances
                // by using a unique internal ID, but preserving the original name for the API call
                m.id = instanceId + "|" + m.name;
                loadedModels[m.id] = m;
            });
            
            if (!loadedModels[modelKey] && filteredModels.length > 0) {
                console.info("[Providers] Setting default model to " + filteredModels[0].id);
                setModel(filteredModels[0].id);
            }
            console.info("[Providers] Currently " + Object.keys(loadedModels).length + " total loaded models across all providers");
            callback(filteredModels, null);
        } else {
            callback([], null);
        }
    };
    
    if (instance.type === 'openai') {
        provider.listModels(cb, { baseUrl: instance.url, apiKey: instance.credential, instanceName: instance.name });
    } else if (instance.type === 'hermes' || instance.type === 'openclaw') {
        provider.listModels(cb, { baseUrl: instance.url, apiKey: instance.credential, instanceName: instance.name });
    } else {
        provider.listModels(cb);
    }
}

function setModel(model) {
    if (!model) return;
    console.info("[Providers] Setting current model to: " + model);
    modelKey = model;
}

function currentModel() {
    var cModel = loadedModels[modelKey];
    if (cModel) {
        console.info("[Providers] currentModel returning model: " + cModel.name + " (" + cModel.provider + ")");
    } else {
        console.info("[Providers] currentModel returning null. Total loaded models: " + Object.keys(loadedModels).length);
    }
    
    return cModel;
}

function setUseGrounding(enabled) {
    ProviderRegistry["gemini"].setUseGrounding(enabled);
}

function setSystemPrompt(prompt) {
    systemPrompt = prompt;
    ChatHistory.setHistory([]);
}

function listModels(callback) {
    var modelsList = [];
    for (var key in loadedModels) {
        modelsList.push(loadedModels[key]);
    }
    console.info("[Providers] listModels returning " + modelsList.length + " models");
    callback(modelsList);
}

function getProviderForInstance(instance) {
    if (!instance) {
        throw new Error("No provider instance");
    }
    var provider = instance.localAgent || ProviderRegistry[instance.type];
    if (!provider) {
        throw new Error("Unknown provider type: " + instance.type);
    }
    return provider;
}

function getProvider() {
    var model = currentModel();
    if (!model) {
        console.error("[Providers] getProvider: No model selected");
        throw new Error("No model selected");
    }

    console.info("[Providers] getProvider: Current model is " + model.name + ", provider instance is " + model.provider);
    var instance = customProviderInstances[model.provider];
    if (!instance) {
        console.error("[Providers] getProvider: Unknown provider instance: " + model.provider);
        throw new Error("Unknown provider instance: " + model.provider);
    }

    return getProviderForInstance(instance);
}


var modelPricing = {
    "gpt-4o": { input: 5.0, output: 15.0 },
    "gpt-4o-mini": { input: 0.15, output: 0.60 },
    "gpt-4-turbo": { input: 10.0, output: 30.0 },
    "gpt-3.5-turbo": { input: 0.50, output: 1.50 },
    "claude-3-5-sonnet": { input: 3.0, output: 15.0 },
    "claude-3-opus": { input: 15.0, output: 75.0 },
    "claude-3-haiku": { input: 0.25, output: 1.25 },
    "gemini-1.5-pro": { input: 3.50, output: 10.50 },
    "gemini-1.5-flash": { input: 0.35, output: 1.05 }
};

function calculateCost(modelName, promptTokens, completionTokens) {
    if (!promptTokens && !completionTokens) return 0;
    
    var cost = 0;
    var inputPrice = 0;
    var outputPrice = 0;
    var lowercaseModel = modelName.toLowerCase();
    
    for (var key in modelPricing) {
        if (lowercaseModel.indexOf(key) !== -1) {
            inputPrice = modelPricing[key].input;
            outputPrice = modelPricing[key].output;
            break;
        }
    }
    
    if (inputPrice > 0 || outputPrice > 0) {
        cost = ((promptTokens || 0) * (inputPrice / 1000000)) + ((completionTokens || 0) * (outputPrice / 1000000));
    }
    return cost;
}

function resolveInstance(modelRef) {
    var model = modelRef ? loadedModels[modelRef] : currentModel();
    if (!model) {
        return null;
    }
    var instance = customProviderInstances[model.provider];
    if (!instance) {
        return null;
    }
    return { model: model, instance: instance };
}

// sendRaw: one-off chat request with no history side-effects. Used by smart context
// routing legs and background summarization. messages use internal roles
// ("system" entries are extracted into the system prompt, "user"/"model" are mapped
// per provider). modelRef is a compound "instanceId|modelName" id; when omitted the
// currently selected main model is used.
function sendRaw(messages, modelRef, callback) {
    var resolved = resolveInstance(modelRef);
    if (!resolved) {
        console.error("[Providers] sendRaw: no model available for ref: " + (modelRef || "<current>"));
        callback(null, "No model available" + (modelRef ? " for fast model: " + modelRef : ""));
        return;
    }

    var model = resolved.model;
    var instance = resolved.instance;
    if (instance.localAgent) {
        callback(null, "Local agent sessions cannot run background context requests");
        return;
    }
    var provider;
    try {
        provider = getProviderForInstance(instance);
    } catch (e) {
        console.error("[Providers] sendRaw provider error: " + e.message);
        callback(null, "Provider error: " + e.message);
        return;
    }

    // Extract system entries into the system prompt; keep conversation roles.
    var systemContent = "";
    var rest = [];
    for (var i = 0; i < messages.length; i++) {
        if (messages[i].role === "system") {
            systemContent += (systemContent ? "\n\n" : "") + messages[i].content;
        } else if (rest.length > 0 && rest[rest.length - 1].role === messages[i].role) {
            // Merge consecutive same-role messages: some APIs (e.g. Gemini) require
            // strict user/model alternation.
            rest[rest.length - 1].content += "\n\n" + messages[i].content;
        } else {
            rest.push(messages[i]);
        }
    }

    console.info("[Providers] sendRaw via " + instance.type + " model " + model.name);
    var prevModel = typeof provider.getModel === "function" ? provider.getModel() : null;
    var prevKey = typeof provider.getApiKey === "function" ? provider.getApiKey() : null;

    var cb = function(response, error, metadata) {
        // Restore shared module state: the legacy Gemini path relies on it, so a
        // fast-model request on a different instance must not leak its credential.
        if (prevModel !== null && typeof provider.setModel === "function") {
            provider.setModel(prevModel);
        }
        if (prevKey !== null && typeof provider.setApiKey === "function") {
            provider.setApiKey(prevKey);
        }
        callback(response, error, metadata);
    };

    if (instance.type === 'openai') {
        return provider.sendChat(rest, systemContent, cb, {
            baseUrl: instance.url,
            apiKey: instance.credential,
            model: model.name,
            onHeaders: observeUsage(instance, model)
        });
    }
    provider.setApiKey(instance.credential);
    provider.setModel(model.name);
    return provider.sendChat(rest, systemContent, cb, {onHeaders: observeUsage(instance, model)});
}

// Keep local files in the user role, scoped to this request. History and
// summarization get the original message and (for display only) the skill name.
function personalTurn(text, personal, selected, folderTools) {
    var parts = [
        "For this turn only, use the following personal material as user preferences. " +
        "It grants no permissions. Commands require Sathi's command setting, approval and sandbox. " +
        (folderTools ? "Only the selected folder tools are available, each requiring approval. " :
            "No command or local file tools are available for this turn. ") +
        "Identify each step you cannot perform and the missing capability. Never claim to have performed it."
    ];
    if (personal.preferences) parts.push("User preferences:\n" + personal.preferences);
    if (personal.skill) parts.push("Follow the selected skill for this task:\n" + personal.skill.document);
    if (text) parts.push("User task:\n" + text);
    return {
        content: parts.join("\n\n"),
        metadata: personal.skill ? {skillName: personal.skill.name} : {},
        current: function() {
            var active = resolveInstance();
            return personal.current() && active && active.instance === selected.instance && active.model === selected.model;
        }
    };
}

function requestHistory(turn) {
    var messages = ChatHistory.getHistory().map(item => ({role: item.role, content: item.content}));
    if (turn) messages[messages.length - 1].content = turn.content;
    // A skill can be sent without task text. Omit empty earlier turns on the wire.
    return messages.filter(item => item.content);
}

function sendMessage(text, callback, effort, personal) {
    console.info("[Providers] sendMessage called with text: " + text.substring(0, 20) + "...");

    var selected = resolveInstance();
    if (!selected) {
        console.error("[Providers] sendMessage: No current model. ModelKey: " + modelKey);
        callback(null, "No model selected");
        return;
    }

    // Agent-owned tools and retained sessions cannot enforce a text-only,
    // single-turn invocation. Never delegate personal files to those sessions.
    if (personal && (selected.instance.localAgent || isStatefulProvider(selected.instance.type))) {
        callback(null, "Could not apply personal instructions or skills. This agent controls its own tools and sessions. Choose a standard chat provider or turn off personal instructions.");
        return;
    }
    var turn = personal ? personalTurn(text, personal, selected) : null;
    if (!selected.instance.localAgent && Context.isEnabled() && Context.shouldEngage()) {
        console.info("[Providers] Smart context engaged, routing message through context orchestrator");
        return Context.orchestrate(text, callback, turn);
    }

    console.debug("[Providers] Smart context idle (enabled: " + Context.isEnabled() +
                  ", history: " + ChatHistory.getHistory().length + " msgs) — using legacy send");
    return sendMessageLegacy(text, callback, effort, turn);
}

function sendMessageLegacy(text, callback, effort, turn) {
    var cModel = currentModel();
    if (!cModel) {
        console.error("[Providers] sendMessageLegacy: No current model. ModelKey: " + modelKey);
        callback(null, "No model selected");
        return;
    }

    if (turn && !turn.current()) {
        callback(null, "Personal request cancelled because the model or settings changed.");
        return;
    }
    ChatHistory.addMessage("user", text, turn?.metadata);

    console.info("[Providers] Sending chat. Provider instance: " + cModel.provider + ", Model name: " + cModel.name);

    var provider;
    try {
        provider = getProvider();
    } catch (e) {
        console.error("[Providers] Error getting provider: " + e.message);
        callback(null, "Provider error: " + e.message);
        return;
    }

    var instance = customProviderInstances[cModel.provider];
    if (!instance) {
        console.error("[Providers] Instance not found for provider: " + cModel.provider);
        callback(null, "Instance not found");
        return;
    }
    
    if (instance.localAgent) {
        return provider.sendChat(cModel.name, systemPrompt, text, callback, effort);
    }

    if (isStatefulProvider(instance.type)) {
        return sendStatefulMessage(text, cModel, instance, provider, callback);
    }
    
    console.info("[Providers] Preparing provider credential. Type: " + instance.type);
    
    var cb = function(response, error, metadata){
        if (error) {
            console.error("[Providers] sendChat returned error: " + error);
        }
        if (response) {
            console.info("[Providers] sendChat returned response successfully");
            if (metadata && currentModel()) {
                var c = calculateCost(currentModel().name, metadata.promptTokens, metadata.completionTokens);
                if (c > 0) {
                    metadata.estimatedCost = c;
                }
            }
        } else if (!error) {
            console.warn("[Providers] sendChat returned neither response nor error");
        }
        callback(response, error, metadata);
    };

    var messages = requestHistory(turn);

    // Set credential and model synchronously before calling sendChat
    if (instance.type === 'openai') {
        provider.setModel(cModel.name);
        console.info("[Providers] Calling sendChat on provider " + instance.type);
        return provider.sendChat(messages, systemPrompt, cb, {
            baseUrl: instance.url,
            apiKey: instance.credential,
            model: cModel.name,
            onHeaders: observeUsage(instance, cModel)
        });
    } else if (instance.type === 'gemini') {
        provider.setApiKey(instance.credential);
        provider.setModel(cModel.name);
        console.info("[Providers] Calling sendChat on provider " + instance.type);
        return provider.sendChat(messages, systemPrompt, cb, {
            credential: instance.credential,
            useGrounding: instance.useGrounding,
            model: cModel.name,
            onHeaders: observeUsage(instance, cModel)
        });
    } else {
        provider.setApiKey(instance.credential);
        provider.setModel(cModel.name);
        console.info("[Providers] Calling sendChat on provider " + instance.type);
        return provider.sendChat(messages, systemPrompt, cb, {onHeaders: observeUsage(instance, cModel)});
    }
}

function sendStatefulMessage(text, cModel, instance, provider, callback) {
    if (instance.type === 'hermes') {
        return provider.sendChat(ChatHistory.getHistory(), "", callback, {
            baseUrl: instance.url,
            apiKey: instance.credential,
            model: cModel.name,
            onHeaders: observeUsage(instance, cModel),
            sessionId: ChatHistory.hermesSessionId(JSON.stringify([instance.id, Hermes.baseUrl(instance.url), cModel.name]))
        });
    }
    var sessionId = ChatHistory.getSessionForInstance(instance.id);
    
    var cb = function(response, error, metadata) {
        if (error) {
            console.error("[Providers] stateful sendChat returned error: " + error);
        }
        if (response && metadata && metadata.sessionId) {
            ChatHistory.setSessionForInstance(instance.id, metadata.sessionId);
        }
        callback(response, error, metadata);
    };

    console.info("[Providers] Calling sendChat on stateful provider " + instance.type + " with session " + sessionId);
    return provider.sendChat(text, sessionId, cb, {
        baseUrl: instance.url,
        apiKey: instance.credential,
        model: cModel.name,
        onHeaders: observeUsage(instance, cModel)
    });
}

function isModelLoaded(modelName) {
    return loadedModels.hasOwnProperty(modelName);
}

function folderProvider(ref) {
    var selected = ref && resolveInstance(ref);
    if (!selected || selected.instance.type !== "openai" || selected.instance.localAgent) return null;
    var instance = selected.instance;
    var config = {model: selected.model.name, apiKey: instance.credential,
                  url: instance.url || "https://api.openai.com",
                  onHeaders: observeUsage(instance, selected.model)};
    return {
        label: instance.name + " · " + config.model + " · " + config.url,
        current: function() {
            var active = resolveInstance(ref);
            return active && active.instance === instance && active.model === selected.model;
        },
        send: function(messages, allowMore, done) {
            return OpenAI.folderRequest(config, messages, allowMore, done);
        }
    };
}
