const APP_TITLE: &str = "Projects & Tasks";
static EDITORS: &[EditorSpec] = &[
    EditorSpec {
        model: "Project",
        table: "projects",
        singular: "Project",
        plural: "Projects",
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
                key: "description",
                label: "Description",
                kind: FieldKind::Text,
                required: false,
                email: false,
            },
        ],
    },
    EditorSpec {
        model: "Task",
        table: "tasks",
        singular: "Task",
        plural: "Tasks",
        title: "title",
        fields: &[
            FieldSpec {
                key: "title",
                label: "Title",
                kind: FieldKind::Text,
                required: true,
                email: false,
            },
            FieldSpec {
                key: "project_id",
                label: "Project",
                kind: FieldKind::Reference("Project"),
                required: true,
                email: false,
            },
            FieldSpec {
                key: "priority",
                label: "Priority",
                kind: FieldKind::Integer,
                required: false,
                email: false,
            },
            FieldSpec {
                key: "completed",
                label: "Completed",
                kind: FieldKind::Boolean,
                required: false,
                email: false,
            },
        ],
    },
];
