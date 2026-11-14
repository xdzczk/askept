import AsKeptCore

/// Hands out identifiers. The generator is injected so tests stay deterministic.
@MainActor
final class IdentifierSource {
    private var generator: any IDGenerator

    init(_ generator: any IDGenerator) {
        self.generator = generator
    }

    func next() -> EntityID {
        generator.next()
    }

    func take(_ count: Int) -> [EntityID] {
        (0..<count).map { _ in next() }
    }
}
