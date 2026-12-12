use std::{
    env, fs,
    io::{self, Write},
    path::Path,
    process::{self, Command},
    thread,
    time::{Duration, Instant},
};

fn wait_for(path: &Path) {
    let deadline = Instant::now() + Duration::from_secs(10);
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
    assert_eq!(args.len(), 4);
    assert_eq!(Path::new(&args[3]), root.join("compiler path with spaces"));
    let id = args[2].to_str().unwrap();
    let mut log = fs::OpenOptions::new()
        .create(true)
        .append(true)
        .open(root.join("launches"))
        .unwrap();
    writeln!(log, "{action}:{id}").unwrap();
    match action {
        "catalog" => println!("item\treturned\tReturned example\trun"),
        "select" => println!("selected\treturned"),
        "source" => {
            assert_eq!(id, "returned");
            println!("source\t \tCafe\u{301}\nsource\t");
        }
        "check" if root.join("missing-compiler").exists() => {
            println!("started\tcheck\t{id}\noutput\tCannot start RustyRuby compiler: {}\nresult\tspawn_error\t-1", Path::new(&args[3]).display());
        }
        "check" => println!(
            "started\tcheck\t{id}\noutput\tresult: \tactual \u{2603}\noutput\t\nresult\tfailed\t0"
        ),
        "run" if root.join("duplicate-start").exists() => {
            println!("started\trun\t{id}\nstarted\trun\t{id}\nresult\tpassed\t0")
        }
        "run" if root.join("duplicate-result").exists() => {
            println!("started\trun\t{id}\nresult\tpassed\t0\nresult\tpassed\t0")
        }
        "run" if root.join("missing-result").exists() => println!("started\trun\t{id}"),
        "run" if root.join("bad-status").exists() => {
            println!("started\trun\t{id}\nresult\texpected\t0")
        }
        "run" if root.join("bad-item").exists() => println!("item\tbad\tUnexpected\trun"),
        "run" if root.join("signal").exists() => {
            println!("started\trun\t{id}\nresult\tpassed\t0");
            io::stdout().flush().unwrap();
            Command::new("/bin/kill")
                .arg("-TERM")
                .arg(process::id().to_string())
                .status()
                .unwrap();
        }
        "run" => {
            println!("started\trun\t{id}\noutput\tHello\nresult\tpassed\t0");
            io::stdout().flush().unwrap();
            let _descendant = Command::new(env::current_exe().unwrap())
                .arg("hold-pipes")
                .arg(root)
                .spawn()
                .unwrap();
            fs::write(root.join("result-written"), "").unwrap();
            wait_for(&root.join("exit-core"));
            fs::write(root.join("parent-returning"), "").unwrap();
        }
        _ => panic!("unexpected action {action}"),
    }
}
