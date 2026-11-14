import AsKeptCore
import AsKeptFixtures
import AsKeptStore
import Observation

@MainActor
@Observable
final class LibraryScreenModel {
    private let environment: AppEnvironment
    private(set) var records: [RecordSummary] = []
    var selectedID: EntityID?
    private(set) var errorMessage: String?

    init(environment: AppEnvironment) {
        self.environment = environment
    }

    func reload() async {
        let library = environment.library
        do {
            let loaded = try await Task.detached { try library.records() }.value
            records = loaded.sorted { lhs, rhs in
                if lhs.updatedAt != rhs.updatedAt { return lhs.updatedAt > rhs.updatedAt }
                return lhs.id < rhs.id
            }
            if let selectedID, records.contains(where: { $0.id == selectedID }) {
                return
            }
            selectedID = records.first { $0.needsNewerApp == false }?.id
        } catch {
            errorMessage = Phrasing.message(for: error)
        }
    }

    func create(_ draft: PropertyDraft) async throws -> EntityID {
        let property = try draft.make(id: environment.identifiers.next(), now: environment.clock.now())
        let library = environment.library
        do {
            _ = try await Task.detached { try library.create(property) }.value
            await reload()
            selectedID = property.id
            errorMessage = nil
            return property.id
        } catch {
            errorMessage = Phrasing.message(for: error)
            throw error
        }
    }

    func loadSample() async throws -> EntityID {
        let snapshot = DemoProperty.make()
        let library = environment.library
        do {
            _ = try await Task.detached {
                if (try library.records()).contains(where: { $0.id == snapshot.property.id }) {
                    return
                }
                let store = try library.create(snapshot.property)
                try store.importSnapshot(snapshot)
            }.value
            await reload()
            selectedID = snapshot.property.id
            errorMessage = nil
            return snapshot.property.id
        } catch {
            errorMessage = Phrasing.message(for: error)
            throw error
        }
    }

    func delete(_ id: EntityID) async throws {
        let library = environment.library
        do {
            try await Task.detached { try library.delete(id) }.value
            if selectedID == id { selectedID = nil }
            await reload()
        } catch {
            errorMessage = Phrasing.message(for: error)
            throw error
        }
    }

    func openSelected() async throws -> RecordStore? {
        guard let selectedID else { return nil }
        guard records.first(where: { $0.id == selectedID })?.needsNewerApp != true else {
            return nil
        }
        let library = environment.library
        return try await Task.detached { try library.open(selectedID) }.value
    }

    var selectedNeedsNewerApp: Bool {
        guard let selectedID else { return false }
        return records.first { $0.id == selectedID }?.needsNewerApp == true
    }
}
