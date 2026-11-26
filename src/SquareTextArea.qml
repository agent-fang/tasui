import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material

TextArea {
    id: control
    Material.roundedScale: Material.NotRounded
    font.pixelSize: theme.fontSizeBody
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
