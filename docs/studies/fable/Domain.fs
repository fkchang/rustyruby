module Domain

open Fable.Core

type Score = Accepted of int | Rejected of string

type Item = { Name: string; Points: int }

let classify n = if n >= 10 then Accepted n else Rejected "too low"

let adjust (xs: int array) = xs.[0] <- xs.[0] + 5

let aliasResult () =
    let xs = [|10; 20; 30|]
    let alias = xs
    adjust alias
    xs.[0]

let total items = items |> List.sumBy (fun item -> item.Points)

[<Emit("regex::Regex::new(\"^[a-z]+$\").unwrap().is_match($0.as_ref())")>]
let validName (text: string): bool = System.Text.RegularExpressions.Regex.IsMatch(text, "^[a-z]+$")

[<Emit("assert_eq!($0, $1)")>]
let equal (expected: int) (actual: int): unit =
    if expected <> actual then failwith "assertion failed"

[<Fable.Core.Rust.OuterAttr("test")>]
let aliasTest () = equal 15 (aliasResult ())

[<Fable.Core.Rust.OuterAttr("test")>]
let totalTest () = equal 30 (total [{ Name = "ada"; Points = 10 }; { Name = "bob"; Points = 20 }])
