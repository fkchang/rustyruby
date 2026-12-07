# Team availability

Run from this directory with the sample roster (one name per line).

```sh
ruby team.rb
ruby2rust build team.rb --out team
printf 'Ada\n1.25\nCy\n0.5\ndone\n0.5\n' | ./team
ruby test/team_test.rb
ruby2rust test
```

The sample yields 94 available hours out of 120, or 78.33%. To compare six transcripts against a local copy of the original tool, run the following from this directory.

```sh
sh test/parity.sh ~/work/general_tools/team_strength_percentage/team.rb
```

## What the independent port found

The original stopped at attr_accessor. The port collects answers into a local hash and creates a Team once all inputs are known. It uses explicit loops for sum and maximum, File.read with lines, and rjust instead of printf. No compiler plugin or handwritten Rust is needed.

The first installed gem also lacked decimal input, Float arithmetic, rounding and alignment. The updated compiler supports those operations and infers the key type of an empty default hash from a later constructor call.

The last entry for a name wins. As in the original, an unknown name reduces the total without appearing in the breakdown. Premature EOF now exits with a short diagnostic. Use a nonempty roster. Empty rosters and extreme floating-point values are outside the parity checks.
