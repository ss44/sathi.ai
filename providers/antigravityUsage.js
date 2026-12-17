.pragma library
.import "usage.js" as Usage

// Only the stock ACP invocation has a known sibling usage command. Do not
// reinterpret custom command lines, wrappers or account-selection arguments.
function executable(command) {
    if (!Array.isArray(command) || !/(^|\/)agy$/.test(command[0]) || command[1] !== "acp") return "";
    return command.length === 2 || (command.length === 3 && command[2] === "--sandbox") ? command[0] : "";
}

function supportsUsage(version) {
    var parts = /\b[vV]?(\d+)\.(\d+)\.(\d+)\b/.exec(version);
    return !!parts && (+parts[1] > 1 || (+parts[1] === 1 && (+parts[2] > 5 || (+parts[2] === 5 && +parts[3] >= 22))));
}

// "agy usage" prints group, limit, remaining and optional ISO reset. Ignore
// count-only limits: there is no denominator from which to compute a percentage.
function parse(text, models, now) {
    var buckets = Object.create(null);
    text.split(/\r?\n/).forEach(line => {
        var fields = line.trim().split(/\t+| {2,}/).map(s => s.trim());
        if (fields.length < 3 || !/^\d+(?:\.\d+)?%$/.test(fields[2])) return;
        var percent = parseFloat(fields[2]);
        if (percent > 100 || !fields[0] || !fields[1]) return;
        var group = fields[0];
        if (!buckets[group]) buckets[group] = {name: group, windows: [], models: []};
        buckets[group].windows.push(Usage.quota(fields[1], percent, Usage.resetTime(fields[3], now), now));
    });

    // Restrict family matches to the groups documented by Antigravity. An
    // explicitly named model group takes precedence over the shared family.
    var groups = Object.keys(buckets);
    models.forEach(model => {
        var name = (model.display_name || model.name).toLowerCase();
        var group = groups.find(g => g.toLowerCase() === name);
        if (!group && /^gemini\b.*\b(flash|pro)\b/.test(name))
            group = groups.find(g => g.toLowerCase() === "gemini models");
        if (!group && /^(claude|gpt)\b/.test(name))
            group = groups.find(g => g.toLowerCase() === "claude and gpt models");
        if (group) buckets[group].models.push(model.name);
    });
    return buckets;
}
