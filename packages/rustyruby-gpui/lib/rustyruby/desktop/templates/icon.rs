use gpui_kit::assets::{icon_assets, IconName};
use gpui_kit::component::Icon;

icon_assets!(EditorIcons, [FileCode, FolderOpen]);

fn catalog_icon(name: &str) -> IconName {
    match name {
        "file_code" => IconName::FileCode,
        "folder_open" => IconName::FolderOpen,
        _ => unreachable!("compiler-checked icon name"),
    }
}

pub fn build(name: &str) -> Icon {
    let icon = catalog_icon(name);
    let bytes = EditorIcons
        .load(icon.path().as_ref())
        .expect("embedded icon source")
        .expect("selected icon is embedded");
    Icon::new(icon).data(bytes.as_ref())
}
