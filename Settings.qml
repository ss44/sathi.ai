import QtQuick
import qs.Common
import qs.Modules.Plugins
import qs.DCommon.Widgets
import "ui"

PluginSettings {
    id: root
    pluginId: "sathiAi"

    StyledText {
        width: parent.width
        text: "Sathi AI Plugin Settings"
        font.pixelSize: Theme.fontSizeLarge
        font.weight: Font.Bold
        color: Theme.surfaceText
    }
    
    ProviderList {
        width: parent.width
    }

    StringSetting {
        settingKey: "systemPrompt"
        label: "System Prompt"
        description: "Initial instruction given to the AI to define its behavior."
        placeholder: "You are a helpful assistant..."
        defaultValue: "You are a helpful assistant. Answer concisely. The chat client you are running in is small so keep answers brief." 
    }

    ToggleSetting {
        settingKey: "usePersonalAgents"
        label: "Use personal instructions and skills from ~/.agents"
        description: "Sathi reads local instructions and sends them and any skill you select with /skills to the active model. Browsing stays local. Requires Python 3."
        defaultValue: false
    }

    SelectionSetting {
        settingKey: "chatPresentation"
        label: "Chat window"
        description: "Choose how the bar icon opens Sathi."
        options: [
            { "label": "Popout", "value": "popout" },
            { "label": "Slideout", "value": "slideout" }
        ]
        defaultValue: "popout"
    }

    SelectionSetting {
        settingKey: "chatTabPosition"
        label: "Chat tabs"
        description: "Show chat icons across the top or down the left side."
        options: [
            { "label": "Top", "value": "top" },
            { "label": "Side", "value": "side" }
        ]
        defaultValue: "top"
    }

    SelectionSetting {
        settingKey: "resizeCorner"
        label: "Resize Corner"
        description: "Choose which corner of the popout should be used for resizing."
        options: [
            { "label": "Bottom Right", "value": "right" },
            { "label": "Bottom Left", "value": "left" }
        ]
        defaultValue: "right"
    }

    SliderSetting {
        settingKey: "maxMessageHistory"
        label: "Max Context History"
        description: "Limits the number of messages sent to the AI. Higher values provide better context but may slow down responses."
        defaultValue: 20
        minimum: 2
        maximum: 100
    }

    ToggleSetting {
        settingKey: "persistChatHistory"
        label: "Persist Chat History across Sessions"
        description: "Restore open tabs, models and chat history after restarting. Drafts stay in memory only."
        defaultValue: false
    }

    ToggleSetting {
        settingKey: "smartContext"
        label: "Smarter Context"
        description: "Organizes older chat turns into summarized context buckets. The AI is asked which buckets it needs instead of always sending the full history, cutting token usage on long chats."
        defaultValue: false
    }

    ToggleSetting {
        settingKey: "allowCommandTools"
        label: "Allow Sathi command tools"
        description: "Choose a folder in chat and approve each read-only listing or size report before sharing it with an OpenAI-compatible model. Requires the Linux sandbox runner."
        defaultValue: false
    }

    FastModelSelector {
        width: parent.width
    }

    ToggleSetting {
        settingKey: "showMessageAlerts"
        label: "Show Message Alerts"
        description: "Enable or disable message alerts when the chat is hidden."
        defaultValue: false
    }

    ToggleSetting {
        settingKey: "showMessageDetails"
        label: "Show Message Details"
        description: "Display an icon on hovered messages with details like token usage and cost."
        defaultValue: false
    }
}
