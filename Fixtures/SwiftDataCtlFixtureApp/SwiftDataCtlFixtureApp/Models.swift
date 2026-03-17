import Foundation
import SwiftData

@Model
final class FixtureUser {
    @Attribute(.unique) var id: UUID
    var name: String
    var email: String
    var createdAt: Date

    @Relationship(deleteRule: .cascade, inverse: \FixtureTask.owner)
    var tasks: [FixtureTask]

    init(id: UUID, name: String, email: String, createdAt: Date, tasks: [FixtureTask] = []) {
        self.id = id
        self.name = name
        self.email = email
        self.createdAt = createdAt
        self.tasks = tasks
    }
}

@Model
final class FixtureTask {
    @Attribute(.unique) var id: UUID
    var title: String
    var isDone: Bool
    var priority: Int
    var createdAt: Date
    var dueAt: Date?

    var owner: FixtureUser?

    init(
        id: UUID,
        title: String,
        isDone: Bool,
        priority: Int,
        createdAt: Date,
        dueAt: Date? = nil,
        owner: FixtureUser? = nil
    ) {
        self.id = id
        self.title = title
        self.isDone = isDone
        self.priority = priority
        self.createdAt = createdAt
        self.dueAt = dueAt
        self.owner = owner
    }
}
