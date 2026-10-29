import QtQuick
import QtQuick.Controls
import QtQuick.Window
import "components"
import "pages"

Window {
    id: window
    width: 1280
    height: 800
    minimumWidth: 1100
    minimumHeight: 700
    visible: true
    visibility: startWindowed ? Window.Windowed : Window.FullScreen
    color: Theme.background
    title: backend.branding.name + " Installer"

    readonly property var steps: [
        { name: "Welcome", icon: "waving_hand", page: welcomePage },
        { name: "Language", icon: "translate", page: languagePage },
        { name: "Time zone", icon: "schedule", page: locationPage },
        { name: "Disk", icon: "hard_drive", page: diskPage },
        { name: "Account", icon: "person", page: accountPage },
        { name: "Extras", icon: "widgets", page: extrasPage },
        { name: "Summary", icon: "fact_check", page: summaryPage },
        { name: "Install", icon: "downloading", page: installPage },
    ]
    readonly property int installStep: 7
    property int current: 0
    property bool finishedOk: false
    property bool installDone: false
    property string failure: ""

    // Used by main.py --screenshots: [file name, page]; page 8 = finished.
    readonly property var screenshotPlan: [["1-welcome", 0], ["2-language", 1], ["3-timezone", 2], ["4-disk", 3],
        ["5-account", 4], ["6-extras", 5], ["7-summary", 6], ["8-installing", 7], ["9-done", 8]]
    property int demoPage: -1
    onDemoPageChanged: {
        if (demoPage === 3) Store.disk = ""
        if (demoPage === 4) { Store.fullName = "Alex Example"; Store.username = "alex"; Store.hostname = "alex-pc"; Store.password = "Correct-Horse-9" }
        if (demoPage === 6) {
            Store.disk = backend.disks[0].path
            Store.diskLabel = backend.disks[0].model + " (" + backend.disks[0].sizeText + ", " + backend.disks[0].path + ")"
            Store.confirmedErase = true
        }
        if (demoPage === 7) { show(7, true); backend.startInstall(Store.asSettings()); return }
        if (demoPage === 8) { finishedOk = true; installDone = true; stack.replace(donePage, { ok: true }, StackView.Immediate); return }
        show(demoPage, true)
    }

    function show(index, forward) {
        current = index
        stack.replace(steps[index].page, {}, forward ? StackView.PushTransition : StackView.PopTransition)
    }
    function next() {
        const page = stack.currentItem
        if (!page.canContinue || !page.leave()) return
        if (current === installStep - 1) {
            Store.log.clear()
            show(installStep, true)
            backend.startInstall(Store.asSettings())
            return
        }
        show(current + 1, true)
    }
    function back() {
        if (current > 0 && stack.currentItem.canGoBack) show(current - 1, false)
    }

    Connections {
        target: backend
        function onLogLine(line) {
            Store.log.append({ line: line })
            if (Store.log.count > 2000) Store.log.remove(0, Store.log.count - 2000)
        }
        function onFinished(ok, message) {
            window.finishedOk = ok
            window.installDone = true
            window.failure = message
            stack.replace(donePage, { ok: ok, message: message }, StackView.PushTransition)
        }
    }

    Shortcut { sequences: ["Return", "Enter"]; enabled: stack.currentItem && stack.currentItem.showNavigation; onActivated: window.next() }

    // ------------------------------------------------------------------ background
    Image {
        id: bg
        anchors.centerIn: parent
        width: parent.width * 1.12
        height: parent.height * 1.12
        source: "image://bg/aurora"
        fillMode: Image.PreserveAspectCrop
        smooth: true
        SequentialAnimation on x {
            running: !Theme.reducedMotion
            loops: Animation.Infinite
            NumberAnimation { to: -window.width * 0.06; duration: 18000; easing.type: Easing.InOutSine }
            NumberAnimation { to: 0; duration: 18000; easing.type: Easing.InOutSine }
        }
        SequentialAnimation on scale {
            running: !Theme.reducedMotion
            loops: Animation.Infinite
            NumberAnimation { to: 1.05; duration: 14000; easing.type: Easing.InOutSine }
            NumberAnimation { to: 1.0; duration: 14000; easing.type: Easing.InOutSine }
        }
    }

    // Measure how fast frames are drawn during the first two seconds; below ~30 fps (software
    // rendering) switch off the never-ending animations so the installer stays responsive.
    FrameAnimation {
        id: fpsProbe
        running: true
        onTriggered: {
            if (elapsedTime < 2) return
            running = false
            const fps = currentFrame / elapsedTime
            Theme.reducedMotion = fps < 30
            console.log("installer: " + fps.toFixed(1) + " fps, reduced motion " + Theme.reducedMotion)
        }
    }

    // ------------------------------------------------------------------ sidebar
    Item {
        id: sidebar
        width: 300
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.margins: 28

        Row {
            id: brand
            spacing: 14
            Rectangle {
                width: 48; height: 48; radius: 16
                color: Theme.primaryContainer
                Icon { anchors.centerIn: parent; name: "local_florist"; fill: 1; color: Theme.primaryContainerText; size: 28 }
            }
            Column {
                anchors.verticalCenter: parent.verticalCenter
                Text { text: backend.branding.name; color: Theme.surfaceText; font.family: Theme.font; font.pixelSize: 22; font.weight: Font.DemiBold }
                Text { text: "Installer"; color: Theme.surfaceVariantText; font.family: Theme.font; font.pixelSize: 14 }
            }
        }

        Column {
            id: stepList
            anchors.top: brand.bottom
            anchors.topMargin: 40
            width: parent.width
            spacing: 4

            Repeater {
                model: window.steps
                delegate: Item {
                    id: stepItem
                    required property var modelData
                    required property int index
                    readonly property bool active: index === window.current && !window.installDone
                    readonly property bool done: index < window.current || (window.installDone && window.finishedOk)
                    width: stepList.width
                    height: 52

                    Rectangle {
                        anchors.fill: parent
                        radius: height / 2
                        color: Theme.secondaryContainer
                        opacity: stepItem.active ? 1 : 0
                        scale: stepItem.active ? 1 : 0.92
                        Behavior on opacity { NumberAnimation { duration: Theme.normal } }
                        Behavior on scale { NumberAnimation { duration: Theme.normal; easing.type: Easing.OutCubic } }
                    }
                    Rectangle {
                        id: dot
                        x: 10
                        width: 32; height: 32; radius: 16
                        anchors.verticalCenter: parent.verticalCenter
                        color: stepItem.done ? Theme.primary : "transparent"
                        border.width: stepItem.done ? 0 : 2
                        border.color: stepItem.active ? Theme.secondaryContainerText : Theme.outlineVariant
                        Behavior on color { ColorAnimation { duration: Theme.normal } }
                        Icon {
                            anchors.centerIn: parent
                            size: 18
                            name: stepItem.done ? "check" : stepItem.modelData.icon
                            fill: stepItem.active ? 1 : 0
                            color: stepItem.done ? Theme.primaryText : stepItem.active ? Theme.secondaryContainerText : Theme.outline
                        }
                    }
                    Text {
                        anchors.left: dot.right
                        anchors.leftMargin: 14
                        anchors.verticalCenter: parent.verticalCenter
                        text: stepItem.modelData.name
                        color: stepItem.active ? Theme.secondaryContainerText : stepItem.done ? Theme.surfaceText : Theme.surfaceVariantText
                        font.family: Theme.font
                        font.pixelSize: 16
                        font.weight: stepItem.active ? Font.Medium : Font.Normal
                    }
                }
            }
        }

        Text {
            anchors.bottom: parent.bottom
            text: backend.arch + "  ·  " + backend.firmware + (backend.mock ? "  ·  preview mode" : "")
            color: Theme.outline
            font.family: Theme.font
            font.pixelSize: 13
        }
    }

    // ------------------------------------------------------------------ content card
    Rectangle {
        id: card
        anchors.left: sidebar.right
        anchors.leftMargin: 8
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.margins: 24
        radius: Theme.radiusXL
        color: Qt.rgba(0.07, 0.075, 0.094, 0.82)
        border.width: 1
        border.color: Qt.rgba(1, 1, 1, 0.06)

        // page header
        Row {
            id: header
            visible: stack.currentItem && stack.currentItem.title !== ""
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 40
            height: visible ? 64 : 0
            spacing: 18
            Rectangle {
                width: 64; height: 64; radius: 22
                color: Theme.primaryContainer
                Icon {
                    anchors.centerIn: parent
                    name: stack.currentItem ? stack.currentItem.icon : ""
                    size: 32
                    fill: 1
                    color: Theme.primaryContainerText
                }
            }
            Column {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 4
                Text {
                    text: stack.currentItem ? stack.currentItem.title : ""
                    color: Theme.surfaceText
                    font.family: Theme.font
                    font.pixelSize: 30
                    font.weight: Font.DemiBold
                }
                Text {
                    text: stack.currentItem ? stack.currentItem.subtitle : ""
                    color: Theme.surfaceVariantText
                    font.family: Theme.font
                    font.pixelSize: 16
                }
            }
        }

        StackView {
            id: stack
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: header.visible ? header.bottom : parent.top
            anchors.bottom: nav.visible ? nav.top : parent.bottom
            anchors.leftMargin: 40
            anchors.rightMargin: 40
            anchors.topMargin: header.visible ? 32 : 40
            anchors.bottomMargin: 24
            clip: true
            initialItem: welcomePage

            pushEnter: Transition {
                ParallelAnimation {
                    NumberAnimation { property: "x"; from: 80; to: 0; duration: Theme.normal; easing.type: Easing.OutCubic }
                    NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Theme.normal; easing.type: Easing.OutCubic }
                }
            }
            pushExit: Transition {
                ParallelAnimation {
                    NumberAnimation { property: "x"; from: 0; to: -80; duration: Theme.fast; easing.type: Easing.InCubic }
                    NumberAnimation { property: "opacity"; from: 1; to: 0; duration: Theme.fast }
                }
            }
            popEnter: Transition {
                ParallelAnimation {
                    NumberAnimation { property: "x"; from: -80; to: 0; duration: Theme.normal; easing.type: Easing.OutCubic }
                    NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Theme.normal; easing.type: Easing.OutCubic }
                }
            }
            popExit: Transition {
                ParallelAnimation {
                    NumberAnimation { property: "x"; from: 0; to: 80; duration: Theme.fast; easing.type: Easing.InCubic }
                    NumberAnimation { property: "opacity"; from: 1; to: 0; duration: Theme.fast }
                }
            }
            replaceEnter: pushEnter
            replaceExit: pushExit
        }

        // While pages slide, swallow clicks so they can't land on the page that is leaving.
        MouseArea {
            anchors.fill: stack
            visible: stack.busy
            z: 10
        }

        // Back / Next
        Item {
            id: nav
            visible: stack.currentItem && stack.currentItem.showNavigation
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: 32
            height: 52

            PillButton {
                visible: window.current > 0 && stack.currentItem && stack.currentItem.canGoBack
                kind: "text"
                icon: "arrow_back"
                text: "Back"
                onClicked: window.back()
            }
            PillButton {
                anchors.right: parent.right
                kind: stack.currentItem ? stack.currentItem.nextKind : "filled"
                text: stack.currentItem ? stack.currentItem.nextLabel : ""
                icon: stack.currentItem ? stack.currentItem.nextIcon : ""
                iconAfter: icon === "arrow_forward"
                enabled: stack.currentItem ? stack.currentItem.canContinue : false
                onClicked: window.next()
            }
        }
    }

    // ------------------------------------------------------------------ pages
    Component { id: welcomePage; WelcomePage {} }
    Component { id: languagePage; LanguagePage {} }
    Component { id: locationPage; LocationPage {} }
    Component { id: diskPage; DiskPage {} }
    Component { id: accountPage; AccountPage {} }
    Component { id: extrasPage; ExtrasPage {} }
    Component { id: summaryPage; SummaryPage {} }
    Component { id: installPage; InstallPage {} }
    Component {
        id: donePage
        DonePage {
            onRetry: {
                window.installDone = false
                Store.confirmedErase = false
                window.show(window.installStep - 1, false)
            }
        }
    }
}
