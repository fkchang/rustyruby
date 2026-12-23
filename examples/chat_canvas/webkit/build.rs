use std::path::Path;

fn main() {
    println!("cargo:rerun-if-changed=canvas.m");
    println!("cargo:rerun-if-changed=terminal.m");
    println!("cargo:rerun-if-changed=smoke.inc");
    println!("cargo:rustc-link-lib=framework=WebKit");
    let mut build = cc::Build::new();
    build.file("canvas.m").flag("-fobjc-arc");
    // fetch_ghostty.rb puts the pinned library here before each build.
    let ghostty = Path::new(env!("CARGO_MANIFEST_DIR")).join("../.build/ghostty-vt");
    assert!(ghostty.join("libghostty-vt.a").exists(), "missing libghostty-vt: run bin/redleader build");
    println!("cargo:rerun-if-changed={}", ghostty.display());
    println!("cargo:rustc-link-search=native={}", ghostty.display());
    println!("cargo:rustc-link-lib=static=ghostty-vt");
    println!("cargo:rustc-link-lib=framework=CoreText");
    println!("cargo:rustc-link-lib=framework=ImageIO");
    // Drawing runs for every changed row, so optimize it in debug builds too.
    build.file("terminal.m").include(ghostty.join("include")).opt_level(2);
    build.compile("canvas");
}
