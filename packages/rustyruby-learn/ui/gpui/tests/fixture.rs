use std::{
    env, fs,
    io::{self, Write},
    path::Path,
    process::{self, Command},
    thread,
    time::{Duration, Instant},
};

const SOURCE: &str = "CXB1dHMgJ2hpIPCfjLEnCgo=";
const EXERCISE: &str = "cHV0cyAnTm90IHlldCcK";
const EXPECTED: &str = "SGVsbG8sIFJ1c3R5UnVieSEK";
const OTHER: &str = "Tm90IHlldAo=";
const SPEC: &str = "ZGVzY3JpYmUgJ3NwZWMnIGRvCmVuZAo=";

fn wait_for(path: &Path) {
    let deadline = Instant::now() + Duration::from_secs(12);
    while !path.exists() {
        assert!(
            Instant::now() < deadline,
            "missing marker {}",
            path.display()
        );
        thread::sleep(Duration::from_millis(5));
    }
}

fn main() {
    let args = env::args_os().skip(1).collect::<Vec<_>>();
    let action = args[0].to_str().unwrap();
    let root = Path::new(&args[1]);
    if action == "hold-pipes" {
        wait_for(&root.join("release-pipes"));
        eprintln!("descendant completed");
        return;
    }
    assert_eq!(args.len(), 8);
    assert_eq!(Path::new(&args[3]), root.join("compiler path with spaces"));
    assert_eq!(Path::new(&args[4]), root);
    let id = args[2].to_str().unwrap();
    let rev = args[5].to_str().unwrap();
    let stage = args[6].to_str().unwrap();
    let token = args[7].to_str().unwrap();
    let mut log = fs::OpenOptions::new()
        .create(true)
        .append(true)
        .open(root.join("launches"))
        .unwrap();
    writeln!(log, "{action}:{id}").unwrap();

    let initial = "a".repeat(64);
    let saved = "b".repeat(64);
    let current = fs::read_to_string(root.join("current")).unwrap_or(initial);
    println!("version\t2");
    match action {
        "catalog" => {
            assert!(
                (id.is_empty() || id == "university")
                    && rev.is_empty()
                    && stage.is_empty()
                    && token.is_empty()
            );
            if id == "university" {
                for (id, title) in [
                    ("uni-hello", "Hello"),
                    ("uni-collections", "Collections"),
                    ("uni-optional", "Optional values"),
                    ("uni-result", "Results"),
                    ("uni-parallel", "Parallel tasks"),
                ] {
                    println!("item\t{id}\t{title}\texercise");
                    println!("action\t{id}\tverify\tVerify exercise");
                    println!("category\t{id}\tGetting started");
                    println!("lesson\t{id}\tSee why {title} matters.\tTry the expected output.");
                }
                university_progress(root);
            } else if root.join("expanded-catalog").exists() {
                for (id, title, kind, action, label, category) in [
                    ("hello", "Hello", "program", "run", "Run", "Start here"),
                    (
                        "transform",
                        "Collection transformation",
                        "program",
                        "run",
                        "Run",
                        "Start here",
                    ),
                    (
                        "native-spec",
                        "Native describe/it spec",
                        "spec",
                        "run-specs",
                        "Run specs",
                        "Start here",
                    ),
                    (
                        "hello-exercise",
                        "Hello greeting exercise",
                        "exercise",
                        "verify",
                        "Verify exercise",
                        "Start here",
                    ),
                    (
                        "aggregation",
                        "Collection totals",
                        "program",
                        "run",
                        "Run",
                        "Everyday Ruby",
                    ),
                    (
                        "optional",
                        "Optional values",
                        "program",
                        "run",
                        "Run",
                        "Everyday Ruby",
                    ),
                    (
                        "results",
                        "Result-based errors",
                        "program",
                        "run",
                        "Run",
                        "Everyday Ruby",
                    ),
                    (
                        "parallel",
                        "Parallel tasks",
                        "program",
                        "run",
                        "Run",
                        "Everyday Ruby",
                    ),
                    (
                        "raw-spec",
                        "Test a Rust function",
                        "spec",
                        "run-specs",
                        "Run specs",
                        "Rust interop",
                    ),
                    (
                        "interop",
                        "Format with itoa",
                        "program",
                        "run",
                        "Run",
                        "Rust interop",
                    ),
                ] {
                    println!("item\t{id}\t{title}\t{kind}");
                    println!("action\t{id}\t{action}\t{label}");
                    println!("category\t{id}\t{category}");
                }
            } else {
                println!("item\tprogram\tProgram\tprogram\naction\tprogram\trun\tRun");
                println!("item\tspec\tSpec\tspec\naction\tspec\trun-specs\tRun specs");
                println!(
                    "item\texercise\tExercise\texercise\naction\texercise\tverify\tVerify exercise"
                );
            }
        }
        "select" => println!("selected\t{}", if id == "alias" { "program" } else { id }),
        "open" => {
            assert!(rev.is_empty() && stage.is_empty() && token.is_empty());
            let text = match id {
                "program" => SOURCE,
                "spec" => SPEC,
                "exercise" => EXERCISE,
                "hello" | "transform" | "aggregation" | "optional" | "results" | "parallel"
                | "interop" => SOURCE,
                "native-spec" | "raw-spec" => SPEC,
                "hello-exercise" | "uni-hello" | "uni-collections" | "uni-optional"
                | "uni-result" | "uni-parallel" => EXERCISE,
                _ => unreachable!(),
            };
            println!("revision\t{current}\nsource64\t{text}");
            if id == "exercise" || id.starts_with("uni-") {
                println!("instruction\tEdit the greeting.\nexpected64\t{EXPECTED}");
            }
        }
        "save" => {
            assert_eq!(rev, current);
            assert!(token.is_empty());
            fs::write(root.join("last-stage"), stage).unwrap();
            let data = fs::read(stage).unwrap();
            if root.join("delayed-save").exists() {
                wait_for(&root.join("exit-core"));
            }
            if root.join("conflict").exists() {
                println!("conflict\t{saved}");
                process::exit(2);
            }
            if root.join("save-error").exists() {
                println!("error\tcannot save fixture");
                process::exit(2);
            }
            fs::write(root.join("snapshot"), data).unwrap();
            fs::write(root.join("current"), &saved).unwrap();
            println!("saved\t{saved}");
        }
        "rust" => {
            assert_eq!(rev, current);
            assert!(token.is_empty());
            fs::write(root.join("rust-stage"), stage).unwrap();
            fs::write(root.join("rust-snapshot"), fs::read(stage).unwrap()).unwrap();
            if root.join("delayed-rust").exists() {
                wait_for(&root.join("release-rust"));
            }
            if root.join("rust-diagnostic").exists() {
                println!("diagnostic64\tdW5zdXBwb3J0ZWQgY2FsbCBpbiBSdWJ5Cg==");
            } else {
                println!("rust64\t{}Zm4gbWFpbigpIHt9Cg==", "Ly8gYQoK".repeat(32));
                if let Ok(map) = fs::read_to_string(root.join("rust-linemap")) {
                    println!("linemap\t{map}");
                }
            }
        }
        "reset" => {
            assert_eq!(rev, current);
            assert!(stage.is_empty() && token.is_empty());
            fs::write(root.join("current"), &saved).unwrap();
            println!("saved\t{saved}");
        }
        "run" | "run-specs" | "verify" => {
            assert_eq!(rev, saved);
            assert!(stage.is_empty());
            assert!(Path::new(token).parent().unwrap().join(".owned").exists());
            fs::write(root.join("token"), token).unwrap();
            println!("started\t{action}\t{id}");
            if root.join("missing-compiler").exists() {
                println!(
                    "output\tCannot start RustyRuby compiler: {}\nresult\tspawn_error\t-1",
                    Path::new(&args[3]).display()
                );
                return;
            }
            if root.join("duplicate-result").exists() {
                println!("result\tpassed\t0\nresult\tpassed\t0");
                return;
            }
            if root.join("duplicate-start").exists() {
                println!("started\t{action}\t{id}\nresult\tpassed\t0");
                return;
            }
            if root.join("missing-result").exists() {
                return;
            }
            if action == "verify" {
                let source = fs::read_to_string(root.join("snapshot")).unwrap();
                let (actual, status) = if source.contains("Hello, RustyRuby!") {
                    (EXPECTED, "passed")
                } else if source.is_empty() {
                    ("", "failed")
                } else {
                    (OTHER, "failed")
                };
                println!("expected64\t{EXPECTED}\nactual64\t{actual}");
                if id.starts_with("uni-") {
                    if status == "passed" {
                        let mut completed = completed(root);
                        if !completed.contains(&id.to_string()) {
                            completed.push(id.into());
                            fs::write(root.join("university-completed"), completed.join(","))
                                .unwrap();
                        }
                    }
                    university_progress(root);
                }
                println!("result\t{status}\t0");
                return;
            }
            println!("output\tHello\t🍀\noutput\t\nresult\tpassed\t0");
            io::stdout().flush().unwrap();
            if root.join("delayed-job").exists() {
                let _descendant = Command::new(env::current_exe().unwrap())
                    .arg("hold-pipes")
                    .arg(root)
                    .spawn()
                    .unwrap();
                fs::write(root.join("result-written"), "").unwrap();
                wait_for(Path::new(token));
                fs::write(root.join("stop-seen"), "").unwrap();
                wait_for(&root.join("exit-core"));
                fs::write(root.join("parent-returning"), "").unwrap();
            }
        }
        _ => unreachable!(),
    }
}

const UNIVERSITY_IDS: [&str; 5] = [
    "uni-hello",
    "uni-collections",
    "uni-optional",
    "uni-result",
    "uni-parallel",
];

fn completed(root: &Path) -> Vec<String> {
    fs::read_to_string(root.join("university-completed"))
        .unwrap_or_default()
        .split(',')
        .filter(|id| !id.is_empty())
        .map(str::to_owned)
        .collect()
}

fn university_progress(root: &Path) {
    let completed = completed(root);
    let next = UNIVERSITY_IDS
        .iter()
        .find(|id| !completed.contains(&id.to_string()))
        .copied()
        .unwrap_or("-");
    println!(
        "progress\t{next}\t{}",
        if completed.is_empty() {
            "-".into()
        } else {
            completed.join(",")
        }
    );
}
