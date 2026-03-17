import SwiftUI
import SwiftData

struct ContentView: View {
    @EnvironmentObject private var state: FixtureAppState

    @Query(sort: [SortDescriptor(\FixtureUser.name, order: .forward)])
    private var users: [FixtureUser]

    @Query(sort: [SortDescriptor(\FixtureTask.createdAt, order: .forward)])
    private var tasks: [FixtureTask]

    var body: some View {
        NavigationStack {
            List {
                Section("Host") {
                    keyValue("Service", state.serviceName)
                    keyValue("Token", state.token)
                    keyValue("Status", state.hostStatus)
                    keyValue("SQLite", state.store.sqliteURL.lastPathComponent)

                    if let lastError = state.lastError {
                        keyValue("Error", lastError)
                            .foregroundStyle(.red)
                    }
                }

                Section("Users (\(users.count))") {
                    ForEach(users) { user in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(user.name)
                                .font(.headline)
                            Text(user.email)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text("tasks: \(user.tasks.count)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Section("Tasks (\(tasks.count))") {
                    ForEach(tasks) { task in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(task.title)
                            Text("owner: \(task.owner?.name ?? "none") • priority: \(task.priority) • done: \(task.isDone)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("SwiftDataCtl Fixture")
        }
    }

    @ViewBuilder
    private func keyValue(_ key: String, _ value: String) -> some View {
        HStack {
            Text(key)
            Spacer()
            Text(value)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing)
        }
    }
}
