import QtQuick
import "../components"

Page {
    title: "Extras"
    subtitle: "Optional components. You can add them later too."
    icon: "widgets"
    // Suggest fast mode on a PC with little memory; the choice stays the user's.
    Component.onCompleted: if (!Store.fastModeSuggested) {
        Store.fastModeSuggested = true
        Store.fastMode = backend.lowPower
        Store.legacyAgents = backend.oldCpu
    }

    Column {
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(parent.width, 720)
        spacing: 14

        ToggleCard {
            width: parent.width
            icon: "dashboard"
            title: "Hyprland with end4-pC"
            description: "The " + backend.branding.name + " desktop: Hyprland with the end4-pC shell (bar, launcher, widgets, settings)."
            checked: true
            locked: true
        }
        ToggleCard {
            width: parent.width
            icon: "speed"
            title: "Fast mode"
            description: "For older or slower PCs: no animations, blur or shadows, and memory is not wiped a second time when freed (slightly less private)."
            checked: Store.fastMode
            onToggled: (on) => Store.fastMode = on
        }
        ToggleCard {
            width: parent.width
            visible: backend.oldCpu
            icon: "smart_toy"
            title: "AI coding agents for this processor"
            description: "opencode, Cline and Bun, rebuilt to run on older processors like this one, where the official versions stop with \"Illegal instruction\"."
            checked: Store.legacyAgents
            onToggled: (on) => Store.legacyAgents = on
        }
        ToggleCard {
            width: parent.width
            icon: "package_2"
            title: "yay AUR helper"
            description: "Install community packages from the Arch User Repository with yay -S."
            checked: Store.yay
            onToggled: (on) => Store.yay = on
        }
        ToggleCard {
            width: parent.width
            icon: "security"
            title: "BlackArch repository"
            description: "Adds about 2,800 security and penetration-testing tools you can install with pacman. Tools are only installed when you ask for them."
            checked: Store.blackarch && available
            available: backend.arch === "x86_64"
            unavailableReason: "BlackArch is only available on x86_64 PCs."
            onToggled: (on) => Store.blackarch = on
        }
    }
}
