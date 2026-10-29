import QtQuick
import "../components"

Page {
    title: "Language and keyboard"
    subtitle: "Choose the system language and your keyboard layout."
    icon: "translate"

    Row {
        anchors.fill: parent
        spacing: 24

        Column {
            width: (parent.width - parent.spacing) / 2
            height: parent.height
            spacing: 12
            Text {
                id: langTitle
                text: "Language"
                color: Theme.surfaceText
                font.family: Theme.font
                font.pixelSize: 18
                font.weight: Font.Medium
            }
            SearchList {
                width: parent.width
                height: parent.height - langTitle.height - parent.spacing
                placeholder: "Search languages"
                icon: "language"
                items: backend.locales.map(l => ({ key: l, title: l.replace(".UTF-8", "") }))
                currentKey: Store.locale
                onPicked: (key) => Store.locale = key
            }
        }

        Column {
            width: (parent.width - parent.spacing) / 2
            height: parent.height
            spacing: 12
            Text {
                id: kbTitle
                text: "Keyboard layout"
                color: Theme.surfaceText
                font.family: Theme.font
                font.pixelSize: 18
                font.weight: Font.Medium
            }
            SearchList {
                width: parent.width
                height: parent.height - kbTitle.height - tryIt.height - 2 * parent.spacing
                placeholder: "Search layouts"
                icon: "keyboard"
                items: backend.keyboardLayouts.map(k => ({ key: k.code, title: k.name, subtitle: k.code }))
                currentKey: Store.keyboard
                onPicked: (key, title) => {
                    Store.keyboard = key
                    Store.keyboardName = title
                    backend.previewKeyboard(key)
                }
            }
            Field {
                id: tryIt
                width: parent.width
                label: "Type here to test your keyboard"
                icon: "edit"
            }
        }
    }
}
