import QtQuick 2.0
import Sailfish.Silica 1.0

ApplicationWindow {
    initialPage: Component {
        Page {
            id: page
            readonly property bool ru: installer.russian
            property bool busy: false
            property string result: ""
            Connections {
                target: installer
                onDone: {
                    page.result = result
                    page.busy = false
                }
            }
            Column {
                width: parent.width
                spacing: Theme.paddingLarge
                PageHeader { title: "Waydroid" }
                Label {
                    x: Theme.horizontalPageMargin
                    width: parent.width - 2*x
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    text: apkName
                }
                Label {
                    x: Theme.horizontalPageMargin
                    width: parent.width - 2*x
                    wrapMode: Text.Wrap
                    textFormat: Text.PlainText
                    text: busy ? (page.ru ? "Установка…" : "Installing…")
                               : result || (page.ru ? "Установить APK в Android?" : "Install this APK in Android?")
                }
                BusyIndicator { anchors.horizontalCenter: parent.horizontalCenter; running: busy }
                Button {
                    anchors.horizontalCenter: parent.horizontalCenter
                    enabled: !busy
                    text: result ? (page.ru ? "Закрыть" : "Close")
                                 : (page.ru ? "Установить" : "Install")
                    onClicked: {
                        if (result) Qt.quit()
                        else {
                            busy = true
                            installer.install()
                        }
                    }
                }
            }
        }
    }
}
