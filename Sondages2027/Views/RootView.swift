import SwiftUI

enum Route: Hashable {
    case polls
    case candidate(Candidate.ID)
    case settings
}

/// Root of the app, built for iPhone Duo.
///
/// The home page is the main content at every size. It picks its layout from the width it is
/// given (see `HomeView`): a single column on the folded outer display, a wider dashboard on the
/// unfolded inner display. Candidates, the poll list and poll details are pushed full screen.
///
/// Per Apple's iPhone Duo guidance, nothing here checks the device model, idiom, orientation or
/// `UIScreen.main`. Layout decisions use the space a view is given.
struct RootView: View {
    @Environment(PollStore.self) private var store

    var body: some View {
        NavigationStack {
            HomeView()
                .navigationDestination(for: Route.self) { route in
                    switch route {
                    case .polls:
                        PollListView()
                    case .settings:
                        SettingsView()
                    case .candidate(let id):
                        if let candidate = store.candidate(withID: id) {
                            CandidateDetailView(candidate: candidate)
                        } else {
                            ContentUnavailableView("Candidat introuvable", systemImage: "person.crop.circle.badge.questionmark")
                        }
                    }
                }
                .navigationDestination(for: Poll.self) { PollDetailView(poll: $0) }
        }
    }
}

#Preview {
    RootView()
        .environment(PollStore())
}
