/// The one subject of an event or a maintenance rule.
///
/// `property` means the whole property. The other cases name one entity.
public enum SubjectRef: Hashable, Sendable {
    case property
    case component(EntityID)
    case system(EntityID)
    case space(EntityID)
}
