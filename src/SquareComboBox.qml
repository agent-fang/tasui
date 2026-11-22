import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material

ComboBox {
    id: control
    implicitWidth: 140
    implicitHeight: 36
    font.pixelSize: 14

    background: Rectangle {
        radius: 0
        color: theme.surface
        border.width: 1
        border.color: theme.border
        opacity: control.enabled ? 1.0 : 0.45
    }
}
