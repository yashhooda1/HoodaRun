import SwiftData
import SwiftUI

struct SettingsView: View {
    @Environment(PlanCoordinator.self) private var coordinator
    @Environment(\.modelContext) private var context
    @State private var confirmReset = false

    var body: some View {
        @Bindable var c = coordinator
        NavigationStack {
            Form {
                Section {
                    paceStepper("Easy", $c.paces.easy)
                    paceStepper("Marathon", $c.paces.marathon)
                    paceStepper("Half Marathon", $c.paces.half)
                    paceStepper("Threshold", $c.paces.tempo)
                    paceStepper("10K", $c.paces.tenK)
                    paceStepper("5K / Interval", $c.paces.interval)
                    paceStepper("Mile / Rep", $c.paces.repetition)
                } header: {
                    Text("Training Paces")
                } footer: {
                    Text("Set these from your lactate threshold on the Threshold tab, or fine-tune here. Workouts use pace zones, so changes flow into every workout. Tap Resync Watch after editing.")
                }

                Section("Connections") {
                    status("Apple Health", coordinator.healthAuthorized, "heart.fill")
                    status("Apple Watch workouts", coordinator.watchAuthorized, "applewatch")
                    status("Apple Calendar", coordinator.calendarAuthorized, "calendar")
                    Button("Request Permissions") { Task { await coordinator.requestPermissions() } }
                    Button("Resync Watch") { Task { await coordinator.resyncWatch(context) } }
                    if let msg = coordinator.lastSyncMessage {
                        Text(msg).font(.footnote).foregroundStyle(.secondary)
                    }
                }

                Section {
                    NavigationLink("Claude / MCP plans") { MCPSyncSettingsView() }
                } footer: {
                    Text("Training plans built with Claude or on yashhooda.ai sync to your Apple Watch and Apple Calendar.")
                }

                Section {
                    Button("Restore built-in workouts") { confirmReset = true }
                }
            }
            .navigationTitle("Settings")
            .confirmationDialog("Restore built-in workouts?", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("Restore") { coordinator.refreshBuiltIns(context) }
            } message: {
                Text("Your custom workouts and scheduled runs aren't affected.")
            }
        }
    }

    private func paceStepper(_ title: String, _ value: Binding<Int>) -> some View {
        Stepper("\(title): \(Fmt.pace(Double(value.wrappedValue)))", value: value, in: 150...1200, step: 5)
    }

    private func status(_ title: String, _ ok: Bool, _ icon: String) -> some View {
        HStack {
            Label(title, systemImage: icon)
            Spacer()
            Image(systemName: ok ? "checkmark.circle.fill" : "xmark.circle")
                .foregroundStyle(ok ? .green : .secondary)
        }
    }
}
