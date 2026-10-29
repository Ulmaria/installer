import QtQuick

// A searchable single-choice list. items: array of {key, title, subtitle?}
Item {
    id: root
    property var items: []
    property string currentKey
    property string placeholder: "Search"
    property string icon: "search"
    signal picked(string key, string title)

    readonly property var filtered: {
        const q = search.text.trim().toLowerCase()
        if (q === "") return items
        return items.filter(i => i.title.toLowerCase().indexOf(q) >= 0
                              || (i.subtitle || "").toLowerCase().indexOf(q) >= 0
                              || i.key.toLowerCase().indexOf(q) >= 0)
    }

    function scrollToCurrent() {
        for (let i = 0; i < filtered.length; i++)
            if (filtered[i].key === currentKey) { list.positionViewAtIndex(i, ListView.Center); return }
    }
    Component.onCompleted: Qt.callLater(scrollToCurrent)

    Field {
        id: search
        width: parent.width
        label: root.placeholder
        icon: root.icon
    }

    Rectangle {
        anchors.top: search.bottom
        anchors.topMargin: 12
        anchors.bottom: parent.bottom
        width: parent.width
        radius: Theme.radiusLarge
        color: Theme.surfaceContainerLow
        clip: true

        ListView {
            id: list
            anchors.fill: parent
            anchors.margins: 8
            model: root.filtered
            spacing: 2
            boundsBehavior: Flickable.StopAtBounds
            reuseItems: true

            delegate: Rectangle {
                id: row
                required property var modelData
                readonly property bool selected: modelData.key === root.currentKey
                width: ListView.view.width
                height: 52
                radius: Theme.radiusMedium
                color: selected ? Theme.secondaryContainer
                     : hover.containsMouse ? Theme.surfaceContainerHigh : "transparent"
                Behavior on color { ColorAnimation { duration: Theme.fast } }

                Text {
                    anchors.left: parent.left
                    anchors.leftMargin: 18
                    anchors.right: check.left
                    anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    elide: Text.ElideRight
                    textFormat: Text.StyledText
                    text: row.modelData.title + (row.modelData.subtitle
                          ? "  <font color='" + Theme.outline + "'>" + row.modelData.subtitle + "</font>" : "")
                    color: row.selected ? Theme.secondaryContainerText : Theme.surfaceText
                    font.family: Theme.font
                    font.pixelSize: 15
                    font.weight: row.selected ? Font.Medium : Font.Normal
                }
                Icon {
                    id: check
                    name: "check_circle"
                    fill: 1
                    color: Theme.primary
                    size: 22
                    opacity: row.selected ? 1 : 0
                    scale: row.selected ? 1 : 0.5
                    Behavior on opacity { NumberAnimation { duration: Theme.fast } }
                    Behavior on scale { NumberAnimation { duration: Theme.normal; easing.type: Easing.OutBack } }
                    anchors.right: parent.right
                    anchors.rightMargin: 16
                    anchors.verticalCenter: parent.verticalCenter
                }
                MouseArea {
                    id: hover
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.picked(row.modelData.key, row.modelData.title)
                }
            }

            Text {
                visible: list.count === 0
                anchors.centerIn: parent
                text: "Nothing matches “" + search.text + "”"
                color: Theme.surfaceVariantText
                font.family: Theme.font
                font.pixelSize: 15
            }
        }
    }
}
