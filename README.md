---
title: Assignment 2 - Minzinc-Lite
author: FIT2102 Programming Paradigms
margin: 1inch
---

Please do not change the names of the functions defined in the Assignment.hs file. You may (and are highly encouraged) to implement your parsers **alongside** these pre-defined functions.

## Running the Code

```
$ stack test
```

This will generate the output files using the sample input MiniZinc files, by running your code.

All example MiniZinc files are stored within `examples/inputs` and the output of your parser will be saved in `examples/output`.

### My own tests

Besides the provided examples, I added 11 edge-case models (the files named
`edge_*.mzn` in `examples/inputs`). Each has an expected answer in
`examples/expected_output/<name>.out`. A model with several correct answers
lists all of them, one per line, and the test passes if the solver returns any
of them. `stack test` runs all 22 models and prints
`Matched an accepted solution for 22 of 22 example input(s).`

| Model | What it checks |
|---|---|
| `edge_empty_generator` | `all(i in 5..1)(...)` has no elements, so it is true |
| `edge_gen_out_of_bounds` | `q[i + 1]` goes past the end of the array, so there is no solution |
| `edge_nested_index` | an index that is itself an array element, `q[q[1]]` |
| `edge_division` | integer division rounds down: `-7 / 3 = -3`, `7 / 3 = 2` |
| `edge_const_domains` | constants used in an array length, an array domain and a range |
| `edge_const_objective` | `solve minimize 5;`, where every solution ties |
| `edge_precedence` | `2^3^2`, `-2^2`, `10 - 3 - 2` and `100 / 5 / 2` |
| `edge_set_maximize` | finite sets with negative values and `solve maximize x - y;` |
| `edge_gen_any_all` | `all` and `any` generators, with `min` and `max` on an array |
| `edge_whitespace` | extra spaces and newlines inside statements |
| `edge_literal_macros` | the literal-list form of all six macros |

`examples/edge_cases` holds models that are meant to be rejected (duplicate
names, undefined names, an empty range, and so on). They are not run by
`stack test`; they can be pasted into the web page to see the error messages.

## Running the Interactive Page

In the Haskell folder run:

```
$ stack run
```

In a separate terminal, in the javascript folder run:

```
$ npm i
$ npm run dev
```

You can type in to the LHS of the webpage and inspect the generated solution.

## Part C: Save button

The **Save** button on the page asks the backend to solve the current model
and write the solution to `solution_<currentTime>.out` in the folder where
`stack run` was started (`Haskell/`). The file starts with a
`-- Generated: <time>` comment, then one `name = value;` line per variable.
The route is `/api/save` in `Haskell/app/Main.hs`, the file text is built by
`solutionFile` and the time comes from `getTime` in
`Haskell/src/Assignment.hs`. Saved files are listed in `.gitignore`.

## Part E: Extensions

I did four extensions.

### 1. BNF for the language

`BNF.md` (in the top folder) is the BNF for MiniZinc-Lite, in the same style
as the week 9 JSON BNF. It also lists the extra rules that the parser checks
after parsing (duplicate names, use before declaration, empty ranges, and so
on).

### 2. Error messages with line and column

When a model is rejected, the page shows where the problem is and what it
is, instead of just "parse error". For example:

```
Line 2, column 1: Duplicate identifier: x (near: var 1..3: x;)
Line 2, column 1: Undefined identifier: y (near: constraint y = 1;)
Line 1, column 1: Empty range (near: var 5..1: x;)
Line 1, column 1: Invalid statement. Expected: var <domain>: <name>; (near: var 1..3 x;)
Line 3, column 1: Unexpected text after the solve directive (near: var 1..2: y;)
Line 1, column 13: Missing solve directive. Expected: solve satisfy; or ... (at end of input)
```

How it works, in `Haskell/src/Assignment.hs` (section "Error messages with
line and column numbers"):

- `parseModel` is the same parser as `miniZincParser`, but returns
  `Either String ADT`. The message is shown on the page by `Main.hs` and
  `JS/src/main.ts`.
- `located` records the unread input at the start of each statement, so a
  later check can say where in the text that statement began.
- `position` turns "how much input is left" into a line and column.
- `explainError` re-reads the model one statement at a time to find the first
  thing that is wrong. A statement that does not parse is explained by
  `badStatement`, using the word it starts with to say what it should look
  like. A statement that parses but breaks a rule is reported by `validate`.

`miniZincParser` itself is unchanged in type, so the tests still use it.

### 3. Branch and bound for minimize and maximize

The solver does not list every solution and then pick the best one. It keeps
the best objective value found so far and abandons a branch as soon as the
smallest objective it could still reach is no better (`minimiseBy`). The
smallest and largest value of the objective is worked out from the values
assigned so far and the domains of the unassigned variables (`exprBounds`).
`maximize e` is solved as `minimize -e`. If no useful bound is known (powers,
or a divisor that could be zero) nothing is pruned, so the answer is never
changed, only found faster.

### 4. Boolean connectives: not, /\, \/ and ->

Constraints can be combined, for example:

```
constraint x > 1 /\ y > x \/ x = 5;
constraint not (x = 2) -> y = 4;
constraint all(i in 1..n)(q[i] > 0 /\ q[i] <= n);
```

(see `examples/inputs/connectives.mzn`). Precedence, loosest to tightest, is
`->` (right-associative), `\/`, `/\`, then `not`; brackets can be used to
group. The elements of `all` and `any` can be any constraint, not only a
comparison. `BNF.md` is updated to match.

How it works, in `Haskell/src/Assignment.hs`:

- **ADT**: two new `Constraint` constructors, `Not c` and
  `Connect Connective a b`, where `Connective` is `And | Or | Implies`. One
  constructor with an operator argument is used (like `BinOp` for
  arithmetic) so the three connectives do not repeat the same shape.
- **Parser**: one function per precedence level (`implication`,
  `disjunction`, `conjunction`, `negation`, `primary`). `chainl1`, which was
  already used for `+` and `*`, builds the left-associative levels, and
  `implication` uses the same trick as `power` for right associativity.
  `keyword` makes `not` match only as a whole word, using the small lookahead
  `wordEnd`, so a variable called `notes` still works.
- **Solver**: `connect` combines the results of its two sides with `combine`,
  which `all` and `any` already used. Because `Eval` has an `Unknown` value
  (this is like three-valued logic), `False /\ unknown` is already `False`
  and `True \/ unknown` is already `True`, so a branch is abandoned as early
  as possible. `a -> b` is solved as `(not a) \/ b`. An invalid side (such as
  a division by zero) still rejects the assignment.

## Design decisions

- **One ADT for every macro.** `MacroArgs a` covers the literal, array and
  generator forms. The type parameter is `Expr` for `sum`, `min`, `max` and
  `allDifferent`, and `Constraint` for `all` and `any`, so the three forms are
  written once and not once per macro.
- **`Eval` is a monad.** Evaluating under a partial assignment can give
  `Known`, `Unknown` (a variable has no value yet) or `Invalid` (division by
  zero, index out of bounds). The `Monad` instance stops at the first `Unknown`
  or `Invalid`, so `eval` and `evalConstraint` are written without checking
  for those cases at every step.
- **Early failure comes from `Unknown`.** `search` evaluates every constraint
  at every node. A constraint that still needs an unassigned variable is
  `Unknown` and does not reject the assignment, so a broken partial
  assignment is abandoned as soon as it breaks a constraint. This is simple
  and correct, but it does not track which constraints became evaluable.
- **The parser checks the model.** Duplicate names, use before declaration,
  empty ranges and similar problems are found by `validate` inside
  `miniZincParser`, so `solveProblem` only ever receives a valid ADT.

## Notes

- `NOTES.md` describes the pipeline, the ADT and the validation rules.
- Declarations and constraints may be in any order, as long as every name is
  declared before it is used.

## AI statement

Generative AI was used for part of this assignment and is cited in code
comments, as the unit requires. See the "AI statement" comment at the top of
`Haskell/src/Assignment.hs`, which lists what was generated and where.