import QtQuick
import QtTest
import "../providers/usage.js" as Usage
import "../providers/providers.js" as Providers
import "../providers/codexCli.js" as Codex
import "../providers/antigravityUsage.js" as AgUsage

TestCase {
    name: "Usage"
    readonly property double now: Date.UTC(2026, 0, 1)
    ListModel { id: models }

    function response(headers, status = 200) {
        return {status, getResponseHeader: name => headers[name] || ""};
    }

    function test_remaining_data() {
        return [
            {tag: "full", left: "100", text: "100%"},
            {tag: "partial", left: "35", text: "35%"},
            {tag: "exhausted", left: "0", text: "0%"},
            {tag: "missing", left: "", text: "N/A"},
            {tag: "invalid", left: "-5", text: "N/A"},
            {tag: "inconsistent", left: "120", text: "N/A"}
        ];
    }

    function test_remaining(data) {
        var windows = Usage.fromHeaders(response({
            "x-ratelimit-limit-requests": "100",
            "x-ratelimit-remaining-requests": data.left
        }), now);
        var w = Usage.limiting(windows);
        compare(Usage.percentage(w), data.text);
        compare(Usage.tooltip(w, now), w ? data.text + " Remaining" : "Usage unavailable");
        compare(Usage.active(windows, now + 300000).length, 0);
    }

    function test_multiple_windows_and_independent_expiry() {
        var windows = Usage.fromHeaders(response({
            "x-ratelimit-limit-requests": "20", "x-ratelimit-remaining-requests": "7",
            "x-ratelimit-reset-requests": "2h30m",
            "x-ratelimit-limit-tokens": "1000", "x-ratelimit-remaining-tokens": "0",
            "x-ratelimit-reset-tokens": "1m2.5s",
            "x-ratelimit-limit-project-tokens": "2000", "x-ratelimit-remaining-project-tokens": "1800"
        }, 429), now);
        compare(windows.length, 3);
        compare(Usage.tooltip(Usage.limiting(windows), now), "0% Remaining\nResets in 1m");
        compare(Usage.tooltip(Usage.limiting(Usage.active(windows, now + 62500)), now), "35% Remaining\nResets in 2h 30m");
        compare(Usage.resetTime("250ms", now), now + 250);
        compare(Usage.resetTime("3s invalid", now), null);
        compare(Usage.percentage({percent: 0.01}), "<1%");
        compare(Usage.percentage({percent: 99.99}), ">99%");
    }

    function test_reset_without_percentage() {
        var windows = Usage.fromHeaders(response({"x-ratelimit-reset-requests": "2m"}), now);
        compare(Usage.tooltip(windows[0], now), "Usage unavailable\nResets in 2m");
        compare(Usage.percentage(windows[0]), "N/A");
        windows.push({percent: 100});
        compare(Usage.limiting(windows).percent, 100);
    }

    function test_anthropic_and_missing_data() {
        var windows = Usage.fromHeaders(response({
            "anthropic-ratelimit-input-tokens-limit": "2000", "anthropic-ratelimit-input-tokens-remaining": "1000",
            "anthropic-ratelimit-input-tokens-reset": "2026-01-01T00:00:20Z",
            "anthropic-ratelimit-output-tokens-limit": "0", "anthropic-ratelimit-output-tokens-remaining": "0"
        }), now);
        compare(windows.length, 1);
        compare(Usage.tooltip(windows[0], now), "50% Remaining\nResets in 20s");
        compare(Usage.active(windows, now + 20000).length, 0);
        compare(Usage.fromHeaders(response({"retry-after": "120", "usage": "500"}, 429), now).length, 0);
    }

    function test_switching_and_grouping() {
        models.clear();
        for (var i = 0; i < 200; i++) {
            var provider = i % 2 ? "a" : "b";
            models.append({provider, providerName: provider.toUpperCase(), id: provider + "|" + i, name: "Model " + i});
        }
        var usage = {models: {"a|1": [{percent: 35}]}, accounts: {}};
        var rows = Usage.entries(models, usage.accounts);
        compare(rows.length, 200);
        compare(rows[0].heading, "B");
        compare(rows[99].heading, "");
        compare(rows[100].heading, "A");
        compare(Usage.limiting(Usage.windowsFor(usage, rows[100].id)).percent, 35);
        compare(Usage.limiting(Usage.windowsFor(usage, rows[0].id)), null);
        compare(Usage.limiting(Usage.windowsFor(usage, rows[101].id)), null);
    }

    function test_request_identity_and_reload() {
        Providers.clearProviders();
        Providers.addCustomProvider("openai", "A", "", "", false, "a", "",
            {listModels: done => done([{name:"one"}, {name:"two"}])});
        Providers.fetchModelsForInstance("a", () => {});
        var original = Providers.resolveInstance("a|one");
        var observe = Providers.observeUsage(original.instance, original.model);
        var seen = [];
        Providers.setUsageSink((id, windows) => seen.push({id, windows}));
        var other = Providers.resolveInstance("a|two");
        var observeOther = Providers.observeUsage(other.instance, other.model);
        var reply = response({"x-ratelimit-limit-tokens": "200", "x-ratelimit-remaining-tokens": "0"}, 429);
        observe(reply);
        compare(seen[0].id, "a|one");
        compare(seen[0].windows[0].percent, 0);
        observe(response({}, 503));
        compare(seen.length, 1);
        observe(response({}, 429));
        compare(seen[1].windows.length, 0);
        observeOther(reply);
        compare(seen[2].id, "a|two");
        Providers.clearProviders();
        observe(reply);
        compare(seen.length, 3);
        Providers.setUsageSink(null);
    }

    function test_antigravity_groups() {
        compare(AgUsage.executable(["/opt/agy", "acp", "--sandbox"]), "/opt/agy");
        compare(AgUsage.executable(["agy", "acp", "--profile", "other"]), "");
        compare(AgUsage.executable(["agent", "acp"]), "");
        verify(AgUsage.supportsUsage("agy version 1.5.22"));
        verify(!AgUsage.supportsUsage("v1.5.21"));
        var buckets = AgUsage.parse("Gemini Models\tWeekly Limit\t85%\t2026-01-02T00:00:00Z\n"
            + "Gemini Models\tFive Hour Limit\t0%\nClaude and GPT models  Weekly Limit  42.5%\n"
            + "Unrelated\tDaily\t150 units\nOther\tDaily\t105%", [
                {name: "pro", display_name: "Gemini 3 Pro"}, {name: "claude", display_name: "Claude Sonnet"},
                {name: "unknown", display_name: "Unknown"}], now);
        var usage = {models: {}, accounts: {agy: buckets}};
        compare(Object.keys(buckets).length, 2);
        var pro = Usage.windowsFor(usage, "agy|pro");
        compare(pro[0].resetAt, now + 86400000);
        compare(Usage.limiting(pro).percent, 0);
        compare(Usage.windowsFor(usage, "agy|claude")[0].percent, 42.5);
        compare(Usage.windowsFor(usage, "agy|unknown").length, 0);
    }

    function test_codex_read_notification_and_failure() {
        var calls = [];
        var buckets = null;
        var wire = {
            request: (method, params, done, optional) => {
                calls.push({method, done, optional});
                return calls.length;
            },
            send: () => {},
            usageReported: data => buckets = data
        };
        var agent = Codex.connect(wire);
        agent.initialize(() => {});
        calls[0].done({});
        agent.refreshUsage();
        agent.refreshUsage();
        compare(calls.length, 2);
        compare(calls[1].method, "account/rateLimits/read");
        verify(calls[1].optional);
        calls[1].done(null);
        compare(buckets, null);
        agent.receive({method: "account/rateLimits/updated", params: {rateLimits: {
            limitId: "codex", primary: {usedPercent: 65, windowDurationMins: 300, resetsAt: now / 1000 + 7200},
            secondary: {usedPercent: 20, windowDurationMins: 10080}
        }}});
        var usage = {accounts: {cli: buckets}, models: {}};
        var w = Usage.windowsFor(usage, "cli|one");
        compare(w.length, 2);
        compare(w[0].label, "5h");
        compare(w[0].resetAt, now + 7200000);
        compare(w[1].label, "Weekly");
        compare(Usage.limiting(Usage.windowsFor(usage, "cli|two")).percent, 35);
        var updated = Usage.codexBuckets({rateLimits: {limitId:"extra", primary: {usedPercent:100, windowDurationMins:1440}}}, buckets, now);
        compare(updated.extra.windows[0].label, "Daily");
        compare(updated.extra.windows[0].percent, 0);
        compare(updated.codex.windows.length, 2);
        var full = Usage.codexBuckets({rateLimitsByLimitId: {codex: {primary: {usedPercent: 0}, secondary: {usedPercent: null}}}}, null, now);
        compare(full.codex.windows.length, 1);
        compare(full.codex.windows[0].percent, 100);
    }
}
