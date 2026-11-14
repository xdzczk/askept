/// An open vocabulary value. Known spellings are constants; any other non-empty
/// text is preserved as written and is not a decoding failure.
public struct Vocabulary: Hashable, Sendable {
    public let rawValue: String

    public init?(_ rawValue: String) {
        guard !rawValue.isEmpty else { return nil }
        self.rawValue = rawValue
    }

    private init(trusted rawValue: String) {
        self.rawValue = rawValue
    }
}

extension Vocabulary {
    public enum Origin {
        public static let manual = Vocabulary(trusted: "manual")
        public static let imported = Vocabulary(trusted: "import")
        public static let extracted = Vocabulary(trusted: "extracted")
    }

    public enum ComponentKind {
        public static let equipment = Vocabulary(trusted: "equipment")
        public static let fixture = Vocabulary(trusted: "fixture")
        public static let finish = Vocabulary(trusted: "finish")
        public static let structure = Vocabulary(trusted: "structure")
        public static let other = Vocabulary(trusted: "other")
    }

    public enum ComponentStatus {
        public static let active = Vocabulary(trusted: "active")
        public static let retired = Vocabulary(trusted: "retired")
    }

    public enum EventKind {
        public static let installed = Vocabulary(trusted: "installed")
        public static let replaced = Vocabulary(trusted: "replaced")
        public static let removed = Vocabulary(trusted: "removed")
        public static let serviced = Vocabulary(trusted: "serviced")
        public static let repaired = Vocabulary(trusted: "repaired")
        public static let inspected = Vocabulary(trusted: "inspected")
        public static let modified = Vocabulary(trusted: "modified")
        public static let refinished = Vocabulary(trusted: "refinished")
        public static let warrantyClaim = Vocabulary(trusted: "warranty_claim")
        public static let observation = Vocabulary(trusted: "observation")
        public static let skipped = Vocabulary(trusted: "skipped")
        public static let other = Vocabulary(trusted: "other")
    }

    public enum AttachmentKind {
        public static let photo = Vocabulary(trusted: "photo")
        public static let manual = Vocabulary(trusted: "manual")
        public static let invoice = Vocabulary(trusted: "invoice")
        public static let warranty = Vocabulary(trusted: "warranty")
        public static let specification = Vocabulary(trusted: "specification")
        public static let other = Vocabulary(trusted: "other")
    }
}
