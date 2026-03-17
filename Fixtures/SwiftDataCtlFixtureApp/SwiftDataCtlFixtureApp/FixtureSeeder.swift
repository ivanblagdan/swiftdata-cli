import Foundation
import SwiftData

enum FixtureSeeder {
    static func seedIfNeeded(into container: ModelContainer) throws {
        let context = ModelContext(container)

        let userCount = try context.fetchCount(FetchDescriptor<FixtureUser>())
        if userCount > 0 {
            return
        }

        let baseTime = Date(timeIntervalSince1970: 1_735_689_600) // 2025-01-01 00:00:00 UTC

        let alice = FixtureUser(
            id: UUID(uuidString: "11111111-1111-1111-1111-111111111111")!,
            name: "Alice",
            email: "alice@example.com",
            createdAt: baseTime
        )

        let bob = FixtureUser(
            id: UUID(uuidString: "22222222-2222-2222-2222-222222222222")!,
            name: "Bob",
            email: "bob@example.com",
            createdAt: baseTime.addingTimeInterval(60)
        )

        let clara = FixtureUser(
            id: UUID(uuidString: "33333333-3333-3333-3333-333333333333")!,
            name: "Clara",
            email: "clara@example.com",
            createdAt: baseTime.addingTimeInterval(120)
        )

        let tasks: [FixtureTask] = [
            FixtureTask(
                id: UUID(uuidString: "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa")!,
                title: "Draft release notes",
                isDone: false,
                priority: 3,
                createdAt: baseTime.addingTimeInterval(300),
                dueAt: baseTime.addingTimeInterval(3_600),
                owner: alice
            ),
            FixtureTask(
                id: UUID(uuidString: "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb")!,
                title: "Triage bug reports",
                isDone: true,
                priority: 2,
                createdAt: baseTime.addingTimeInterval(600),
                dueAt: nil,
                owner: alice
            ),
            FixtureTask(
                id: UUID(uuidString: "cccccccc-cccc-cccc-cccc-cccccccccccc")!,
                title: "Prepare demo build",
                isDone: false,
                priority: 1,
                createdAt: baseTime.addingTimeInterval(900),
                dueAt: baseTime.addingTimeInterval(7_200),
                owner: bob
            ),
            FixtureTask(
                id: UUID(uuidString: "dddddddd-dddd-dddd-dddd-dddddddddddd")!,
                title: "Write onboarding doc",
                isDone: false,
                priority: 4,
                createdAt: baseTime.addingTimeInterval(1_200),
                dueAt: nil,
                owner: clara
            )
        ]

        [alice, bob, clara].forEach(context.insert)
        tasks.forEach(context.insert)

        try context.save()
    }
}
