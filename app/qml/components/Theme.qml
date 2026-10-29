pragma Singleton
import QtQuick

// Material 3 dark palette, close to end4-pC's default look.
QtObject {
    readonly property color background: "#111318"
    readonly property color surface: "#111318"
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
    readonly property color tertiary: "#debcdf"
    readonly property color tertiaryContainer: "#583e5b"
    readonly property color tertiaryContainerText: "#fbd7fc"
    readonly property color error: "#ffb4ab"
    readonly property color errorText: "#690005"
    readonly property color errorContainer: "#93000a"
    readonly property color errorContainerText: "#ffdad6"
    readonly property color success: "#9ad7a4"

    readonly property int radiusSmall: 12
    readonly property int radiusMedium: 18
    readonly property int radiusLarge: 28
    readonly property int radiusXL: 36

    readonly property string font: textFont
    readonly property string icons: iconFont
    readonly property string iconsFilled: iconFontFilled

    // Set by Main.qml when drawing is slow (no GPU, e.g. a VM): turns off the animations that
    // never stop (background drift, logo spin), since each one redraws the whole screen every frame.
    property bool reducedMotion: false

    readonly property int fast: 160
    readonly property int normal: 280
    readonly property int slow: 480
}
