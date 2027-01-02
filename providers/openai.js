.pragma library
.import "httpClient.js" as HttpClient

var apiKey = "";
var currentModel = "";

function setApiKey(key) {
    apiKey = key;
}

function setModel(model) {
    currentModel = model;
}

function getModel() {
    return currentModel;
}

function getApiKey() {
    return apiKey;
}

function listModels(callback, config) {
    var url = (config && config.baseUrl) ? config.baseUrl + "/v1/models" : "https://api.openai.com/v1/models";
    var key = config ? config.apiKey : apiKey;
    var headers = {};
    if (key) {
        headers["Authorization"] = "Bearer " + key;
    }
    
    HttpClient.request("GET", url, function(response, error) {
        if (error) {
            callback(null, error);
            return;
        }

        var models = [];
        if (response.data) {
            for (var i = 0; i < response.data.length; i++) {
                var m = response.data[i];
                var name = m.id;
                
                // Allow all models for custom endpoints or just gpt for default openai
                if ((config && config.baseUrl) || name.indexOf("gpt") !== -1 || name.indexOf("o1") !== -1 || name.indexOf("o3") !== -1) {
                     var modelData = { 
                        "name": name, 
                        "display_name": name,
                        "provider": config ? config.instanceName : "openai" 
                    };
                    models.push(modelData);
                }
            }
        }
        callback(models, null);
    }, null, headers);
}

function sendChat(history, systemPrompt, callback, config) {
    var url = (config && config.baseUrl) ? config.baseUrl + "/v1/chat/completions" : "https://api.openai.com/v1/chat/completions";
    
    // Map standard history to OpenAI format
    var messages = [];
    if (systemPrompt) {
         messages.push({
            role: "system",
            content: systemPrompt
        });
    }

    for (var i = 0; i < history.length; i++) {
        var item = history[i];
         // Our internal 'model' role -> 'assistant' for openai
        var r = (item.role === 'model') ? 'assistant' : item.role;
        
        messages.push({
            role: r,
            content: item.content
        });
    }

    var data = {
        model: config ? config.model : currentModel,
        messages: messages
    };

    var key = config ? config.apiKey : apiKey;
    var headers = Object.assign({}, config && config.headers ? config.headers : {});
    if (key) {
        headers["Authorization"] = "Bearer " + key;
    }

    return HttpClient.request("POST", url, function(response, error, xhr) {
        if (error) {
            callback(null, error);
            return;
        }

        if (config && config.validateResponse) {
            var validationError = config.validateResponse(response, xhr);
            if (validationError) {
                callback(null, validationError);
                return;
            }
        }
        if (response.choices && response.choices.length > 0) {
            var message = response.choices[0].message;
            var tool = message.tool_calls?.[0]?.function || message.function_call;
            if (tool) {
                var step = tool.name && /^[a-zA-Z0-9_-]{1,64}$/.test(tool.name) ? tool.name : "the requested tool";
                callback(null, "Could not run " + step + ". No approved folder tools are available for this turn.");
                return;
            }
            var content = message.content;
            var meta = response.usage ? { promptTokens: response.usage.prompt_tokens, completionTokens: response.usage.completion_tokens, totalTokens: response.usage.total_tokens } : {};
            callback(content, null, meta);
        } else {
            callback(null, "No response content");
        }
    }, data, headers, config && config.onHeaders);
}

// Only explicitly folder-scoped turns use this protocol. Never parse assistant text.
function folderRequest(config, messages, allowMore, callback) {
    var data = {model: config.model, messages: messages};
    if (allowMore) {
        data.parallel_tool_calls = false;
        data.tools = ["list_entries", "summarize_sizes"].map(function(name) {
            return {type: "function", function: {
                name: name,
                description: name === "list_entries" ? "List direct entries including hidden names."
                    : "Report allocated KiB for each top-level file and directory and the folder total.",
                parameters: {type: "object", properties: {}, additionalProperties: false}
            }};
        });
    }
    var headers = config.apiKey ? {Authorization: "Bearer " + config.apiKey} : {};
    return HttpClient.request("POST", config.url + "/v1/chat/completions", function(response, error) {
        var choice = response && response.choices && response.choices[0];
        // Error bodies can echo tool output.
        callback(!error && choice && choice.finish_reason !== "length" ? choice.message : null);
    }, data, headers, config.onHeaders);
}
