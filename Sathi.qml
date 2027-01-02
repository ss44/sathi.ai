import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import Quickshell.Io

import qs.Common
import qs.Services
import qs.DCommon.Widgets
import qs.Modules.Plugins
import qs.Modals.Common
import "ui"

PluginComponent {
    id: root

    layerNamespacePlugin: "dank:sathi-ai"

    property var displayText: "✨"
    property bool isLoading: false
    property string aiModel: pluginData.aiModel || ""
    readonly property var thinkingPreferences: pluginData.thinkingLevels || ({})
    readonly property string savedThinkingLevel: thinkingPreferences[aiModel] || ""
    readonly property var thinkingInfo: backendSettings.thinkingInfo
    readonly property string thinkingLevel: thinkingInfo && thinkingInfo.levels.some(level => level.value === savedThinkingLevel)
                                          ? savedThinkingLevel : ""
    property bool useGrounding: true
    property string systemPrompt: pluginData.systemPrompt || "You are a helpful assistant. Answer concisely. The chat client you are running in is small so keep answers brief. For context the current date is " + (new Date()).toDateString() + "." 
    property string resizeCorner: pluginData.resizeCorner || "right"
    readonly property bool useSlideout: pluginData.chatPresentation === "slideout"
    property bool chatDetached: false
    property bool popoutSticky: false
    // Hack to find the PluginPopout instance since it's an internal child of PluginComponent
    // and we cannot modify PluginComponent source code.
    property Item _popoutInstance: null
    
    Timer {
        running: true
        repeat: false
        interval: 100
        onTriggered: root.findPopoutInstance()
    }

    onPopoutStickyChanged: {
        if (root._popoutInstance) {
            // Setting backgroundInteractive to false disables the mouse area in the background window,
            // effectively making the popout 'sticky' because background clicks are not caught.
            root._popoutInstance.backgroundInteractive = !root.popoutSticky
            
            // Should release exclusive focus so we can interact with other windows
            if (root.popoutSticky) {
                root._popoutInstance.customKeyboardFocus = WlrKeyboardFocus.OnDemand;
            } else {
                root._popoutInstance.customKeyboardFocus = null;
            }
        }
    }

    function findPopoutInstance() {
        if (root._popoutInstance) return;
        
        // Search through children for an object that looks like the PluginPopout
        // It should have properties like 'shouldBeVisible', 'backgroundInteractive', 'pluginContent'
        for (var i = 0; i < root.data.length; i++) {
            var child = root.data[i];
            if (child && 
                (child.toString().indexOf("PluginPopout") !== -1 ||
                ("shouldBeVisible" in child && "backgroundInteractive" in child))
               ) {
                root._popoutInstance = child;

                // Prevents the popout from losing its content when hidden, which seems to be an issue with nested popouts or something related to the way PluginComponent manages its children.
                if (root._popoutInstance.contentLoader) {
                    try {
                        root._popoutInstance.contentLoader.active = true;
                        console.debug("Sathi: Forced popout content to stay active (nested)");
                    } catch (e) { console.warn(e) }
                }

                console.debug("Sathi: Found popout instance via hack");
                break;
            }
        }
    }

    horizontalBarPill: Component {
        Row {
            spacing: Theme.spacingXS
            StyledText {
                text: root.displayText
                font.pixelSize: Theme.fontSizeMedium
                color: Theme.surfaceText
                anchors.verticalCenter: parent.verticalCenter
            }
        }
    }

    verticalBarPill: Component {
        Column {
            spacing: Theme.spacingXS
            StyledText {
                text: root.displayText
                font.pixelSize: Theme.fontSizeMedium
                color: Theme.surfaceText
            }
        }
    }

    property ListModel chatModel: ListModel { }
    property ListModel availableAisModel: ListModel { }
    property bool isModelAvailable: true

    property bool popoutContentVisible: false
    readonly property bool chatVisible: useSlideout
        ? (slideoutLoader.item?.isVisible || windowLoader.item?.showing || false)
        : (_popoutInstance?.shouldBeVisible ?? popoutContentVisible)

    Process {
        id: hiddenNotificationProcess
        property string message: ""
        command: ["dms", "notify",
            "Sathi.AI",
            message.substring(0, 100) + (message.length > 100 ? "..." : ""),
            "--icon", Qt.resolvedUrl('./assets/star.png').toString().replace("file://", "")
        ]
        running: false
        
        onExited: exitCode => {
            if (exitCode !== 0) {
                // dms notify failed, fallback to ToastService
                ToastService.showInfo("Sathi.AI", message.substring(0, 100) + (message.length > 100 ? "..." : ""));
            }
        }
    }

    onAvailableAisModelChanged: {
        root.checkModelAvailability();
    }

    function checkModelAvailability() {
        if (!root.aiModel) {
            root.isModelAvailable = false; // Or false if strict, but if empty usually means not set/default
            return;
        }

        root.isModelAvailable = backendSettings.isModelAvailable(root.aiModel);
        console.debug("Model availability for " + root.aiModel + ": " + root.isModelAvailable);
    }

    function showMessageAlertIfHidden(message) {
        if (!pluginData.showMessageAlerts || root.chatVisible)
            return;

        console.debug("Showing hidden message notification:", message)
        hiddenNotificationProcess.message = message
        hiddenNotificationProcess.running = true
    }

    CommandRunner { id: commandRunnerProcess }
    PersonalFiles {
        id: personalFiles
        personalEnabled: chatDraft.personalEnabled
    }

    ChatDraft {
        id: chatDraft
        personalEnabled: root.pluginData.usePersonalAgents === true
        model: root.aiModel
        readFiles: (action, key, callback) => personalFiles.read(action, key, callback)
        onSubmitted: (message, personal) => root.processMessage(message, personal)
    }

    ChatBackendChat {
        commandRunner: commandRunnerProcess
        id: backendChat
        allowCommandTools: pluginData.allowCommandTools === true
        personalEnabled: chatDraft.personalEnabled
        persistChatHistory: pluginData.persistChatHistory ?? false

        thinkingLevel: root.savedThinkingLevel
        model: root.aiModel
        useGrounding: root.useGrounding
        systemPrompt: root.systemPrompt
        maxHistory: pluginData.maxMessageHistory || 20

        smartContext: pluginData.smartContext === true
        fastModel: pluginData.smartContextModel || ""

        pluginId: root.pluginId
        pluginService: root.pluginService

        onNewMessage: (text, isError, metadata) => {
            root.isLoading = false;
            // Remove the thinking bubble if it exists
            if (chatModel.count > 0) {
                 var last = chatModel.get(chatModel.count - 1);
                 if (last.isThinking === true) {
                     chatModel.remove(chatModel.count - 1);
                 }
             }
            chatModel.append(createChatEntry(text, false, true, false, metadata));

            root.pruneUiHistory();
            
            if (!metadata?.commandRecords) root.showMessageAlertIfHidden(text);
        }

        onRoutingStatus: (status) => {
            root.updateThinkingStatus(status);
        }

        onChatHistoryLoaded: (chatHistory) => {
            console.debug("Chat history loaded:", chatHistory);
            for (var i = 0; i < chatHistory.length; i++) {
                var message = chatHistory[i];
                chatModel.append(createChatEntry(
                    message.content,
                    message.role === "user",
                    false,
                    false,
                    message.metadata || {}
                ));
            }
            root.pruneUiHistory();
        }
    }

    ChatBackendSettings {
        id: backendSettings
        selectedModel: root.aiModel
        chatVisible: root.chatVisible
        customProviders: pluginData.customProviders || []
        geminiApiKey: pluginData.geminiApiKey || ""
        openaiApiKey: pluginData.openaiApiKey || ""
        anthropicApiKey: pluginData.anthropicApiKey || ""
        ollamaUrl: pluginData.ollamaUrl || ""
        lmstudioUrl: pluginData.lmstudioUrl || ""

        onLocalAgentError: (provider, reason) => ToastService.showError(provider, reason)

        onClearingModels: () => {
            console.debug("Clearing existing models before reload");
            backendChat.commands.reset();
            backendChat.refreshCommands();
            availableAisModel.clear();
        }

        onNewModels: (models, isError) => {
            try {
                var data = JSON.parse(models);
                for (var i = 0; i < data.length; i++) {
                    availableAisModel.append(data[i]); // Append each item to the ListModel
                }
                root.checkModelAvailability();
                backendChat.refreshCommands();
            } catch (err) {
                console.error('failed to set models:', err)
            }
        }
    }

    function pruneUiHistory() {
        while (chatModel.count > 500) {
            chatModel.remove(0);
        }
    }

    function createChatEntry(text, isUser, shouldAnimate, isThinking, metadata) {
        return {
            "text": text,
            "isUser": isUser,
            "shouldAnimate": shouldAnimate,
            "isThinking": isThinking,
            "thinkingStartTime": isThinking ? Date.now() : 0,
            "thinkingStatus": "",
            "commandRecords": metadata?.commandRecords || "[]",
            "metadata": metadata || {}
        };
    }

    // Live routing status for the thinking bubble (smarter context phases).
    function updateThinkingStatus(status) {
        for (var i = chatModel.count - 1; i >= 0; i--) {
            var entry = chatModel.get(i);
            if (entry.isThinking === true) {
                chatModel.setProperty(i, "thinkingStatus", status);
                return;
            }
        }
    }

    function processMessage(message, personal) {
        if (root.isLoading) {
            try {
                backendChat.abortCurrentRequest();
            } catch (e) {
                console.error("Error aborting request: " + e);
            }
            if (chatModel.count > 0) {
                 var last = chatModel.get(chatModel.count - 1);
                 if (last && last.isThinking === true) {
                     chatModel.remove(chatModel.count - 1);
                 }
            }
        }

        const metadata = personal?.skill ? {skillName: personal.skill.name} : {};
        chatModel.append(createChatEntry(message, true, false, false, metadata));
        root.pruneUiHistory();
        root.isLoading = true;
        
        chatModel.append(createChatEntry("", false, true, true, {}));
        backendChat.sendMessage(message, personal);
    }

    popoutContent: chatPopout
    pillClickAction: useSlideout ? toggleSlideout : null

    onUseSlideoutChanged: {
        if (useSlideout)
            closePopout();
        else
            chatDetached = false;
    }

    function toggleSlideout(x, y, width, section, screen) {
        if (chatDetached) {
            windowLoader.item.toggle();
            return;
        }
        const panel = slideoutLoader.item;
        panel.modelData = screen;
        panel.toggle();
    }

    Loader {
        id: slideoutLoader
        active: root.useSlideout
        sourceComponent: ChatSlideout {
            savedWidth: root.pluginData.slideoutWidth || 480
            triggerUsesOverlayLayer: LayerShell.envUsesOverlay("DMS_DANKBAR_LAYER", root.barConfig?.useOverlayLayer ?? false)
            chatComponent: root.chatDetached ? null : chatContent
            onWidthSelected: value => root.pluginService.savePluginData(root.pluginId, "slideoutWidth", value)
            onDetachRequested: {
                hide();
                root.chatDetached = true;
            }
        }
    }

    Loader {
        id: windowLoader
        active: root.useSlideout && root.chatDetached
        sourceComponent: ChatWindow {
            chatComponent: chatContent
            onDismissRequested: root.chatDetached = false
            onDockRequested: {
                root.chatDetached = false;
                slideoutLoader.item.show();
            }
        }
    }

    Component {
        id: chatPopout
        PopoutComponent {
            id: popoutColumn
            onVisibleChanged: {
                root.popoutContentVisible = visible;
                if (visible)
                    popoutChat.item?.focusInput();
            }

            Loader {
                id: popoutChat
                active: !root.useSlideout
                width: parent.width
                height: root.popoutHeight - popoutColumn.headerHeight - popoutColumn.detailsHeight - Theme.spacingL
                sourceComponent: chatContent
            }
        }
    }

    Component {
        id: chatContent
        Item {
            id: chatView

            function focusInput() {
                columnBottomSection.focusInput();
            }

            EmptyChatState {
                isVisible: availableAisModel.count === 0
            }

            Flickable {
                id: flickable
                visible: availableAisModel.count > 0
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: commandPanel.top
                anchors.bottomMargin: Theme.spacingL
                anchors.margins: Theme.spacingL

                contentWidth: width
                contentHeight: chatColumn.height
                clip: true
                flickableDirection: Flickable.VerticalFlick

                function scrollToBottom() {
                    if (contentHeight > height)
                        contentY = contentHeight - height;
                }

                Column {
                    id: chatColumn
                    width: parent.width
                    spacing: Theme.spacingL
                    padding: Theme.spacingL

                    onHeightChanged: flickable.scrollToBottom()

                    Repeater {
                        model: root.chatModel
                        delegate: ChatBubble {
                            commandRecords: model.commandRecords
                            text: model.text
                            isUser: model.isUser
                            shouldAnimate: model.shouldAnimate
                            isThinking: model.isThinking !== undefined ? model.isThinking : false
                            thinkingStartTime: model.thinkingStartTime !== undefined ? model.thinkingStartTime : 0
                            thinkingStatus: model.thinkingStatus !== undefined ? model.thinkingStatus : ""
                            metadata: model.metadata !== undefined ? model.metadata : ({})
                            showMessageDetails: pluginData.showMessageDetails === true
                            width: chatColumn.width - (chatColumn.padding * 2)
                            onAnimationCompleted: model.shouldAnimate = false
                        }
                    }
                }
            }

            CommandPanel {
                id: commandPanel
                controller: backendChat.commands
                supported: backendChat.supportsCommands
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: columnBottomSection.top
                anchors.margins: Theme.spacingM
                height: visible ? implicitHeight : 0
            }

            ChatBottomBar {
                id: columnBottomSection
                availableAisModel: root.availableAisModel
                usage: backendSettings.usage
                chatVisible: root.chatVisible
                onRefreshUsage: backendSettings.refreshUsage()
                aiModel: root.aiModel
                thinkingInfo: root.thinkingInfo
                thinkingLevel: root.thinkingLevel
                onThinkingLevelSelected: level => {
                    var prefs = Object.assign({}, root.thinkingPreferences);
                    prefs[root.aiModel] = level;
                    root.pluginService.savePluginData(root.pluginId, "thinkingLevels", prefs);
                }
                isModelAvailable: root.isModelAvailable
                draft: chatDraft
                showPinButton: !root.useSlideout
                popoutSticky: root.popoutSticky
                popoutHeight: root.useSlideout ? chatView.height : root.popoutHeight
                pluginId: root.pluginId
                pluginService: root.pluginService
                resizeCorner: root.resizeCorner
                resizeGripSize: resizeGrip.visible ? resizeGrip.gripSize : 0

                onClearChat: () => {
                    chatDraft.cancel();
                    backendChat.abortCurrentRequest();
                    root.isLoading = false;
                    backendSettings.clearLocalSessions();
                    backendChat.clearChat();
                }
                onToggleSticky: () => root.popoutSticky = !root.popoutSticky
                onCheckModelAvailability: () => root.checkModelAvailability()
                onAiModelChanged: root.aiModel = aiModel
            }

            ResizeGrip {
                id: resizeGrip
                visible: !root.useSlideout
                resizeCorner: root.resizeCorner
                popoutWidth: root.popoutWidth
                popoutHeight: root.popoutHeight
                pluginId: root.pluginId
                pluginService: root.pluginService

                onPopoutWidthChanged: root.popoutWidth = popoutWidth
                onPopoutHeightChanged: root.popoutHeight = popoutHeight
            }
        }
    }

    popoutWidth: pluginData.windowWidth || 400
    popoutHeight: pluginData.windowHeight || 500
}
