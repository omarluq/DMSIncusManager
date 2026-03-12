import QtQuick
import qs.Common
import qs.Widgets
import qs.Modules.Plugins

PluginSettings {
    id: root
    pluginId: IncusService.pluginId

    StyledText {
        width: parent.width
        text: "Incus Manager Settings"
        font.pixelSize: Theme.fontSizeLarge
        font.weight: Font.Bold
        color: Theme.surfaceText
    }

    StyledText {
        width: parent.width
        text: "Configure how Incus instances are monitored and managed from your bar."
        font.pixelSize: Theme.fontSizeSmall
        color: Theme.surfaceVariantText
        wrapMode: Text.WordWrap
    }

    StringSetting {
        settingKey: "incusBinary"
        label: "Incus Binary"
        description: "Path or name of the Incus CLI binary to use."
        defaultValue: IncusService.defaults.incusBinary
        placeholder: IncusService.defaults.incusBinary
    }

    SliderSetting {
        settingKey: "debounceDelay"
        label: "Debounce Delay"
        description: "Delay before refreshing the instance list after Incus lifecycle events."
        defaultValue: IncusService.defaults.debounceDelay
        minimum: 100
        maximum: 2000
        unit: "ms"
        leftIcon: "schedule"
    }

    StringSetting {
        settingKey: "terminalApp"
        label: "Terminal Application"
        description: "Command used to launch terminal windows for shell and log actions."
        defaultValue: IncusService.defaults.terminalApp
        placeholder: IncusService.defaults.terminalApp
    }

    StringSetting {
        settingKey: "shellPath"
        label: "Shell Path"
        description: "Shell to use when executing commands inside instances."
        defaultValue: IncusService.defaults.shellPath
        placeholder: IncusService.defaults.shellPath
    }

    ToggleSetting {
        settingKey: "autoScrollOnExpand"
        label: "Auto-scroll on Expand"
        description: "Automatically scroll to keep expanded instances or projects in view."
        defaultValue: true
    }
}
