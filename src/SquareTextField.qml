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
        border.width: 0
        color: control.activeFocus ? theme.selection : theme.surface
        opacity: control.enabled ? 1.0 : 0.45
    }
}
