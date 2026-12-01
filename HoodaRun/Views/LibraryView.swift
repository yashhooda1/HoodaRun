import SwiftData
import SwiftUI

/// The workout library, grouped by run type.
struct LibraryView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \WorkoutTemplate.createdAt) private var templates: [WorkoutTemplate]
    @State private var creating = false
    @State private var filter: RunType?
    @State private var search = ""

    private var visible: [WorkoutTemplate] {
        templates.filter { t in
            (filter == nil || t.runType == filter)
                && (search.isEmpty || t.name.localizedCaseInsensitiveContains(search))
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            chip("All", nil)
                            ForEach(RunType.allCases.filter { type in templates.contains { $0.runType == type } }) { type in
                                chip(type.label, type)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    .listRowInsets(EdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 12))
                    .listRowBackground(Color.clear)
                }
                ForEach(RunType.allCases) { type in
                    let items = visible.filter { $0.runType == type }
                    if !items.isEmpty {
                        Section(type.label) {
                            ForEach(items) { template in
                                NavigationLink {
                                    TemplateDetailView(template: template)
                                } label: {
                                    RunRow(spec: template.spec)
                                }
                            }
                            .onDelete { offsets in
                                for i in offsets { context.delete(items[i]) }
                                try? context.save()
                            }
                        }
                    }
                }
            }
            .navigationTitle("Workouts")
            .searchable(text: $search, prompt: "Search workouts")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { creating = true } label: { Image(systemName: "plus") }
                }
            }
            .sheet(isPresented: $creating) {
                NavigationStack {
                    WorkoutEditorView(spec: .blank) { spec in
                        context.insert(WorkoutTemplate(spec: spec))
                        try? context.save()
                    }
                }
            }
        }
    }

    private func chip(_ title: String, _ type: RunType?) -> some View {
        let selected = filter == type
        return Button {
            filter = type
        } label: {
            Text(title)
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(Capsule().fill(selected ? Color.secondary.opacity(0.5) : Color.clear))
                .overlay(Capsule().stroke(Color.secondary.opacity(0.6), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

struct TemplateDetailView: View {
    let template: WorkoutTemplate
    @Environment(\.modelContext) private var context
    @Environment(PlanCoordinator.self) private var coordinator
    @State private var editing = false
    @State private var scheduling = false
    @State private var date = Calendar.current.date(bySettingHour: 6, minute: 0, second: 0,
                                                    of: Date.now.addingTimeInterval(86_400)) ?? .now
    @State private var message: String?

    var body: some View {
        Form {
            Section { WorkoutStructureView(spec: template.spec) }

            Section {
                DatePicker("Date", selection: $date)
                Button("Add to Calendar", systemImage: "calendar.badge.plus") {
                    let start = date
                    Task {
                        await coordinator.schedule(template.spec, on: start, context: context)
                        message = "Scheduled for \(start.formatted(date: .abbreviated, time: .shortened))."
                    }
                }
            } header: {
                Text("Schedule")
            } footer: {
                if let message { Text(message) }
            }

            Section {
                Button("Edit", systemImage: "pencil") { editing = true }
                Button("Duplicate", systemImage: "plus.square.on.square") {
                    var copy = template.spec
                    copy.name += " (copy)"
                    context.insert(WorkoutTemplate(spec: copy))
                    try? context.save()
                }
            }
        }
        .navigationTitle(template.name)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $editing) {
            NavigationStack {
                WorkoutEditorView(spec: template.spec) { updated in
                    template.spec = updated
                    try? context.save()
                }
            }
        }
    }
}
