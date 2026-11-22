import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material

ComboBox {
    id: control
    implicitWidth: 140

    background: Rectangle {
        radius: 0
        color: Qt.alpha(Material.foreground, 0.07)
        border.width: 1
        border.color: Qt.alpha(Material.foreground, 0.25)
        opacity: control.enabled ? 1.0 : 0.45
    }
}
