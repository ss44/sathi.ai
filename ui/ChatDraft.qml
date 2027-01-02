import QtQuick

// Shared by the popout, slideout and detached window. Only display metadata
// lives on the draft. Read the actual instructions afresh at Send.
QtObject {
    id: root
    required property var readFiles
    property bool personalEnabled: false
    property string model: ""
    property string text: ""
    property var selected: null
    property var skills: []
    property bool discovering: false
    property bool preparing: false
    property string problem: ""
    property int generation: 0
    property int consentVersion: 0
    readonly property bool skillCommand: /^\/skills(?:\s|$)/.test(text)
    readonly property bool picking: personalEnabled && skillCommand
    readonly property string query: picking ? text.slice(7).trim().toLowerCase() : ""
    readonly property var matches: skills.filter(s => (s.name + " " + s.description).toLowerCase().includes(query))
    readonly property bool canSend: !picking && !preparing && (!!selected || !!text.trim())
    signal submitted(string message, var personal)

    onPersonalEnabledChanged: {
        if (!personalEnabled) {
            ++consentVersion;
            cancel();
            if (skillCommand) text = "";
        }
    }
    onModelChanged: {
        ++consentVersion;
        if (preparing) cancel();
    }

    function cancel() {
        ++generation;
        selected = null;
        skills = [];
        preparing = discovering = false;
        problem = "";
        if (picking) text = "";
    }

    onPickingChanged: {
        const token = ++generation;
        skills = [];
        problem = "";
        discovering = picking;
        if (!picking) return;
        readFiles("list", "", result => {
            if (token !== generation) return;
            discovering = false;
            if (!result) problem = "Could not list skills. Check that Python 3 is installed.";
            skills = result?.skills || [];
        });
    }

    function choose(skill) {
        if (!picking) return;
        if (skill) selected = skill;
        text = "";
    }

    function submit() {
        if (!canSend) return;
        const message = text;
        if (!personalEnabled) {
            text = "";
            submitted(message, null);
            return;
        }
        const token = ++generation;
        const selection = selected;
        preparing = true;
        problem = "";
        readFiles("send", selection?.id || "", result => {
            if (token !== generation || !personalEnabled) return;
            preparing = false;
            if (selection && (result?.skill?.id !== selection.id || result.skill.name !== selection.name)) {
                problem = "Could not load " + selection.name + ". Remove the skill or choose it again.";
                return;
            }
            const version = consentVersion;
            const personal = {
                preferences: result?.preferences || "",
                skill: selection ? result.skill : null,
                current: () => root.personalEnabled && version === root.consentVersion
            };
            selected = null;
            text = "";
            submitted(message, personal.preferences || personal.skill ? personal : null);
        });
    }
}
