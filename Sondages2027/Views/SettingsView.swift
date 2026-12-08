import SwiftUI

/// App settings: alerts for new polls and light or dark mode. Pushed from the home page's toolbar.
struct SettingsView: View {
    @AppStorage(NewPollNotifier.enabledKey) private var notifyNewPolls = false
    @AppStorage(Appearance.storageKey) private var appearance = Appearance.system
    @State private var showingNotificationsDenied = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        CardPage(title: "Réglages") {
            Card(title: "Alertes") {
                RowStack(endsCard: true) {
                    Toggle("M'alerter des nouveaux sondages", isOn: notificationsBinding)
                }
            }

            Card(title: "Apparence") {
                Picker("Apparence", selection: $appearance) {
                    ForEach(Appearance.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
        }
        .alert("Notifications désactivées", isPresented: $showingNotificationsDenied) {
            Button("Réglages") {
                if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
            }
            Button("OK", role: .cancel) {}
        } message: {
            Text("Autorisez les notifications de France 27 dans Réglages pour être prévenu des nouveaux sondages.")
        }
    }

    /// Turning alerts on asks for permission first; the switch stays off if it's refused.
    private var notificationsBinding: Binding<Bool> {
        Binding {
            notifyNewPolls
        } set: { isOn in
            Task { await setNotifications(isOn) }
        }
    }

    private func setNotifications(_ isOn: Bool) async {
        if !isOn {
            notifyNewPolls = false
        } else if await NewPollNotifier.requestPermission() {
            notifyNewPolls = true
            BackgroundRefresh.schedule()
        } else {
            showingNotificationsDenied = true
        }
    }
}
