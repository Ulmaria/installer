import QtQuick
import "../components"

Page {
    title: "Time zone"
    subtitle: "Pick the city closest to you, so the clock is right."
    icon: "schedule"

    Component.onCompleted: if (Store.timezone === "UTC") Store.timezone = backend.defaultTimezone

    SearchList {
        anchors.fill: parent
        placeholder: "Search cities or regions"
        icon: "travel_explore"
        items: backend.timezones.map(z => {
            const parts = z.split("/")
            return { key: z, title: parts[parts.length - 1].replace(/_/g, " "),
                     subtitle: parts.slice(0, -1).join(" / ").replace(/_/g, " ") }
        })
        currentKey: Store.timezone
        onPicked: (key) => Store.timezone = key
    }
}
