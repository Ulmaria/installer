import QtQuick
import "../components"

Page {
    id: page
    property bool ok: true
    property string message

    showNavigation: false
    canGoBack: false
    signal retry()
    property bool showLog: false

    Column {
        id: content
        anchors.horizontalCenter: parent.horizontalCenter
        y: page.showLog ? 0 : (parent.height - height) / 2
        Behavior on y { NumberAnimation { duration: Theme.normal; easing.type: Easing.OutCubic } }
        width: Math.min(parent.width, 620)
        spacing: 24

        Rectangle {
            id: badge
            width: 120; height: 120; radius: 60
            anchors.horizontalCenter: parent.horizontalCenter
            color: page.ok ? Theme.primaryContainer : Theme.errorContainer
            scale: 0
            Component.onCompleted: pop.start()
            NumberAnimation on scale { id: pop; running: false; to: 1; duration: 700; easing.type: Easing.OutBack; easing.overshoot: 2.2 }
            Icon {
                anchors.centerIn: parent
                name: page.ok ? "check" : "error"
                size: 64
                fill: 1
                color: page.ok ? Theme.primaryContainerText : Theme.errorContainerText
            }
        }
        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: page.ok ? "All done!" : "Installation failed"
            color: Theme.surfaceText
            font.family: Theme.font
            font.pixelSize: 40
            font.weight: Font.DemiBold
        }
        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            text: page.ok
                  ? backend.branding.name + " is installed. Remove the installation media, then restart to start using it."
                  : page.message
            color: Theme.surfaceVariantText
            font.family: Theme.font
            font.pixelSize: 17
            lineHeight: 1.2
        }
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 12
            PillButton {
                visible: !page.ok
                kind: "tonal"
                icon: "arrow_back"
                text: "Back to summary"
                onClicked: page.retry()
            }
            PillButton {
                visible: !page.ok
                kind: "text"
                icon: page.showLog ? "expand_less" : "terminal"
                text: page.showLog ? "Hide details" : "Show details"
                onClicked: page.showLog = !page.showLog
            }
            PillButton {
                visible: page.ok
                icon: "restart_alt"
                text: "Restart now"
                onClicked: backend.reboot()
            }
        }
    }

    Rectangle {
        visible: page.showLog
        anchors.top: content.bottom
        anchors.topMargin: 20
        anchors.bottom: parent.bottom
        width: parent.width
        radius: Theme.radiusMedium
        color: "#0b0d11"
        ListView {
            anchors.fill: parent
            anchors.margins: 14
            clip: true
            model: Store.log
            Component.onCompleted: positionViewAtEnd()
            onVisibleChanged: if (visible) positionViewAtEnd()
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
