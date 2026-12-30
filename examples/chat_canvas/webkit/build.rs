fn main() {
    println!("cargo:rerun-if-changed=canvas.m");
    println!("cargo:rerun-if-changed=smoke.inc");
    println!("cargo:rerun-if-changed=keyboard.inc");
    println!("cargo:rustc-link-lib=framework=WebKit");
    println!("cargo:rerun-if-changed=browser.inc");
    println!("cargo:rerun-if-changed=inspect.js");
    let out = std::path::PathBuf::from(std::env::var_os("OUT_DIR").unwrap());
    let bytes = std::fs::read("inspect.js").unwrap().iter().map(u8::to_string).collect::<Vec<_>>().join(",");
    std::fs::write(out.join("inspection.h"),format!("static const unsigned char inspectionJS[] = {{{bytes},0}};")).unwrap();
    cc::Build::new().include(out)
        .file("canvas.m")
        .flag("-fobjc-arc")
        .compile("canvas");
}
