import QtQuick
import "../components"

Page {
    id: page
    title: "Installing " + backend.branding.name
    subtitle: "You can keep this window open; the computer restarts when you choose."
    icon: "downloading"
    showNavigation: false
    canGoBack: false

    property bool showLog: false
    readonly property var tips: [
        { icon: "apps", text: "Press <b>Super</b> to open the launcher and search for apps and settings." },
        { icon: "keyboard_command_key", text: "Type <b>&lt;</b> in the launcher to see every keyboard shortcut." },
        { icon: "tune", text: "<b>Super + Escape</b> opens the end4-pC settings panel." },
        { icon: "terminal", text: "<b>Super + Enter</b> opens a terminal." },
        { icon: "package_2", text: "Install apps with <b>sudo pacman -S</b>, or from the AUR with <b>yay -S</b>." },
    ]
    property int tip: 0

    Timer { interval: 6000; running: true; repeat: true; onTriggered: page.tip = (page.tip + 1) % page.tips.length }

    Row {
        anchors.fill: parent
        spacing: 40

        // progress ring
        Item {
            id: ringBox
            width: page.showLog ? 0 : Math.min(320, parent.height)
            height: parent.height
            visible: width > 0
            clip: true
            Behavior on width { NumberAnimation { duration: Theme.normal; easing.type: Easing.OutCubic } }

            Canvas {
                id: ring
                width: Math.min(280, parent.width)
                height: width
                anchors.horizontalCenter: parent.horizontalCenter
                y: 8
                property real value: backend.progress / 100
                property real spin: 0
                Behavior on value { NumberAnimation { duration: 600; easing.type: Easing.OutCubic } }
                onValueChanged: requestPaint()
                onSpinChanged: requestPaint()
                NumberAnimation on spin { running: !Theme.reducedMotion; from: 0; to: 1; duration: 2400; loops: Animation.Infinite }
                onPaint: {
                    const ctx = getContext("2d")
                    const r = width / 2 - 14
                    ctx.reset()
                    ctx.lineCap = "round"
                    ctx.lineWidth = 14
                    ctx.strokeStyle = Theme.surfaceContainerHighest
                    ctx.beginPath(); ctx.arc(width / 2, height / 2, r, 0, 2 * Math.PI); ctx.stroke()
                    ctx.strokeStyle = Theme.primary
                    const start = -Math.PI / 2
                    ctx.beginPath(); ctx.arc(width / 2, height / 2, r, start, start + Math.max(0.02, value) * 2 * Math.PI); ctx.stroke()
                    // small travelling dot so it never looks frozen during long steps
                    const a = start + spin * 2 * Math.PI
                    ctx.fillStyle = Theme.tertiary
                    ctx.beginPath(); ctx.arc(width / 2 + (r - 26) * Math.cos(a), height / 2 + (r - 26) * Math.sin(a), 4, 0, 2 * Math.PI); ctx.fill()
                }
                Column {
                    anchors.centerIn: parent
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: backend.progress + "%"
                        color: Theme.surfaceText
                        font.family: Theme.font
                        font.pixelSize: 56
                        font.weight: Font.DemiBold
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: "complete"
                        color: Theme.surfaceVariantText
                        font.family: Theme.font
                        font.pixelSize: 15
                    }
                }
            }
        }

        Column {
            width: parent.width - ringBox.width - (ringBox.visible ? parent.spacing : 0)
            height: parent.height
            spacing: 18

            Text {
                width: parent.width
                text: backend.status
                color: Theme.surfaceText
                font.family: Theme.font
                font.pixelSize: 24
                font.weight: Font.Medium
                wrapMode: Text.WordWrap
            }
            // linear bar, always visible (and the only one when the log is open)
            Rectangle {
                width: parent.width
                height: 8
                radius: 4
                color: Theme.surfaceContainerHighest
                Rectangle {
                    height: parent.height
                    radius: 4
                    width: parent.width * backend.progress / 100
                    color: Theme.primary
                    Behavior on width { NumberAnimation { duration: 600; easing.type: Easing.OutCubic } }
                }
            }

            // rotating tips
            Rectangle {
                visible: !page.showLog
                width: parent.width
                height: 96
                radius: Theme.radiusLarge
                color: Theme.surfaceContainer
                Row {
                    id: tipRow
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.margins: 22
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 16
                    opacity: 1
                    Rectangle {
                        width: 48; height: 48; radius: 16
                        color: Theme.tertiaryContainer
                        Icon { anchors.centerIn: parent; name: page.tips[page.tip].icon; color: Theme.tertiaryContainerText; fill: 1 }
                    }
                    Text {
                        width: parent.width - 64
                        anchors.verticalCenter: parent.verticalCenter
                        text: page.tips[page.tip].text
                        textFormat: Text.StyledText
                        color: Theme.surfaceText
                        font.family: Theme.font
                        font.pixelSize: 16
                        wrapMode: Text.WordWrap
                    }
                }
                Connections {
                    target: page
                    function onTipChanged() { fade.restart() }
                }
                SequentialAnimation {
                    id: fade
                    NumberAnimation { target: tipRow; property: "opacity"; from: 0; to: 1; duration: Theme.slow }
                }
            }

            PillButton {
                kind: "tonal"
                icon: page.showLog ? "expand_less" : "terminal"
                text: page.showLog ? "Hide details" : "Show details"
                onClicked: page.showLog = !page.showLog
            }

            Rectangle {
                visible: page.showLog
                width: parent.width
                height: parent.height - y
                radius: Theme.radiusMedium
                color: "#0b0d11"
                ListView {
                    id: logView
                    anchors.fill: parent
                    anchors.margins: 14
                    clip: true
                    model: Store.log
                    onCountChanged: positionViewAtEnd()
                    delegate: Text {
                        required property string line
                        width: ListView.view.width
                        text: line
                        color: line.startsWith("ERROR") ? Theme.error : "#b8bcc8"
                        font.family: "monospace"
                        font.pixelSize: 12
                        wrapMode: Text.WrapAnywhere
                    }
                }
            }
        }
    }
}
