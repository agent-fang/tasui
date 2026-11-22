import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material

Button {
    id: control

    horizontalPadding: 14
    verticalPadding: 8

    background: Rectangle {
        radius: 0
        color: control.highlighted
               ? theme.accent
               : (control.down ? Qt.alpha(Material.foreground, 0.20)
                               : Qt.alpha(Material.foreground, 0.07))
        border.width: 1
        border.color: control.highlighted ? theme.accent
                                          : Qt.alpha(Material.foreground, 0.25)
        opacity: control.enabled ? 1.0 : 0.45
    }

    contentItem: Text {
        text: control.text
        font: control.font
        color: control.highlighted ? theme.background : Material.foreground
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
        opacity: control.enabled ? 1.0 : 0.6
    }
}
