import SwiftUI
import SwiftData
import UIKit

@MainActor
final class DailyTraceAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        true
    }

    func applicationDidReceiveMemoryWarning(_ application: UIApplication) {
        EditorialBaseTileOverlay.clearMemoryCache()
        QuadRetinaLabelTileOverlay.clearMemoryCache()
    }

    func applicationDidEnterBackground(_ application: UIApplication) {
        EditorialBaseTileOverlay.clearMemoryCache()
        QuadRetinaLabelTileOverlay.clearMemoryCache()
    }
}

@main
struct DailyTraceApp: App {
    @UIApplicationDelegateAdaptor(DailyTraceAppDelegate.self) private var appDelegate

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
