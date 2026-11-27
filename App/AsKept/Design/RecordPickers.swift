import AsKeptCore
import SwiftUI

struct SubjectPicker: View {
    let property: PropertyScreenModel
    @Binding var subject: SubjectRef

    var body: some View {
        Picker("Subject", selection: $subject) {
            Text(property.subjectTitle(.property)).tag(SubjectRef.property)
            Section("Spaces") {
                ForEach(property.spaces) { Text($0.name).tag(SubjectRef.space($0.id)) }
            }
            Section("Systems") {
                ForEach(property.systems) { Text($0.name).tag(SubjectRef.system($0.id)) }
            }
            Section("Components") {
                ForEach(property.components) { Text($0.name).tag(SubjectRef.component($0.id)) }
            }
        }
    }
}

struct ContactPicker: View {
    let property: PropertyScreenModel
    @Binding var selection: EntityID?

    var body: some View {
        Picker("Contact", selection: $selection) {
            Text("No contact").tag(EntityID?.none)
            ForEach(property.contacts) { Text($0.name).tag(Optional($0.id)) }
        }
    }
}

struct OpenVocabularyPicker: View {
    let title: LocalizedStringKey
    @Binding var value: String
    let choices: [String]
    let label: (String) -> String
    @State private var custom: Bool

    init(_ title: LocalizedStringKey, value: Binding<String>, choices: [String], label: @escaping (String) -> String) {
        self.title = title
        _value = value
        self.choices = choices
        self.label = label
        _custom = State(initialValue: !choices.contains(value.wrappedValue))
    }

    var body: some View {
        Picker(title, selection: selection) {
            ForEach(choices, id: \.self) { Text(label($0)).tag(Optional($0)) }
            Text("Custom").tag(String?.none)
        }
        if custom {
            TextField("Custom kind", text: $value)
        }
    }

    private var selection: Binding<String?> {
        Binding(
            get: { custom ? nil : value },
            set: { next in
                custom = next == nil
                value = next ?? ""
            }
        )
    }
}
