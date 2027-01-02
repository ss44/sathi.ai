.pragma library
.import "gemini.js" as Gemini
.import "openai.js" as OpenAI
.import "anthropic.js" as Anthropic
.import "hermes.js" as Hermes
.import "openclaw.js" as OpenClaw
.import "usage.js" as Usage

var ProviderRegistry = {
    "gemini": Gemini,
    "openai": OpenAI,
    "anthropic": Anthropic,
    "hermes": Hermes,
    "openclaw": OpenClaw
};

var loadedModels = {};

// customProviderInstances stores { type, name, credential }
var customProviderInstances = {};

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
    if (!instance.localAgent && instance.type !== 'openai' && !isStatefulProvider(instance.type)) {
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
    var model = loadedModels[modelRef];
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
// per provider). modelRef is the explicit "instanceId|modelName" captured for this leg.
function sendRaw(messages, modelRef, callback) {
    var resolved = resolveInstance(modelRef);
    if (!resolved) {
        console.error("[Providers] sendRaw: no model available for ref: " + (modelRef || "<current>"));
        callback(null, "No model available" + (modelRef ? " for fast model: " + modelRef : ""));
        return;
    }

    var model = resolved.model;
    var instance = resolved.instance;
    if (instance.localAgent || isStatefulProvider(instance.type)) {
        callback(null, "Stateful agent sessions cannot run background context requests");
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
            var active = resolveInstance(selected.model.id);
            return personal.current() && active && active.instance === selected.instance && active.model === selected.model;
        }
    };
}

function requestHistory(history, turn) {
    var messages = history.getHistory().map(item => ({role: item.role, content: item.content}));
    if (turn) messages[messages.length - 1].content = turn.content;
    // A skill can be sent without task text. Omit empty earlier turns on the wire.
    return messages.filter(item => item.content);
}

// The registry is shared, but every request captures its own model and chat.
// In particular, a later negotiation leg must never consult the visible tab.
function sendMessage(text, callback, chat, personal) {
    var selected = resolveInstance(chat.model);
    if (!selected) {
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
    var context = chat.context;
    if (!selected.instance.localAgent && !isStatefulProvider(selected.instance.type)) {
        context.init({
            history: chat.history,
            sendRaw: (messages, ref, cb) => sendRaw(messages, ref || selected.model.id, cb),
            calculateCost: calculateCost,
            getSystemPrompt: () => chat.systemPrompt,
            getMainModelName: () => selected.model.name,
            sendLegacy: (message, cb, effort, fallbackTurn) => sendMessageLegacy(message, cb, chat, selected, fallbackTurn),
            onStatus: chat.onStatus
        });
        if (context.shouldEngage()) return context.orchestrate(text, callback, turn);
    }
    return sendMessageLegacy(text, callback, chat, selected, turn);
}

function sendMessageLegacy(text, callback, chat, selected, turn) {
    var cModel = selected.model;
    var instance = selected.instance;
    var provider = getProviderForInstance(instance);
    var systemPrompt = chat.systemPrompt;
    var history = chat.history;
    if (turn && !turn.current()) {
        callback(null, "Personal request cancelled because the model or settings changed.");
        return;
    }
    history.addMessage("user", text, turn?.metadata);

    if (instance.localAgent) {
        return provider.sendChat(cModel.name, systemPrompt, text, callback, chat.effort, history, chat.tabId);
    }

    if (isStatefulProvider(instance.type)) {
        return sendStatefulMessage(text, cModel, instance, provider, callback, history);
    }

    var cb = function(response, error, metadata){
        if (error) {
            console.error("[Providers] sendChat returned error: " + error);
        }
        if (response) {
            console.info("[Providers] sendChat returned response successfully");
            if (metadata) {
                var c = calculateCost(cModel.name, metadata.promptTokens, metadata.completionTokens);
                if (c > 0) {
                    metadata.estimatedCost = c;
                }
            }
        } else if (!error) {
            console.warn("[Providers] sendChat returned neither response nor error");
        }
        callback(response, error, metadata);
    };

    var messages = requestHistory(history, turn);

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

function sendStatefulMessage(text, cModel, instance, provider, callback, history) {
    if (instance.type === 'hermes') {
        return provider.sendChat(history.getHistory(), "", callback, {
            baseUrl: instance.url,
            apiKey: instance.credential,
            model: cModel.name,
            onHeaders: observeUsage(instance, cModel),
            sessionId: history.ensureSessionId(JSON.stringify([instance.id, Hermes.baseUrl(instance.url), cModel.name]))
        });
    }
    // OpenClaw gateways can route by user even when they omit session_id.
    var scope = JSON.stringify([instance.id, instance.url, cModel.name]);
    var userId = history.ensureSessionId("user:" + scope);
    var sessionId = history.getSessionForInstance(scope);
    // Older OpenClaw chats stored the session under the instance alone.
    if (!sessionId && history.getSessionForInstance(instance.id)) {
        sessionId = history.getSessionForInstance(instance.id);
        history.setSessionForInstance(scope, sessionId);
        history.clearSessionForInstance(instance.id);
    }
    
    var cb = function(response, error, metadata) {
        if (error) {
            console.error("[Providers] stateful sendChat returned error: " + error);
        }
        if (response && metadata && metadata.sessionId && history.getSessionForInstance("user:" + scope) === userId) {
            history.setSessionForInstance(scope, metadata.sessionId);
        }
        callback(response, error, metadata);
    };

    console.info("[Providers] Calling sendChat on stateful provider " + instance.type + " with session " + sessionId);
    return provider.sendChat(text, sessionId, cb, {
        user: userId,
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
