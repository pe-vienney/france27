import SwiftUI

/// App settings (alerts for new polls, light or dark mode) and where the data comes from.
/// Pushed from the home page's toolbar.
struct SettingsView: View {
    @Environment(PollStore.self) private var store
    @AppStorage(NewPollNotifier.enabledKey) private var notifyNewPolls = false
    @AppStorage(Appearance.storageKey) private var appearance = Appearance.system
    @State private var showingNotificationsDenied = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        CardPage(title: "Réglages") {
            Card(title: "Alertes") {
                RowStack(endsCard: true) {
                    Toggle("Nouveaux sondages", isOn: notificationsBinding)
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

            Card(title: "Données") {
                RowStack {
                    if let source = store.dataset.source {
                        if let url = source.trustedURL {
                            Link(destination: url) {
                                HStack {
                                    DetailRow("Source", value: source.name)
                                    Image(systemName: "arrow.up.right")
                                        .font(.footnote.weight(.semibold))
                                        .foregroundStyle(.tertiary)
                                }
                            }
                            .foregroundStyle(.primary)
                        } else {
                            DetailRow("Source", value: source.name)
                        }
                        if let license = source.license {
                            DetailRow("Licence", value: license)
                        }
                    }
                    DetailRow("Mise à jour", value: store.dataset.updatedAt.shortDayMonthYearText)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("Moyenne pondérée des sondages des 28 derniers jours (candidats testés dans au moins 3 sondages). Variation sur 30 jours.")
                    Text("Chaque sondage renvoie à sa notice officielle déposée auprès de la Commission des sondages.")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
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
