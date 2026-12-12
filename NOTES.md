# FIT2102 A2 - MiniZinc-Lite notes

## Pipeline
text -> miniZincParser -> ADT -> solveProblem -> [(name, value)]

## ADT
- ADT = declarations + constraints + solver goal
- Declaration = constant (name, expr) | variable (name, domain)
  | array (name, length expr, element domain)
- Domain = Range lo hi (exprs, so constants work) | SetDomain [Int]
- Expr = IntLit | Var | Index array expr | Neg | BinOp ArithOp l r
- Constraint = comparison | sum/min/max macro | all/any | allDifferent
  | Not c | Connect (And | Or | Implies) a b
- MacroArgs a = Literal [a] | ArrayArg name | Generator var lo hi body
  (one type for every macro, so the three argument forms are not repeated)
- SolverGoal = Satisfy | Minimize expr | Maximize expr

## Solver
- Eval a = Known a | Unknown | Invalid. It is a Monad: the chain stops at the
  first Unknown (variable not assigned yet) or Invalid (division by zero,
  index out of bounds).
- search is backtracking. Every constraint is evaluated at every node, so a
  partial assignment that already breaks one is abandoned straight away.
- combine (used by all, any, /\ and \/) lets a decisive value settle the
  result even when other parts are still Unknown.
- minimize and maximize use branch and bound (minimiseBy, exprBounds).

## Expression grammar (lowest to highest precedence)
    expr  = term (("+" | "-") term)*     left-assoc
    term  = unary (("*" | "/") unary)*   left-assoc
    unary = "-" unary | power
    power = atom ("^" power)?            right-assoc, so -x^2 = -(x^2)
    atom  = int | identifier | "(" expr ")"

## Validation (after parsing, in source order)
- no duplicate identifiers
- identifiers must be declared before use
- range lower <= upper; bounds only use earlier constants
- finite sets have no duplicates

## Part C: Save button
- The page has a Save button (`JS/index.html`). In `JS/src/main.ts` its clicks
  are an observable (`save$`) merged into the same state stream as the model
  text and the Run button.
- The state has a `save` flag. `getOutput` posts to `/api/save` when it is set
  and to `/api/minizinc` otherwise.
- `Haskell/app/Main.hs` solves the model, calls `getTime`, and writes
  `solution_<time>.out` with `writeFile`. `solutionFile` builds the text: a
  `-- Generated: <time>` line, a blank line, then `name = value;` lines.

## Part E extensions
- BNF for the language: `BNF.md`.
- Error messages with line and column: `parseModel`, `explainError`,
  `position` and `badStatement` in `Assignment.hs`. `miniZincParser` is
  unchanged in type.
- Branch and bound for minimize and maximize: `minimiseBy` and `exprBounds`.
  `maximize e` is solved as `minimize -e`.
- Boolean connectives `not`, `/\`, `\/` and `->`: one parser function per
  precedence level, and `connect` in the solver, which reuses `combine`.

## Trade-offs
- Names and values are kept in association lists (`lookup`). This is simple
  and fast enough for the model sizes in the brief. A `Map` would need the
  `containers` package, which is not needed here.
- Variables are assigned in declaration order. No smarter ordering is used.
- Large variable domains are not supported well, as the brief allows.

## Testing
- `stack test` runs every model in `examples/inputs` and compares the result
  with `examples/expected_output/<name>.out`. A model with several correct
  answers lists them all, one per line.
- 11 example models and 11 edge-case models (`edge_*.mzn`) are
  included, 22 in total. See the table in `README.md` for what each edge case
  checks.
- `examples/edge_cases` holds models that should be rejected. They are not
  run by `stack test`.
- The doctests in `Assignment.hs` and `Parser.hs` document behaviour with
  examples, but `stack test` does not run them.