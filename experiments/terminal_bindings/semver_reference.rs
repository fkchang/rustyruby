fn main() {
    for text in std::env::args().skip(1) {
        match semver::Version::parse(&text) {
            Ok(version) => println!("{}", version.major),
            Err(_) => eprintln!("invalid version: {}", text),
        }
    }
}
