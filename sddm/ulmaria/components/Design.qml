pragma Singleton
import QtQuick

// Same Material 3 palette and fonts as the installer (app/qml/components/Theme.qml).
QtObject {
    readonly property color background: "#111318"
    readonly property color surfaceContainerLow: "#191c20"
    readonly property color surfaceContainer: "#1d2024"
    readonly property color surfaceContainerHigh: "#282a2f"
    readonly property color surfaceContainerHighest: "#33353a"
    readonly property color surfaceText: "#e2e2e9"
    readonly property color surfaceVariantText: "#c4c6d0"
    readonly property color outline: "#8e9099"
    readonly property color outlineVariant: "#44474f"

    readonly property color primary: "#adc6ff"
    readonly property color primaryText: "#102f60"
    readonly property color primaryContainer: "#2b4678"
    readonly property color primaryContainerText: "#d8e2ff"
    readonly property color secondaryContainer: "#3f4759"
    readonly property color secondaryContainerText: "#dbe2f9"
    readonly property color tertiaryContainer: "#583e5b"
    readonly property color tertiaryContainerText: "#fbd7fc"
    readonly property color error: "#ffb4ab"
    readonly property color errorContainer: "#93000a"
    readonly property color errorContainerText: "#ffdad6"

    readonly property string font: "Rubik"
    readonly property string icons: "Material Symbols Rounded"
    readonly property string iconsFilled: "Material Symbols Rounded Filled"

    readonly property int fast: 160
    readonly property int normal: 280
    readonly property int slow: 480
}
