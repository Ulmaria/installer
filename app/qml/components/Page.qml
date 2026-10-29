import QtQuick

// Base for every installer step.
Item {
    property string title
    property string subtitle
    property string icon
    property bool canContinue: true
    property string nextLabel: "Next"
    property string nextIcon: "arrow_forward"
    property string nextKind: "filled"
    property bool showNavigation: true
    property bool canGoBack: true

    // Called by the window when Next is pressed; return false to stay on this page.
    function leave() { return true }
}
