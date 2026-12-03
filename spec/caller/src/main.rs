use project_switching::classify;

fn main() {
    for value in std::env::args().skip(1) {
        println!("{}", classify(value.parse().expect("expected i64")));
    }
}
