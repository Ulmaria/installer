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
    // Not derived from your name: networks you join could otherwise see it.
    property string hostname: "ulmaria"
    property string password: ""
    property bool encrypt: true
    property bool fastMode: false
    property bool fastModeSuggested: false   // set once, when the Extras page first opens
    property bool yay: true
    property bool legacyAgents: false
    property bool blackarch: false
    property bool confirmedErase: false

    // The install engine's output, shown under "Show details". Each entry: { line }
    property ListModel log: ListModel {}

    function asSettings() {
        return {
            locale: locale, keyboard: keyboard, timezone: timezone, disk: disk,
            fullName: fullName, username: username, hostname: hostname, password: password,
            encrypt: encrypt, fastMode: fastMode, legacyAgents: legacyAgents, yay: yay, blackarch: blackarch
        }
    }
}
