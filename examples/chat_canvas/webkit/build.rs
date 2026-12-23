fn main() {
    println!("cargo:rerun-if-changed=canvas.m");
    println!("cargo:rerun-if-changed=smoke.inc");
    println!("cargo:rustc-link-lib=framework=WebKit");
    cc::Build::new()
        .file("canvas.m")
        .flag("-fobjc-arc")
        .compile("canvas");
}
