const APP_TITLE: &str = "Contacts";
static EDITORS: &[EditorSpec] = &[EditorSpec {
    model: "Contact",
    table: "contacts",
    singular: "Contact",
    plural: "Contacts",
    title: "name",
    fields: &[
        FieldSpec {
            key: "name",
            label: "Name",
            kind: FieldKind::Text,
            required: true,
            email: false,
        },
        FieldSpec {
            key: "email",
            label: "Email",
            kind: FieldKind::Text,
            required: false,
            email: true,
        },
        FieldSpec {
            key: "notifications",
            label: "Receive notifications",
            kind: FieldKind::Boolean,
            required: false,
            email: false,
        },
    ],
}];
