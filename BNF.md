# BNF for MiniZinc-Lite

This is the grammar accepted by miniZincParser (Haskell/src/Assignment.hs).
Terminals are in quotes and non-terminals are in angle brackets, in the same
style as the week 9 JSON BNF.

Whitespace (including newlines) between tokens is omitted, because the
parser skips it after every token.

```BNF
<Model> ::= <Solve> | <Item> <Model>
<Item> ::= <Declaration> | <Constraint>

<Declaration> ::= <ConstDecl> | <VarDecl> | <ArrayDecl>
<ConstDecl> ::= "int" ':' <Identifier> '=' <Expr> ';'
<VarDecl> ::= "var" <Domain> ':' <Identifier> ';'
<ArrayDecl> ::= "array" '[' '1' ".." <Expr> ']' "of" "var" <Domain> ':' <Identifier> ';'

<Domain> ::= <Range> | <Set>
<Range> ::= <Expr> ".." <Expr>
<Set> ::= '{' '}' | '{' <Integers> '}'
<Integers> ::= <Integer> | <Integer> ',' <Integers>

<Constraint> ::= "constraint" <ConstraintBody> ';'
<ConstraintBody> ::= <Implication>
<Implication> ::= <Disjunction> | <Disjunction> "->" <Implication>
<Disjunction> ::= <Conjunction> | <Disjunction> "\/" <Conjunction>
<Conjunction> ::= <Negation> | <Conjunction> "/\" <Negation>
<Negation> ::= <Primary> | "not" <Negation>
<Primary> ::= <Comparison> | <NumMacro> | <BoolMacro> | <AllDifferent> | '(' <ConstraintBody> ')'
<Comparison> ::= <Expr> <CompareOp> <Expr>
<CompareOp> ::= '=' | "!=" | '<' | "<=" | '>' | ">="

<NumMacro> ::= <NumName> <ExprArgs> <CompareOp> <Expr>
<NumName> ::= "sum" | "min" | "max"
<BoolMacro> ::= <BoolName> <ConstraintArgs>
<BoolName> ::= "all" | "any"
<AllDifferent> ::= "allDifferent" <ExprArgs>

<ExprArgs> ::= '(' <ExprList> ')' | '(' <Identifier> ')' | <ExprGenerator>
<ExprGenerator> ::= '(' <Identifier> "in" <Expr> ".." <Expr> ')' '(' <Expr> ')'
<ExprList> ::= '[' ']' | '[' <Exprs> ']'
<Exprs> ::= <Expr> | <Expr> ',' <Exprs>

<ConstraintArgs> ::= '(' <ConstraintList> ')' | <ConstraintGenerator>
<ConstraintGenerator> ::= '(' <Identifier> "in" <Expr> ".." <Expr> ')' '(' <ConstraintBody> ')'
<ConstraintList> ::= '[' ']' | '[' <Constraints> ']'
<Constraints> ::= <ConstraintBody> | <ConstraintBody> ',' <Constraints>

<Solve> ::= "solve" <Goal> ';'
<Goal> ::= "satisfy" | "minimize" <Expr> | "maximize" <Expr>

<Expr> ::= <Term> | <Expr> '+' <Term> | <Expr> '-' <Term>
<Term> ::= <Unary> | <Term> '*' <Unary> | <Term> '/' <Unary>
<Unary> ::= <Power> | '-' <Unary>
<Power> ::= <Atom> | <Atom> '^' <Power>
<Atom> ::= <Integer> | <Identifier> | <Identifier> '[' <Expr> ']' | '(' <Expr> ')'

<Identifier> ::= <Letter> | <Letter> <IdentRest>
<IdentRest> ::= <IdentChar> | <IdentChar> <IdentRest>
<IdentChar> ::= <Letter> | <Digit> | '_'
<Letter> ::= 'a' | 'b' | 'c' | ... | 'z' | 'A' | 'B' | 'C' | ... | 'Z'
<Integer> ::= <Digit> | <Digit> <Integer>
<Digit> ::= '0' | '1' | '2' | '3' | '4' | '5' | '6' | '7' | '8' | '9'
```

## Notes

Precedence and associativity are encoded in the Expr rules, from lowest to
highest: + and - (left-associative), * and / (left-associative), unary minus,
then ^ (right-associative). So a^b^c is a^(b^c) and -x^2 is -(x^2).

The Boolean connectives (Part E) follow the same idea, from loosest to
tightest: -> (right-associative, so a -> b -> c is a -> (b -> c)), \/ and /\
(both left-associative), then not. So "x = 1 \/ x = 2 /\ y = 5" means
"x = 1 \/ (x = 2 /\ y = 5)". "not" only counts as a keyword when it is a
whole word, so a variable called "notes" is still a valid name. A comparison
is tried before a bracketed constraint, so "(x + 1) = 3" is a comparison and
"(x = 1)" is a bracketed constraint. The elements of all/any (in a list or a
generator) may be any constraint, not only a comparison.

The BNF only describes the shape of a model. The parser also rejects models
that break these rules (checked in order, after parsing):

- an identifier is declared twice
- an identifier or array is used before it is declared
- a range has a lower bound greater than its upper bound
- range bounds, generator bounds or an array length use anything other than
  integer literals and constants declared earlier
- an array length is less than 1
- a finite set contains a duplicate value
- an array is used without an index, or an index is used on a non-array
- a generator variable has the same name as an existing identifier

A model must end with exactly one solve directive, and nothing may follow it.

The integer parser also accepts a leading minus sign, so -3 is a valid
<Integer> literal as well as a negated expression.