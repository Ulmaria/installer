pragma Singleton
import QtQuick

// Everything the user has chosen so far.
QtObject {
    property string locale: "en_US.UTF-8"
    property string keyboard: "us"
    property string keyboardName: "English (US)"
    property string timezone: "UTC"
    property string disk: ""
    property string diskLabel: ""
    property string fullName: ""
    property string username: ""
    property string hostname: ""
    property string password: ""
    property bool yay: true
    property bool blackarch: false
    property bool confirmedErase: false

    // The install engine's output, shown under "Show details". Each entry: { line }
    property ListModel log: ListModel {}

    function asSettings() {
        return {
            locale: locale, keyboard: keyboard, timezone: timezone, disk: disk,
            fullName: fullName, username: username, hostname: hostname, password: password,
            yay: yay, blackarch: blackarch
        }
    }
}
