module Program

[<EntryPoint>]
let main _ =
    printfn "alias=%d" (Domain.aliasResult ())
    printfn "valid=%b" (Domain.validName "ada")
    match Domain.classify 12 with
    | Domain.Accepted n -> printfn "accepted=%d" n
    | Domain.Rejected reason -> printfn "rejected=%s" reason
    0
