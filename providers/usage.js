.pragma library

// All adapters return windows with a remaining percentage and absolute times in ms.
// Keep the freshness deadline separate from the reset displayed to the user.
function quota(label, percent, resetAt, now) {
    return {label: label, percent: percent, resetAt: resetAt,
            expiresAt: Math.min(resetAt || Infinity, now + 5 * 60 * 1000)};
}

function resetTime(value, now) {
    if (!value) return null;
    var raw = value.trim();
    if (/^\d{4}-\d\d-\d\dT/.test(raw)) return Date.parse(raw) || null;
    // OpenAI durations can combine units, e.g. 1m2.5s or 250ms.
    var units = {d: 86400000, h: 3600000, m: 60000, s: 1000, ms: 1};
    var duration = 0;
    while (raw.length) {
        var part = /^(\d+(?:\.\d+)?)(ms|[dhms])/.exec(raw);
        if (!part) return null;
        duration += Number(part[1]) * units[part[2]];
        raw = raw.slice(part[0].length);
    }
    return isFinite(duration) ? now + duration : null;
}

function fromHeaders(xhr, now) {
    var windows = [];
    function read(label, pattern) {
        function header(field) {
            return xhr.getResponseHeader(pattern.replace("*", field)) || "";
        }
        var limit = header("limit").trim();
        var left = header("remaining").trim();
        var reset = resetTime(header("reset"), now);
        var valid = /^\d+$/.test(limit) && /^\d+$/.test(left)
            && isFinite(+limit) && +limit > 0 && +left <= +limit;
        if (valid || reset) windows.push(quota(label, valid ? +left / +limit * 100 : null, reset, now));
    }
    read("Requests", "x-ratelimit-*-requests");
    read("Tokens", "x-ratelimit-*-tokens");
    read("Project tokens", "x-ratelimit-*-project-tokens");
    read("Requests", "anthropic-ratelimit-requests-*");
    read("Tokens", "anthropic-ratelimit-tokens-*");
    read("Input tokens", "anthropic-ratelimit-input-tokens-*");
    read("Output tokens", "anthropic-ratelimit-output-tokens-*");
    read("Priority input", "anthropic-priority-input-tokens-*");
    read("Priority output", "anthropic-priority-output-tokens-*");
    return windows;
}

function windowName(minutes, fallback) {
    if (!Number.isInteger(minutes) || minutes <= 0) return fallback;
    if (minutes === 10080) return "Weekly";
    if (minutes === 1440) return "Daily";
    return minutes % 60 === 0 ? minutes / 60 + "h" : minutes + "m";
}

// Codex notifications replace a single bucket. A read returns a complete snapshot.
// Additional metered buckets are independent of the default account quota.
function codexBuckets(result, previous, now) {
    var buckets = Object.assign(Object.create(null), previous);
    var limits = result.rateLimitsByLimitId || {};
    function add(id, snapshot) {
        if (!snapshot || typeof id !== "string") return;
        var windows = [];
        function read(item, fallback) {
            if (!item) return;
            var valid = Number.isFinite(item.usedPercent) && item.usedPercent >= 0 && item.usedPercent <= 100;
            var reset = Number.isFinite(item.resetsAt) ? item.resetsAt * 1000 : null;
            if (valid || reset) windows.push(quota(windowName(item.windowDurationMins, fallback),
                valid ? 100 - item.usedPercent : null, reset, now));
        }
        read(snapshot.primary, "Primary");
        read(snapshot.secondary, "Secondary");
        buckets[id] = {name: snapshot.limitName || id, windows: windows, shared: id === "codex"};
    }
    if (result.rateLimits) add(result.rateLimits.limitId || "codex", result.rateLimits);
    Object.keys(limits).forEach(id => add(id, limits[id]));
    return buckets;
}

function active(windows, now) {
    return (windows || []).filter(w => w.expiresAt > now);
}

function limiting(windows) {
    return windows.reduce((best, w) => {
        if (!best || (w.percent ?? Infinity) < (best.percent ?? Infinity)) return w;
        if (w.percent === best.percent && (w.resetAt || Infinity) < (best.resetAt || Infinity)) return w;
        return best;
    }, null);
}

function percentage(w) {
    if (w?.percent == null) return "N/A";
    if (w.percent > 0 && w.percent < 1) return "<1%";
    if (w.percent > 99 && w.percent < 100) return ">99%";
    return Math.round(w.percent) + "%";
}

function countdown(w, now) {
    if (!w || !w.resetAt || w.resetAt <= now) return "";
    var seconds = Math.ceil((w.resetAt - now) / 1000);
    if (seconds < 60) return "Resets in " + seconds + "s";
    var minutes = Math.floor(seconds / 60);
    var hours = Math.floor(minutes / 60);
    if (hours >= 24) return "Resets in " + Math.floor(hours / 24) + "d " + (hours % 24) + "h";
    return "Resets in " + (hours ? hours + "h " : "") + minutes % 60 + "m";
}

function tooltip(w, now) {
    var text = w?.percent == null ? "Usage unavailable" : percentage(w) + " Remaining";
    var reset = countdown(w, now);
    return text + (reset ? "\n" + reset : "");
}

// The default Codex bucket is shared by the account. Keep other buckets separate:
// limit IDs aren't necessarily model IDs.
function windowsFor(usage, id) {
    var separator = id.indexOf("|");
    var account = separator > 0 && usage.accounts[id.slice(0, separator)];
    if (account) {
        var name = id.slice(separator + 1);
        for (var key in account) {
            var bucket = account[key];
            if (bucket.shared || (bucket.models && bucket.models.includes(name))) return bucket.windows;
        }
    }
    return usage.models[id] || [];
}

function entries(models, accounts) {
    var groups = Object.create(null);
    var rows = [];
    for (var i = 0; i < models.count; ++i) {
        var model = models.get(i);
        var provider = model.provider;
        if (!groups[provider]) groups[provider] = [];
        groups[provider].push({id: model.id, name: model.display_name || model.name,
            provider: provider, heading: groups[provider].length ? "" : model.providerName});
    }
    Object.keys(groups).forEach(provider => {
        rows = rows.concat(groups[provider]);
        var buckets = accounts[provider] || {};
        Object.keys(buckets).forEach(key => {
            var bucket = buckets[key];
            if (!bucket.shared && !bucket.models?.length)
                rows.push({provider: provider, bucket: key, name: bucket.name});
        });
    });
    return rows;
}
