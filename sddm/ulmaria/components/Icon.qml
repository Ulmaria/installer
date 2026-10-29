import QtQuick

// A Material Symbols Rounded icon by name. fill: 0 outlined, 1 filled.
Text {
    property string name
    property real size: 24
    property real fill: 0

    text: name
    color: Design.surfaceText
    font.family: fill >= 0.5 ? Design.iconsFilled : Design.icons
    font.pixelSize: size
    horizontalAlignment: Text.AlignHCenter
    verticalAlignment: Text.AlignVCenter
}
