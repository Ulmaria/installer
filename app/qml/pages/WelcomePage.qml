import QtQuick
import "../components"

Page {
    title: ""
    nextLabel: "Get started"
    canGoBack: false

    Column {
        anchors.centerIn: parent
        width: Math.min(parent.width, 900)
        spacing: 28

        // Logo: layered rounded shapes in the theme colours
        Item {
            width: 132; height: 132
            anchors.horizontalCenter: parent.horizontalCenter
            Rectangle {
                anchors.fill: parent
                radius: 44
                rotation: spin.angle
                color: Theme.primaryContainer
            }
            Rectangle {
                anchors.fill: parent
                anchors.margins: 14
                radius: 34
                rotation: -spin.angle * 1.5
                color: Theme.tertiaryContainer
                opacity: 0.85
            }
            Icon {
                anchors.centerIn: parent
                name: "local_florist"
                fill: 1
                size: 56
                color: Theme.primaryContainerText
            }
            QtObject {
                id: spin
                property real angle: 0
                NumberAnimation on angle { running: !Theme.reducedMotion; from: 0; to: 360; duration: 24000; loops: Animation.Infinite }
            }
        }

        Column {
            width: parent.width
            spacing: 10
            Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: "Welcome to " + backend.branding.name
                color: Theme.surfaceText
                font.family: Theme.font
                font.pixelSize: 44
                font.weight: Font.DemiBold
            }
            Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: backend.branding.tagline
                color: Theme.surfaceVariantText
                font.family: Theme.font
                font.pixelSize: 18
                wrapMode: Text.WordWrap
            }
        }

        Row {
            spacing: 10
            anchors.horizontalCenter: parent.horizontalCenter
            Repeater {
                model: backend.branding.features
                delegate: Rectangle {
                    required property var modelData
                    height: 44
                    width: chip.implicitWidth + 32
                    radius: 14
                    color: Theme.surfaceContainerHigh
                    Row {
                        id: chip
                        anchors.centerIn: parent
                        spacing: 8
                        Icon { name: modelData.icon; size: 20; color: Theme.primary; anchors.verticalCenter: parent.verticalCenter }
                        Text {
                            text: modelData.text
                            color: Theme.surfaceText
                            font.family: Theme.font
                            font.pixelSize: 14
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }
                }
            }
        }

        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: "Installing takes about 20–40 minutes and needs an internet connection."
            color: Theme.outline
            font.family: Theme.font
            font.pixelSize: 14
        }
    }
}
