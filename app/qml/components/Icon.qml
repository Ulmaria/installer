import QtQuick

// A Material Symbols Rounded icon, by name (e.g. "hard_drive"). fill: 0 outlined, 1 filled.
Text {
    property string name
    property real size: 24
    property real fill: 0

    text: name
    color: Theme.surfaceText
    font.family: fill >= 0.5 ? Theme.iconsFilled : Theme.icons
    font.pixelSize: size
    horizontalAlignment: Text.AlignHCenter
    verticalAlignment: Text.AlignVCenter
    renderType: Text.QtRendering
}
