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
    readonly property string aiModel: chatSessions.current?.model || ""
    readonly property var thinkingPreferences: pluginData.thinkingLevels || ({})
    readonly property string savedThinkingLevel: thinkingPreferences[aiModel] || ""
    readonly property var thinkingInfo: backendSettings.thinkingInfo
    readonly property string thinkingLevel: thinkingInfo && thinkingInfo.levels.some(level => level.value === savedThinkingLevel)
                                          ? savedThinkingLevel : ""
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

    onAiModelChanged: {
        root.checkModelAvailability();
    }

    function checkModelAvailability() {
        if (!root.aiModel) {
            root.isModelAvailable = false;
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

    ChatSessions {
        id: chatSessions
        runnerFactory: Component { CommandRunner {} }
        readerFactory: Component { PersonalFiles { personalEnabled: chatSessions.personalEnabled } }
        allowCommandTools: root.pluginData.allowCommandTools === true
        personalEnabled: root.pluginData.usePersonalAgents === true
        pluginId: root.pluginId
        pluginService: root.pluginService
        defaultModel: root.pluginData.aiModel || ""
        persist: root.pluginData.persistChatHistory ?? false
        thinkingLevels: root.thinkingPreferences
        systemPrompt: root.systemPrompt
        maxHistory: root.pluginData.maxMessageHistory || 20
        smartContext: root.pluginData.smartContext === true
        fastModel: root.pluginData.smartContextModel || ""
        onReceived: text => root.showMessageAlertIfHidden(text)
        onResetLocalSessions: tabId => backendSettings.clearLocalSessions(tabId)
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
            chatSessions.refreshCommands(true);
            availableAisModel.clear();
        }

        onNewModels: (models, isError) => {
            try {
                var data = JSON.parse(models);
                for (var i = 0; i < data.length; i++) {
                    availableAisModel.append(data[i]); // Append each item to the ListModel
                }
                if (data.length && chatSessions.current && !chatSessions.current.model)
                    chatSessions.selectModel(data[0].id);
                root.checkModelAvailability();
                chatSessions.refreshCommands(false);
            } catch (err) {
                console.error('failed to set models:', err)
            }
        }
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
        Loader {
            active: !!chatSessions.current
            sourceComponent: chatViewComponent
            function focusInput() { item?.focusInput(); }
        }
    }

    Component {
        id: chatViewComponent
        Item {
            id: chatView

            function focusInput() {
                columnBottomSection.focusInput();
            }

            Keys.onPressed: event => {
                if (!tabBar.visible || !(event.modifiers & Qt.ControlModifier)) return;
                if (event.key === Qt.Key_T) chatSessions.add();
                else if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab)
                    chatSessions.cycle(event.modifiers & Qt.ShiftModifier ? -1 : 1);
                else return;
                event.accepted = true;
                focusInput();
            }

            ChatTabBar {
                id: tabBar
                sessions: chatSessions
                models: root.availableAisModel
                visible: !!chatSessions.current && models.count > 0
                vertical: root.pluginData.chatTabPosition === "side"
                x: vertical ? Theme.spacingXS : Theme.spacingL
                y: Theme.spacingXS
                width: vertical ? size : parent.width - 2 * x
                height: vertical ? parent.height - 2 * y
                    - (resizeGrip.visible && root.resizeCorner === "left" ? resizeGrip.gripSize : 0) : size
                onFocusRequested: chatView.focusInput()
            }

            EmptyChatState {
                isVisible: availableAisModel.count === 0
            }

            Flickable {
                id: flickable
                visible: availableAisModel.count > 0
                anchors.top: tabBar.vertical ? parent.top : tabBar.bottom
                anchors.left: tabBar.vertical ? tabBar.right : parent.left
                anchors.right: parent.right
                anchors.bottom: commandPanel.top
                anchors.margins: Theme.spacingL
                anchors.topMargin: 0
                anchors.leftMargin: tabBar.vertical ? 0 : Theme.spacingL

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
                        model: chatSessions.current?.messages ?? null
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
                controller: chatSessions.current.commands
                supported: chatSessions.current.supportsCommands
                anchors.left: columnBottomSection.left
                anchors.right: columnBottomSection.right
                anchors.bottom: columnBottomSection.top
                anchors.bottomMargin: Theme.spacingM
                height: visible ? implicitHeight : 0
            }

            ChatBottomBar {
                id: columnBottomSection
                chat: chatSessions.current
                anchors.leftMargin: tabBar.vertical ? tabBar.x + tabBar.width + Theme.spacingXS : Theme.spacingL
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
                showPinButton: !root.useSlideout
                popoutSticky: root.popoutSticky
                popoutHeight: root.useSlideout ? chatView.height : root.popoutHeight
                resizeCorner: root.resizeCorner
                resizeGripSize: resizeGrip.visible ? resizeGrip.gripSize : 0

                onModelSelected: model => chatSessions.selectModel(model)
                onClearChat: tab => chatSessions.clear(tab)
                onToggleSticky: () => root.popoutSticky = !root.popoutSticky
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
