import SwiftUI
import SwiftData

@main
struct DailyTraceApp: App {
    private let modelContainer: ModelContainer
    @State private var viewModel: MainViewModel

    init() {
        let schema = Schema([
            TrackPointEntity.self,
            StayPointEntity.self,
            SavedPlaceEntity.self,
            DailyStepEntity.self
        ])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
        let container: ModelContainer
        do {
            container = try ModelContainer(for: schema, configurations: [config])
        } catch {
            let fallback = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
            container = try! ModelContainer(for: schema, configurations: [fallback])
        }

        self.modelContainer = container
        let vm = MainActor.assumeIsolated {
            let repository = TraceRepository(modelContext: container.mainContext)
            return MainViewModel(repository: repository, preferences: AppPreferences())
        }
        _viewModel = State(initialValue: vm)
    }

    var body: some Scene {
        WindowGroup {
            RootView(viewModel: viewModel)
        }
        .modelContainer(modelContainer)
    }
}
