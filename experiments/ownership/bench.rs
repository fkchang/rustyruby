use std::{collections::HashMap, hint::black_box as input, time::Instant};

// Keep the emitted ordered table and borrow guard. Only the result's
// lifetime changes. No user code runs while the guard is held.
fn borrowed(table: &R2rHash<i64, String>, key: i64) -> bool {
    let data = table.0.borrow();
    data.indices
        .get(&key)
        .is_some_and(|&i| !data.entries[i].as_ref().unwrap().1.is_empty())
}

// Keep the ordered representation and two probes, remove shared ownership.
fn local(n: i64) -> i64 {
    let mut data = R2rHashData {
        entries: vec![],
        indices: HashMap::new(),
        default: None,
        iterators: 0,
    };
    data.indices.insert(0, 0);
    data.entries.push(Some((0, 0_i64)));
    for i in 0..n {
        let k = r2r_integer_modulo(i, 16, "");
        let old = data
            .indices
            .get(&k)
            .map_or(0, |&j| data.entries[j].unwrap().1);
        let value = old.checked_add(1).unwrap();
        if let Some(&j) = data.indices.get(&k) {
            data.entries[j].as_mut().unwrap().1 = value;
        } else {
            assert_eq!(data.iterators, 0);
            data.indices.insert(k, data.entries.len());
            data.entries.push(Some((k, value)));
        }
    }
    data.indices
        .get(&0)
        .map_or(0, |&j| data.entries[j].unwrap().1)
}

fn histogram(n: i64) -> i64 {
    let mut counts = HashMap::from([(0, 0_i64)]);
    for i in 0..n {
        let slot = counts.entry(i % 16).or_default();
        *slot = slot.checked_add(1).unwrap();
    }
    counts[&0]
}

fn sum(values: &[i64]) -> i64 {
    values
        .iter()
        .copied()
        .try_fold(0_i64, i64::checked_add)
        .unwrap()
}

fn measure<T: Eq + std::fmt::Debug>(name: &str, reps: usize, cases: &[(&str, &dyn Fn() -> T)]) {
    let expected = cases[0].1();
    for (_, f) in cases {
        assert_eq!(f(), expected);
    }
    for round in 0..=12 {
        for offset in 0..cases.len() {
            let (variant, f) = cases[(round + offset) % cases.len()];
            let start = Instant::now();
            for _ in 0..reps {
                input(f());
            }
            let ns = start.elapsed().as_nanos() as f64 / reps as f64;
            if round > 0 {
                println!("{name},{variant},{round},{ns:.4}");
            }
        }
    }
}

fn main() {
    println!("kernel,variant,round,ns_per_call");
    measure(
        "add",
        5_000_000,
        &[
            ("generated", &|| rule_add(input(3), input(4))),
            ("rust", &|| input(3_i64).checked_add(input(4)).unwrap()),
        ],
    );
    let values: Vec<i64> = (0..1024).collect();
    measure(
        "sum",
        20_000,
        &[
            ("generated", &|| rule_total(input(&values))),
            ("rust", &|| sum(input(&values))),
        ],
    );
    measure(
        "prefix",
        3_000_000,
        &[
            ("generated", &|| rule_matches(input("logger"))),
            ("rust", &|| input("logger").starts_with("log")),
        ],
    );
    for size in [16, 4096] {
        let table = R2rHash::new(None);
        table.set(1, "a".repeat(size));
        table.set(2, String::new());
        let map = HashMap::from([(1, "a".repeat(size)), (2, String::new())]);
        let native = |m: &HashMap<i64, String>, k: i64| m.get(&k).is_some_and(|s| !s.is_empty());
        for k in [0, 1, 2] {
            assert_eq!(rule_present(&table, k), native(&map, k));
            assert_eq!(borrowed(&table, k), native(&map, k));
        }
        measure(
            &format!("lookup{size}"),
            300_000,
            &[
                ("generated", &|| rule_present(input(&table), input(1))),
                ("borrow", &|| borrowed(input(&table), input(1))),
                ("rust", &|| native(input(&map), input(1))),
            ],
        );
    }
    for n in [-1, 0, 1, 15, 16, 17, 100] {
        assert_eq!(rule_scratch(n), histogram(n));
        assert_eq!(local(n), histogram(n));
    }
    measure(
        "histogram",
        500,
        &[
            ("generated", &|| rule_scratch(input(1024))),
            ("local", &|| local(input(1024))),
            ("rust", &|| histogram(input(1024))),
        ],
    );
}
