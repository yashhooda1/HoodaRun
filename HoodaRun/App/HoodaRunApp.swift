import SwiftData
import SwiftUI

@main
struct HoodaRunApp: App {
    @State private var coordinator = PlanCoordinator()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(coordinator)
                .preferredColorScheme(.dark)
        }
        .modelContainer(for: [WorkoutTemplate.self, ScheduledRun.self, ThresholdEstimate.self])
    }
}

struct RootView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Environment(PlanCoordinator.self) private var coordinator

    var body: some View {
        TabView {
            CalendarView()
                .tabItem { Label("Calendar", systemImage: "calendar") }
            LibraryView()
                .tabItem { Label("Workouts", systemImage: "list.bullet.rectangle") }
            HistoryView()
                .tabItem { Label("Activities", systemImage: "figure.run") }
            ThresholdView()
                .tabItem { Label("Threshold", systemImage: "bolt.heart") }
            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape") }
        }
        .task { await coordinator.bootstrap(context) }
        .task { _ = try? await MCPPlanSync.shared.sync() }
        .onChange(of: scenePhase) { _, phase in
            // Pick up runs finished on the watch while the app was in the background.
            if phase == .active {
                Task { await coordinator.refresh(context) }
                // Pull plans from the MCP feed / yashhooda.ai builder. Quiet when nothing is set up.
                Task { _ = try? await MCPPlanSync.shared.sync() }
            }
        }
    }
}
