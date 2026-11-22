import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material

TextField {
    id: control

    implicitHeight: theme.controlHeight
    leftPadding: 10
    rightPadding: 10
    topPadding: 0
    bottomPadding: 0
    font.pixelSize: theme.fontSizeBody
    verticalAlignment: TextInput.AlignVCenter
    color: Material.foreground
    selectionColor: theme.accent
    selectedTextColor: theme.background

    background: Rectangle {
        radius: 0
        color: theme.surface
        border.width: 1
        border.color: control.activeFocus ? theme.accent : theme.border
        opacity: control.enabled ? 1.0 : 0.45
    }
}
