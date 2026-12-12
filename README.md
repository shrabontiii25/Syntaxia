# Syntaxia

A parser and constraint solver for **MiniZinc-Lite**, a small subset of the [MiniZinc](https://www.minizinc.org/) modelling language. It is written in Haskell, with a TypeScript web page for trying models in the browser.

Give it a model like this:

```
int: n = 8;
array[1..n] of var 1..n: q;

constraint allDifferent(q);
constraint allDifferent(i in 1..n)(q[i] + i);
constraint allDifferent(i in 1..n)(q[i] - i);

solve minimize q[1];
```

and it parses it, checks it, solves it by backtracking search and prints a solution:

```
[("q[1]",1),("q[2]",5),("q[3]",8),("q[4]",6),("q[5]",3),("q[6]",7),("q[7]",2),("q[8]",4)]
```

## Features

- **Parser** built from small parser combinators (no parsing libraries).
- **Declarations**: constants, integer variables with range or finite-set domains, and arrays of variables.
- **Constraints**: comparisons, `sum`, `min`, `max`, `all`, `any` and `allDifferent`, each with a literal-list, array or generator form such as `all(i in 1..n)(...)`.
- **Boolean connectives**: `not`, `/\`, `\/` and `->`, with the usual precedence.
- **Goals**: `satisfy`, `minimize` and `maximize`.
- **Backtracking solver** that evaluates under partial assignments and abandons a branch as soon as it breaks a constraint. `minimize` and `maximize` use branch and bound.
- **Model checking**: duplicate names, use before declaration, empty ranges and similar mistakes are rejected, with the line and column shown (see below).
- **Web page** for editing a model and seeing the solution, with a Save button that writes the solution to a file.

The grammar is in [`BNF.md`](BNF.md) and a short design write-up is in [`NOTES.md`](NOTES.md).

## Project layout

| Path | Contents |
|---|---|
| `Haskell/src/Assignment.hs` | ADT, parser, validation and solver |
| `Haskell/src/Parser.hs` | Parser combinators |
| `Haskell/app/Main.hs` | Web server for the interactive page |
| `Haskell/test/Spec.hs` | Test runner |
| `Haskell/examples/` | Example models and their expected outputs |
| `JS/` | Web page (TypeScript, RxJS, Vite) |
| `BNF.md`, `NOTES.md` | Grammar and design notes |

## Running it

You need [Stack](https://docs.haskellstack.org/) for the Haskell side and Node.js for the web page.

**Run the tests** (from the `Haskell` folder):

```
stack test
```

This solves every model in `examples/inputs` and compares the result with `examples/expected_output/<name>.out`. A model with several correct answers lists all of them, one per line, and the test passes if the solver returns any of them.

**Run the interactive page.** In the `Haskell` folder:

```
stack run
```

Then, in a second terminal, in the `JS` folder:

```
npm i
npm run dev
```

Type a model on the left of the page and the solution appears on the right. The **Save** button writes the solution to `solution_<time>.out` in the folder where `stack run` was started.

## Error messages

When a model is rejected, the page shows where the problem is and what it is:

```
Line 2, column 1: Duplicate identifier: x (near: var 1..3: x;)
Line 2, column 1: Undefined identifier: y (near: constraint y = 1;)
Line 1, column 1: Empty range (near: var 5..1: x;)
Line 1, column 1: Invalid statement. Expected: var <domain>: <name>; (near: var 1..3 x;)
Line 1, column 13: Missing solve directive. Expected: solve satisfy; or ... (at end of input)
```

## How it works

```
text -> miniZincParser -> ADT -> solveProblem -> [(name, value)]
```

- **One ADT for every macro.** `MacroArgs a` covers the literal, array and generator forms. The type parameter is `Expr` for `sum`, `min`, `max` and `allDifferent`, and `Constraint` for `all` and `any`, so the three forms are written once, not once per macro.
- **`Eval` is a monad.** Evaluating under a partial assignment gives `Known`, `Unknown` (a variable has no value yet) or `Invalid` (division by zero, index out of bounds). The monad stops at the first `Unknown` or `Invalid`, so the evaluator needs no checks for those cases at every step.
- **Early failure comes from `Unknown`.** Every constraint is evaluated at every node of the search. One that still needs an unassigned variable is `Unknown` and does not reject the assignment, so a partial assignment is abandoned as soon as it breaks a constraint.
- **Boolean connectives reuse `combine`.** Because `Eval` has an `Unknown` value, it behaves like three-valued logic: `False /\ unknown` is already `False` and `True \/ unknown` is already `True`, so branches are abandoned as early as possible. `a -> b` is solved as `(not a) \/ b`.
- **Branch and bound.** The solver keeps the best objective value found so far and abandons a branch when the best value it could still reach is no better (`minimiseBy`, `exprBounds`). `maximize e` is solved as `minimize -e`.
- **The parser checks the model.** `validate` runs inside `miniZincParser`, so the solver only ever receives a valid ADT.
- **Line and column errors.** `explainError` re-reads the model one statement at a time to find the first thing that is wrong, and `position` turns the unread input into a line and column.

## Tests

There are 22 example models: 11 general ones and 11 edge cases (`edge_*.mzn`). `stack test` prints `Matched an accepted solution for 22 of 22 example input(s).`

| Edge case | What it checks |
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

`Haskell/examples/edge_cases` holds models that should be rejected (duplicate names, undefined names, an empty range and so on). They are not run by `stack test`, but can be pasted into the web page to see the error messages.
