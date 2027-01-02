# Compiler method-length review decisions

This record covers the named compiler, REPL, CLI, test and experiment
methods below. These decisions apply only to
length-based findings from the generic 15-line method guideline. They do not
waive correctness, ownership, unused-code, duplication, API, or other checks.
They do not raise the file-size threshold or exempt future compiler methods.

The user approved reviewing these methods individually rather than mechanically
splitting every method over 15 lines. The earlier DHH review found no blocking
maintainability issue in this scope. This cleanup separates two mixed concerns:

- `AppResults#result_match` delegates pattern validation to `result_pattern` and
  individual arm binding/compilation to `compile_result_arm`. The coordinator
  retains ownership consumption, exhaustiveness and branch-move merging together.
- `AppAggregation#array_predicate` delegates block parameter/type validation and
  expression compilation to `compile_array_predicate`. The runtime loop and its
  short-circuit/count actions remain together.

## Retained length-only exceptions

Names below are exact Ruby method names, not whole-file exemptions. Reassess an
exception when the method gains another responsibility or becomes harder to test.

| Module/class | Methods | Reason for retaining the current boundary |
| --- | --- | --- |
| AppAggregation | `aggregation_expr` | Dispatches the supported aggregate forms and their empty/type rules; the individual operations already have separate lowerers. |
| AppAggregation | `array_sum` | One typed fold: initializer evaluation, promotion, checked addition and emission must retain their order. |
| AppAggregation | `array_predicate` | After extraction, the remaining method chooses the reduction action and emits one contiguous Rust loop. |
| AppContracts | `collect_contracts` | Keep comment indexing and method matching together so reviewers can see exactly which adjacent lines attach to a definition. |
| AppContracts | `parse_contract` | The checks run in order from loading the optional parser through matching parameters to validating borrow directives. Keeping that sequence visible makes it clear which diagnostic wins. |
| AppContracts | `contract_type` | One recursive dispatch shows how scalar, optional and collection types map to compiler types and where unsupported forms are rejected. |
| AppHashes | `hash_assignment_expr` | Key/RHS evaluation order, old-value lookup and write-back are one assignment operation. |
| AppInspection | `pretty_value` | Recursive type-to-document dispatch; separate trivial helpers per variant would scatter the formatter. |
| AppIteration | `integer_iteration` | One lowering for bounded integer iteration, including captured receiver/limit and its return value. |
| AppIteration | `array_each_with_index` | Captures the receiver, releases item borrows before user code, and returns the correct handle/value. Keep those lifetime boundaries visible together. |
| AppLocalHashes | `local_table_call` | Keeping the single-entry update beside ordinary fetch and store makes it easy to compare key evaluation order and assignment results. |
| AppOwnedValues | `result_iteration` | Establishes/restores the callback boundary and rejects outer-value moves; splitting the scope/ensure pairing would obscure the invariant. |
| AppPrint | `inspect_value`, `interpolation_value` | Related but deliberately different recursive formatting rules; each keeps its type dispatch visible. |
| AppResults | `result_expr` | Dispatches the bounded Result operations, keeping consuming operations visibly distinct from predicates. |
| AppResults | `result_match` | After extraction, coordinates exhaustiveness, result types and ownership merging across both arms. |
| AppRules | `helper_arguments` | Centralizes copy/borrow/move selection for argument passing. |
| AppRules | `rule_expr` | Coordinates branch environments and result/move merging for one conditional expression. |
| AppStrings | `string_array_join` | Preserves receiver/argument evaluation order and distinguishes shared handles from borrowed/temporary arrays. |
| Application | `collect_aliases` | One AST traversal collects the related sharing constraints. |
| Application | `expr_uncached` | Central AST dispatch, largely moved from the pre-existing `expr` method; judge new lowering branches rather than treating the rename as newly invented complexity. |
| ContractChecks | `self.verify` | In `spec/verify_contracts.rb`, 49 of 77 body lines are an embedded Ruby program. Keeping it beside the parity and emission checks lets reviewers compare each input with the expected Rust. |
| EvcxrProcess | `install_panic_hook` | Most physical lines are the generated Rust hook; keeping that small Rust program together aids review. |
| ReceiverMethods | `for` | A single type-to-supported-method catalog dispatch. |
| Repl | `submit` | The success, frontend-rejection and native-reset paths describe one evaluation lifecycle. |
| ReplCompiler | `validate` | A single recursive walk enforces the REPL's accepted surface. |
| ReplCompletion | `candidates`, `receiver_candidates` | Context filtering and receiver dispatch are already separate; preserve the checks that avoid evaluation and inappropriate suggestions. |
| ReplDiagnostic | `render` | Maps one error back to an original submission and formats its associated context. |
| ReplEnvironment | `resolve_backend`, `select_rust` | Discovery precedence and explicit-selection preservation must remain easy to audit. This is a length-only decision, not a new functional review of setup. |
| ReplLineEditor | `initialize`, `save` | Editor setup and the locked history read/merge/write sequence are separate cohesive operations. |
| ReplSubmission | `prepare`, `capture_receiver` | The AST rewrite and byte-origin transformations must stay synchronized; the receiver rewrite is already extracted. |

## Agent output review, 2027-01-01

Forrest approved these six length exceptions after reviewing the overages
in `bc79727`. Counts are Ruby body lines at review time. Revisit an entry if
the method takes on another responsibility.

| File | Method | Lines | Reason to keep the steps together |
|---|---|---:|---|
| `experiments/agent_output/run.rb` | `MotionTrial.prepare` | 19 | The reference answers must be captured before the broken transition is introduced. Keeping fixture preparation in order makes that dependency visible. |
| `experiments/agent_output/run.rb` | `MotionTrial.run` | 20 | The clock covers the agent session and stops before hidden grading. Keeping the boundary beside the recorded measurements makes the comparison auditable. |
| `lib/rustyruby/check.rb` | `RustyRuby::Check.format_text` | 16 | Both output modes use the same diagnostic and literal replacement. Keeping them adjacent makes differences in quoting easy to spot. |
| `lib/rustyruby/test_reporter.rb` | `RustyRuby::TestReporter#run` | 19 | One example's exit status and budget result determine its display, failure count and eligibility for reuse. Reviewers can follow that decision in one pass. |
| `spec/verify_cli_output.rb` | `CLIOutputChecks.navigation` | 16 | The same small program exercises both map modes and verifies format selection without changing the program's output. |
| `spec/verify_cli_output.rb` | `CLIOutputChecks.feedback` | 16 | Paired success and failure cases show which details compact mode can omit and which a developer still needs to fix a failure. |

## How to use this record

A length-only hit on a named method is an acknowledged intentional pattern, not
an automatic failure. Still report new unused code or a concrete clarity/correctness
problem in that method. Do not use this record to ignore a blocking DHH finding.
For an unlisted method, assess its responsibilities normally rather than extending
this list automatically. New exceptions need an explicit rationale.

Do not count embedded test fixtures or generated-language blocks as proof of poor
Ruby design merely because they occupy physical lines; inspect the actual Ruby
control flow. Conversely, moving complex Ruby logic into a string does not exempt it.
