import QtQuick
import "../components"

Page {
    id: page
    title: "Your account"
    subtitle: Store.encrypt ? "This account can administer the computer. Its password also unlocks the disk."
                           : "This account can administer the computer with sudo."
    icon: "person"

    // Values saved earlier count as edited, so going back to this page keeps them.
    property bool usernameEdited: Store.username !== ""
    property bool hostnameEdited: Store.hostname !== ""
    property bool showErrors: false

    readonly property string usernameError: backend.usernameError(user.text)
    readonly property string hostnameError: backend.hostnameError(host.text)
    readonly property string passwordError: pass.text.length === 0 ? "Choose a password."
                                          : pass.text.length < 8 ? "Use at least 8 characters." : ""
    readonly property string confirmError: confirm.text !== pass.text ? "The passwords don't match." : ""
    readonly property int strength: {
        const p = pass.text
        let s = 0
        if (p.length >= 8) s++
        if (p.length >= 12) s++
        if (/[A-Z]/.test(p) && /[a-z]/.test(p)) s++
        if (/[0-9]/.test(p)) s++
        if (/[^A-Za-z0-9]/.test(p)) s++
        return Math.min(4, s)
    }

    canContinue: usernameError === "" && hostnameError === "" && passwordError === "" && confirmError === ""

    function leave() {
        Store.fullName = name.text.trim()
        Store.username = user.text
        Store.hostname = host.text
        Store.password = pass.text
        return true
    }

    Column {
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(parent.width, 620)
        spacing: 16

        Field {
            id: name
            width: parent.width
            label: "Your name"
            icon: "badge"
            text: Store.fullName
            onTextChanged: if (!page.usernameEdited) user.text = backend.suggestUsername(text)
            Component.onCompleted: input.forceActiveFocus()
        }
        Field {
            id: user
            width: parent.width
            label: "Username"
            icon: "alternate_email"
            text: Store.username
            error: (page.usernameEdited || text !== "") ? page.usernameError : ""
            input.onTextEdited: page.usernameEdited = true
        }
        Field {
            id: host
            width: parent.width
            label: "Computer name"
            icon: "computer"
            text: Store.hostname
            error: text !== "" ? page.hostnameError : ""
            input.onTextEdited: page.hostnameEdited = true
        }
        Row {
            width: parent.width
            spacing: 16
            Field {
                id: pass
                width: (parent.width - parent.spacing) / 2
                label: "Password"
                icon: "lock"
                password: true
                text: Store.password
                error: text !== "" ? page.passwordError : ""
            }
            Field {
                id: confirm
                width: (parent.width - parent.spacing) / 2
                label: "Confirm password"
                icon: "lock_reset"
                password: true
                showPassword: pass.showPassword
                text: Store.password
                error: text !== "" ? page.confirmError : ""
            }
        }

        // password strength meter
        Row {
            visible: pass.text !== ""
            spacing: 6
            Repeater {
                model: 4
                Rectangle {
                    required property int index
                    width: 56; height: 6; radius: 3
                    color: index < page.strength
                           ? (page.strength <= 1 ? Theme.error : page.strength === 2 ? "#f2c46d" : Theme.success)
                           : Theme.surfaceContainerHighest
                    Behavior on color { ColorAnimation { duration: Theme.normal } }
                }
            }
            Text {
                text: ["Weak", "Weak", "Fair", "Good", "Strong"][page.strength]
                color: Theme.surfaceVariantText
                font.family: Theme.font
                font.pixelSize: 13
                leftPadding: 6
                anchors.verticalCenter: parent.verticalCenter
            }
        }
    }
}
