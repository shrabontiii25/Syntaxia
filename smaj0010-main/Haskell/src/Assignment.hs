-- AI statement (FIT2102 A2). Code generated with AI, as required by the
-- unit's AI policy. Each generated part is also marked where it appears.
--
--   * Part A (parsing): Claude (Anthropic) generated 'natural' and
--     'integer' (digits-only integer parsers) and used them in 'atom' and
--     'setDomain'.
--   * Part B and Part E (solving, optimisation extension): Claude
--     (Anthropic) generated the branch and bound code in the Solver
--     section: 'Interval', 'hull', 'domainBounds', 'corners', 'varBounds',
--     'combineBounds', 'exprBounds', 'Best', 'minimiseBy', and the new
--     'solveProblem' that uses them.
--   * Part E (Boolean connectives extension): Claude (Anthropic) generated
--     'Connective', the 'Not' and 'Connect' constructors of 'Constraint',
--     the parsers 'implication', 'disjunction', 'conjunction', 'negation',
--     'primary' and 'keyword', 'wordEnd', and the solver function 'connect'
--     with the matching cases in 'checkConstraint' and 'evalConstraint'.
--   * Parts C and D: no AI-generated code.
--
-- I have read and understand all of this code and can explain it.

module Assignment
    ( ADT (..)
    , ArithOp (..)
    , Declaration (..)
    , Domain (..)
    , Expr (..)
    , Constraint (..)
    , Connective (..)
    , CompareOperator (..)
    , SolverGoal (..)
    , NumMacro (..)
    , MacroArgs (..)
    , miniZincParser
    , parseModel
    , solveProblem
    , getTime
    , solutionFile
    ) where

import Data.Time (defaultTimeLocale, formatTime, getCurrentTime)
import Control.Applicative (many, some, (<|>))
import Control.Monad (ap, foldM, unless, when)
import Data.Bifunctor (first)
import Data.Char (isAlpha, isAlphaNum)
import Data.Foldable (asum)
import Data.List (nub)
import Data.Maybe (fromMaybe, listToMaybe)
import Instances
    ( ParseError (UnexpectedChar, UnexpectedString)
    , ParseResult (Error, Result)
    , Parser (Parser, parse)
    )
import Parser
    ( alpha
    , charTok
    , commaTok
    , digit
    , eof
    , failed
    , is
    , sepBy
    , spaces
    , string
    , stringTok
    , tok
    )

-------------------------------------------------------------------------------
-- AST
-------------------------------------------------------------------------------

type Identifier = String

data ADT = ADT
    { declarations :: [Declaration]
    , constraints :: [Constraint]
    , solverGoal :: SolverGoal
    }
    deriving (Eq, Show)

data Declaration
    = ConstantDeclaration Identifier Expr
    | VariableDeclaration Identifier Domain
    | ArrayDeclaration Identifier Expr Domain -- name, length, element domain
    deriving (Eq, Show)

data Domain
    = Range Expr Expr -- bounds may use constants, e.g. -m..10
    | SetDomain [Int]
    deriving (Eq, Show)

data ArithOp = Add | Sub | Mul | Div | Pow
    deriving (Eq, Show)

data Expr
    = IntLit Int
    | Var Identifier
    | Index Identifier Expr -- q[i]
    | Neg Expr
    | BinOp ArithOp Expr Expr
    deriving (Eq, Show)

data CompareOperator = OpEq | OpNe | OpLt | OpLe | OpGt | OpGe
    deriving (Eq, Show)

data SolverGoal = Satisfy | Minimize Expr | Maximize Expr
    deriving (Eq, Show)

data NumMacro = Sum | Min | Max
    deriving (Eq, Show)

-- | The three ways a macro can be given its elements. The type parameter
-- is the element type: Expr for sum/min/max/allDifferent, Constraint for
-- all/any.
data MacroArgs a
    = Literal [a] -- ([e1, e2, ...])
    | ArrayArg Identifier -- (q)
    | Generator Identifier Expr Expr a -- (i in lo..hi)(body)
    deriving (Eq, Show)

-- | Part E: the ways two constraints can be joined (/\, \/ and ->).
data Connective = And | Or | Implies
    deriving (Eq, Show)

data Constraint
    = Compare CompareOperator Expr Expr
    | NumMacroC NumMacro (MacroArgs Expr) CompareOperator Expr
    | All (MacroArgs Constraint)
    | Any (MacroArgs Constraint)
    | AllDifferent (MacroArgs Expr)
    | Not Constraint -- Part E: not c
    | Connect Connective Constraint Constraint -- Part E: a /\ b etc.
    deriving (Eq, Show)

-------------------------------------------------------------------------------
-- Parser
-------------------------------------------------------------------------------

-- | Identifier: a letter, then any letters, digits or underscores.
identifier :: Parser Identifier
identifier = tok ((:) <$> alpha <*> many (alpha <|> digit <|> is '_'))

-- Part A. Generated with Claude (Anthropic): 'natural' and 'integer'.
-- | A non-negative integer literal: one or more digits. Built from
-- 'digit' so only plain decimal numbers are accepted.
natural :: Parser Int
natural = read <$> some digit

-- | An integer literal with an optional leading minus sign, as used in
-- finite sets such as {-3, 5}.
integer :: Parser Int
integer = (negate <$ is '-' <|> pure id) <*> natural

-- | One or more p's separated by left-associative operators.
chainl1 :: Parser a -> Parser (a -> a -> a) -> Parser a
chainl1 p op = foldl apply <$> p <*> many ((,) <$> op <*> p)
  where
    apply acc (f, y) = f acc y

-- | + and - (lowest precedence, left-associative).
expr :: Parser Expr
expr = chainl1 term addOp
  where
    addOp = BinOp Add <$ charTok '+' <|> BinOp Sub <$ charTok '-'

-- | * and / (left-associative).
term :: Parser Expr
term = chainl1 unary mulOp
  where
    mulOp = BinOp Mul <$ charTok '*' <|> BinOp Div <$ charTok '/'

-- | Unary minus binds looser than ^, so -x^2 means -(x^2).
unary :: Parser Expr
unary = (Neg <$> (charTok '-' *> unary)) <|> power

-- | Right-associative power: a^b^c means a^(b^c).
power :: Parser Expr
power = atom >>= \base ->
    (BinOp Pow base <$> (charTok '^' *> power)) <|> pure base

-- | A name with an optional index: x or q[i].
variable :: Parser Expr
variable =
    identifier >>= \name ->
        (Index name <$> (charTok '[' *> expr <* charTok ']'))
            <|> pure (Var name)

-- | Integer literal, variable or array access, or parenthesised expression.
atom :: Parser Expr
atom =
    (IntLit <$> tok natural)
        <|> variable
        <|> (charTok '(' *> expr <* charTok ')')

-- | Comparison operator. The two-character operators must be tried
-- first, otherwise "<=" would be read as "<" followed by junk.
compareOp :: Parser CompareOperator
compareOp =
    (OpLe <$ stringTok "<=")
        <|> (OpGe <$ stringTok ">=")
        <|> (OpNe <$ stringTok "!=")
        <|> (OpLt <$ charTok '<')
        <|> (OpGt <$ charTok '>')
        <|> (OpEq <$ charTok '=')

-- | <expression> <operator> <expression>
comparison :: Parser Constraint
comparison = (\l o r -> Compare o l r) <$> expr <*> compareOp <*> expr

-- | A bracketed, comma-separated list: [p, p, ...]
literalArgs :: Parser a -> Parser (MacroArgs a)
literalArgs p =
    Literal <$> (charTok '[' *> (p `sepBy` commaTok) <* charTok ']')

-- | A bare array name: q
arrayArgs :: Parser (MacroArgs a)
arrayArgs = ArrayArg <$> identifier

-- | Generator form: i in lo..hi)(body. The outer brackets belong to
-- 'macroArgs'.
generatorArgs :: Parser a -> Parser (MacroArgs a)
generatorArgs p =
    Generator
        <$> identifier
        <* stringTok "in"
        <*> expr
        <* stringTok ".."
        <*> expr
        <* charTok ')'
        <* charTok '('
        <*> p

-- | Everything inside a macro's brackets, using the first form that fits.
macroArgs :: [Parser (MacroArgs a)] -> Parser (MacroArgs a)
macroArgs forms = charTok '(' *> asum forms <* charTok ')'

-- | Arguments of sum/min/max/allDifferent: literal, array or generator.
exprArgs :: Parser (MacroArgs Expr)
exprArgs = macroArgs [generatorArgs expr, arrayArgs, literalArgs expr]

-- | Arguments of all/any: constraints (usually comparisons), as a literal
-- list or a generator.
constraintArgs :: Parser (MacroArgs Constraint)
constraintArgs =
    macroArgs [generatorArgs constraintBody, literalArgs constraintBody]

-- | sum, min or max (these must be followed by a comparison).
numMacro :: Parser NumMacro
numMacro =
    (Sum <$ stringTok "sum")
        <|> (Min <$ stringTok "min")
        <|> (Max <$ stringTok "max")

-- Part E (Boolean connectives). Generated with Claude (Anthropic): from
-- 'constraintBody' down to 'wordEnd'.

-- | The body of a constraint. Constraints can be joined with not, /\, \/
-- and ->. From loosest to tightest binding: -> (right-associative), \/,
-- /\, not. A constraint with no connectives parses exactly as before.
constraintBody :: Parser Constraint
constraintBody = implication

-- | a -> b -> c means a -> (b -> c).
implication :: Parser Constraint
implication =
    disjunction >>= \lhs ->
        (Connect Implies lhs <$> (stringTok "->" *> implication))
            <|> pure lhs

-- | One or more constraints joined with \/ (left-associative).
disjunction :: Parser Constraint
disjunction = chainl1 conjunction (Connect Or <$ stringTok "\\/")

-- | One or more constraints joined with /\ (left-associative).
conjunction :: Parser Constraint
conjunction = chainl1 negation (Connect And <$ stringTok "/\\")

-- | not c. Written like unary minus, so "not not c" is allowed.
negation :: Parser Constraint
negation = (Not <$> (keyword "not" *> negation)) <|> primary

-- | A macro call, a comparison, or a bracketed constraint. A comparison is
-- tried first so that (x + 1) = 2 is still read as a comparison.
primary :: Parser Constraint
primary =
    (AllDifferent <$> (stringTok "allDifferent" *> exprArgs))
        <|> (All <$> (stringTok "all" *> constraintArgs))
        <|> (Any <$> (stringTok "any" *> constraintArgs))
        <|> numericMacro
        <|> comparison
        <|> (charTok '(' *> constraintBody <* charTok ')')
  where
    numericMacro =
        NumMacroC <$> numMacro <*> exprArgs <*> compareOp <*> expr

-- | A whole word followed by spaces, so that "not" does not match the
-- start of a name such as "notes".
keyword :: String -> Parser String
keyword w = tok (string w <* wordEnd)

-- | Succeeds without consuming anything, but only if the next character
-- cannot continue an identifier.
wordEnd :: Parser ()
wordEnd =
    remaining >>= \rest -> case rest of
        c : _ | isAlphaNum c || c == '_' -> failed (UnexpectedChar c)
        _ -> pure ()

-- | constraint <body>;
constraintStmt :: Parser Constraint
constraintStmt = stringTok "constraint" *> constraintBody <* charTok ';'

-- | Integer range (lo..hi) or finite set ({a, b, c}).
domain :: Parser Domain
domain = setDomain <|> range
  where
    range = Range <$> expr <* stringTok ".." <*> expr
    setDomain =
        SetDomain
            <$> (charTok '{' *> (tok integer `sepBy` commaTok) <* charTok '}')

-- | int: <identifier> = <expression>;
constDecl :: Parser Declaration
constDecl =
    ConstantDeclaration
        <$> (stringTok "int" *> charTok ':' *> identifier <* charTok '=')
        <*> expr
        <* charTok ';'

-- | var <domain>: <identifier>;
varDecl :: Parser Declaration
varDecl =
    flip VariableDeclaration
        <$> (stringTok "var" *> domain <* charTok ':')
        <*> identifier
        <* charTok ';'

-- | array[1..<length>] of var <domain>: <identifier>;
arrayDecl :: Parser Declaration
arrayDecl =
    (\len dom name -> ArrayDeclaration name len dom)
        <$> ( stringTok "array"
                *> charTok '['
                *> stringTok "1"
                *> stringTok ".."
                *> expr
                <* charTok ']'
            )
        <*> (stringTok "of" *> stringTok "var" *> domain <* charTok ':')
        <*> identifier
        <* charTok ';'

-- | solve satisfy; | solve minimize <expr>; | solve maximize <expr>;
solveStmt :: Parser SolverGoal
solveStmt = stringTok "solve" *> goal <* charTok ';'
  where
    goal =
        (Satisfy <$ stringTok "satisfy")
            <|> (Minimize <$> (stringTok "minimize" *> expr))
            <|> (Maximize <$> (stringTok "maximize" *> expr))


-- | One top-level statement. Kept in source order so validation can check
-- that names are declared before they are used.
data Statement = Decl Declaration | Cons Constraint

-- | A declaration or a constraint.
statement :: Parser Statement
statement =
    (Decl <$> (constDecl <|> varDecl <|> arrayDecl))
        <|> (Cons <$> constraintStmt)

-- | The input that has not been read yet, without consuming any of it.
-- Used to remember where in the text a statement started.
remaining :: Parser String
remaining = Parser (\input -> Result input input)

-- | Run a parser and pair its result with the input it started on, so a
-- later error can point back to that place in the model.
located :: Parser a -> Parser (String, a)
located p = (,) <$> remaining <*> p

-- | A whole model: statements, exactly one solve directive, then EOF.
miniZincParser :: Parser ADT
miniZincParser = do
    stmts <- spaces *> many (located statement)
    (goalAt, goal) <- located solveStmt
    eof
    either (failed . UnexpectedString . snd) pure (validate stmts goalAt goal)

-- | Names declared so far: constants (with values), variables, and
-- arrays (with lengths).
data Scope = Scope
    { scopeConsts :: [(Identifier, Int)]
    , scopeVars :: [Identifier]
    , scopeArrays :: [(Identifier, Int)]
    }

-- | The names of the arrays declared so far.
arrayNames :: Scope -> [Identifier]
arrayNames = map fst . scopeArrays

-- | Every name declared so far.
knownNames :: Scope -> [Identifier]
knownNames sc = map fst (scopeConsts sc) ++ scopeVars sc ++ arrayNames sc

-- | Check every statement in order, then the solve directive. Each
-- statement comes with the input it started on, so a failure is returned
-- together with the place it happened.
validate
    :: [(String, Statement)]
    -> String
    -> SolverGoal
    -> Either (String, String) ADT
validate stmts goalAt goal =
    adt <$ (foldM checkAt (Scope [] [] []) stmts >>= checkGoalAt)
  where
    adt = ADT [d | (_, Decl d) <- stmts] [c | (_, Cons c) <- stmts] goal
    checkAt sc (at, stmt) = first ((,) at) (checkStatement sc stmt)
    checkGoalAt sc = first ((,) goalAt) (checkGoal sc goal)

-- | The value of an expression built only from declared constants.
constValue :: Scope -> String -> Expr -> Either String Int
constValue sc msg = maybe (Left msg) Right . evalConst (scopeConsts sc)

-- | Check one statement against the names declared before it.
checkStatement :: Scope -> Statement -> Either String Scope
checkStatement sc (Decl (ConstantDeclaration n e)) = do
    unusedName sc n
    v <- constValue sc ("Invalid constant: " ++ n) e
    pure sc {scopeConsts = (n, v) : scopeConsts sc}
checkStatement sc (Decl (VariableDeclaration n d)) = do
    unusedName sc n
    checkDomain sc d
    pure sc {scopeVars = n : scopeVars sc}
checkStatement sc (Decl (ArrayDeclaration n len d)) = do
    unusedName sc n
    size <- constValue sc "Array length must be a constant" len
    when (size < 1) (Left "Array length must be at least 1")
    checkDomain sc d
    pure sc {scopeArrays = (n, size) : scopeArrays sc}
checkStatement sc (Cons c) = sc <$ checkConstraint sc c

-- | Ranges need constant bounds with lo <= hi; sets need distinct values.
checkDomain :: Scope -> Domain -> Either String ()
checkDomain sc (Range lo hi) = do
    a <- constValue sc msg lo
    b <- constValue sc msg hi
    unless (a <= b) (Left "Empty range")
  where
    msg = "Range bounds must be constants declared earlier"
checkDomain _ (SetDomain vs) =
    unless (nub vs == vs) (Left "Duplicate value in set")

-- | Check the variables used by the solve directive.
checkGoal :: Scope -> SolverGoal -> Either String ()
checkGoal _ Satisfy = Right ()
checkGoal sc (Minimize e) = checkExpr sc e
checkGoal sc (Maximize e) = checkExpr sc e

-- | A new declaration must not reuse an existing name.
unusedName :: Scope -> Identifier -> Either String ()
unusedName sc n =
    when (n `elem` knownNames sc) (Left ("Duplicate identifier: " ++ n))

-- | Names must be declared; arrays must be indexed, and only arrays can be.
checkExpr :: Scope -> Expr -> Either String ()
checkExpr _ (IntLit _) = Right ()
checkExpr sc (Var x)
    | x `elem` arrayNames sc = Left ("Array used without index: " ++ x)
    | x `elem` knownNames sc = Right ()
    | otherwise = Left ("Undefined identifier: " ++ x)
checkExpr sc (Index a e)
    | a `elem` arrayNames sc = checkExpr sc e
    | otherwise = Left ("Not an array: " ++ a)
checkExpr sc (Neg a) = checkExpr sc a
checkExpr sc (BinOp _ a b) = checkExpr sc a *> checkExpr sc b

-- | Check a constraint, including the macros' array and generator forms.
checkConstraint :: Scope -> Constraint -> Either String ()
checkConstraint sc (Compare _ a b) = checkExpr sc a *> checkExpr sc b
checkConstraint sc (NumMacroC _ args _ e) =
    checkArgs checkExpr sc args *> checkExpr sc e
checkConstraint sc (All args) = checkArgs checkConstraint sc args
checkConstraint sc (Any args) = checkArgs checkConstraint sc args
checkConstraint sc (AllDifferent args) = checkArgs checkExpr sc args
checkConstraint sc (Not c) = checkConstraint sc c
checkConstraint sc (Connect _ a b) =
    checkConstraint sc a *> checkConstraint sc b

-- | Check macro arguments. A generator variable is in scope in its body
-- only, and its bounds must be constants.
checkArgs
    :: (Scope -> a -> Either String ())
    -> Scope
    -> MacroArgs a
    -> Either String ()
checkArgs check sc (Literal xs) = mapM_ (check sc) xs
checkArgs _ sc (ArrayArg a) =
    unless (a `elem` arrayNames sc) (Left ("Not an array: " ++ a))
checkArgs check sc (Generator i lo hi body) = do
    unusedName sc i
    _ <- constValue sc msg lo
    _ <- constValue sc msg hi
    check sc {scopeVars = i : scopeVars sc} body
  where
    msg = "Generator bounds must be constants declared earlier"

-- | Evaluate an expression that may only use already-declared constants.
evalConst :: [(Identifier, Int)] -> Expr -> Maybe Int
evalConst _ (IntLit n) = Just n
evalConst consts (Var x) = lookup x consts
evalConst _ (Index _ _) = Nothing
evalConst consts (Neg a) = negate <$> evalConst consts a
evalConst consts (BinOp op a b) = do
    x <- evalConst consts a
    y <- evalConst consts b
    applyArith op x y

-- | Apply an arithmetic operator. Nothing for division by zero or a
-- negative exponent. Division rounds down, so -7 / 3 is -3.
applyArith :: ArithOp -> Int -> Int -> Maybe Int
applyArith Add x y = Just (x + y)
applyArith Sub x y = Just (x - y)
applyArith Mul x y = Just (x * y)
applyArith Div x y = if y == 0 then Nothing else Just (x `div` y)
applyArith Pow x y = if y < 0 then Nothing else Just (x ^ y)

-------------------------------------------------------------------------------
-- Error messages with line and column numbers (Part E)
-------------------------------------------------------------------------------

-- | Parse a model. A model that is rejected comes back as a message that
-- says where in the text the problem is, and what it is.
--
-- >>> fmap solverGoal (parseModel "var 1..3: x;\nsolve satisfy;")
-- Right Satisfy
--
-- >>> parseModel "var 1..3: x;\nvar 1..3: x;\nsolve satisfy;"
-- Left "Line 2, column 1: Duplicate identifier: x (near: var 1..3: x;)"
--
-- >>> parseModel "var 1..3: x;\nconstraint y = 1;\nsolve satisfy;"
-- Left "Line 2, column 1: Undefined identifier: y (near: constraint y = 1;)"
--
-- >>> let where' = either (takeWhile (/= ':')) (const "ok") . parseModel
-- >>> where' "var 1..3 x;\nsolve satisfy;"
-- "Line 1, column 1"
--
-- >>> where' "var 1..3: x;"
-- "Line 1, column 13"
parseModel :: String -> Either String ADT
parseModel text = case parse miniZincParser text of
    Result _ adt -> Right adt
    Error _ -> Left (explainError text)

-- | The line and column (both counted from 1) of the place in the text
-- where the given unread input starts.
--
-- >>> position "ab\ncd" "d"
-- (2,2)
--
-- >>> position "ab\ncd" "ab\ncd"
-- (1,1)
--
-- >>> position "ab\ncd" ""
-- (2,3)
position :: String -> String -> (Int, Int)
position text unread = (1 + length (filter (== '\n') before), column)
  where
    before = take (length text - length unread) text
    column = 1 + length (takeWhile (/= '\n') (reverse before))

-- | A message for a problem found at the given unread input, e.g.
-- "Line 2, column 1: Empty range (near: var 5..1: x;)".
report :: String -> String -> String -> String
report text unread problem =
    "Line " ++ show line ++ ", column " ++ show col ++ ": " ++ problem ++ near
  where
    (line, col) = position text unread
    snippet = take 30 (takeWhile (/= '\n') unread)
    near
        | null snippet = " (at end of input)"
        | otherwise = " (near: " ++ snippet ++ ")"

-- | What a statement that starts with this keyword should look like.
statementForms :: [(String, String)]
statementForms =
    [ ("int", "int: <name> = <expression>;")
    , ("var", "var <domain>: <name>;")
    , ("array", "array[1..<length>] of var <domain>: <name>;")
    ,
        ( "constraint"
        , "constraint <expression> <comparison> <expression>; "
            ++ "(conditions can be joined with not, /\\, \\/ and ->)"
        )
    ,
        ( "solve"
        , "solve satisfy; or solve minimize <expression>; "
            ++ "or solve maximize <expression>;"
        )
    ]

-- | Explain why a model was rejected. The model is read again, one
-- statement at a time, to find the first thing that is wrong: a statement
-- that does not parse, text after the solve directive, or a statement that
-- breaks one of the rules checked by 'validate'.
explainError :: String -> String
explainError text = case parse (spaces *> many (located statement)) text of
    Error _ -> report text text "Invalid model"
    Result unread stmts -> case parse (located solveStmt) unread of
        Error _ -> report text unread (badStatement unread)
        Result after (goalAt, goal) -> case parse eof after of
            Error _ ->
                report text after "Unexpected text after the solve directive"
            Result _ _ ->
                either
                    (uncurry (report text))
                    (const "Invalid model")
                    (validate stmts goalAt goal)

-- | The problem with a statement that could not be parsed, and what the
-- statement should have looked like, going by the word it starts with.
badStatement :: String -> String
badStatement unread
    | null unread =
        "Missing solve directive. Expected: "
            ++ fromMaybe "" (lookup "solve" statementForms)
    | otherwise =
        maybe
            "Unexpected text. Expected a declaration, a constraint or solve"
            ("Invalid statement. Expected: " ++)
            (lookup (takeWhile isAlpha unread) statementForms)

-------------------------------------------------------------------------------
-- Solver
-------------------------------------------------------------------------------

-- | The result of evaluating something under a partial assignment.
-- 'Unknown' means a variable it needs has no value yet; 'Invalid' means
-- it can never be valid (division by zero, index out of bounds).
data Eval a = Known a | Unknown | Invalid
    deriving (Eq, Show)

instance Functor Eval where
    fmap :: (a -> b) -> Eval a -> Eval b
    fmap f (Known a) = Known (f a)
    fmap _ Unknown = Unknown
    fmap _ Invalid = Invalid

instance Applicative Eval where
    pure :: a -> Eval a
    pure = Known
    (<*>) :: Eval (a -> b) -> Eval a -> Eval b
    (<*>) = ap

-- | Chaining stops at the first thing that is not yet known or not valid.
instance Monad Eval where
    (>>=) :: Eval a -> (a -> Eval b) -> Eval b
    Known a >>= f = f a
    Unknown >>= _ = Unknown
    Invalid >>= _ = Invalid

-- | Values of the constants and variables assigned so far.
type Env = [(Identifier, Int)]

-- | What evaluation needs: the array lengths and the current values.
data Ctx = Ctx
    { arrayLens :: [(Identifier, Int)]
    , env :: Env
    }

-- | Give a name a value, e.g. a variable being assigned or a generator
-- variable.
bind :: Identifier -> Int -> Ctx -> Ctx
bind n v ctx = ctx {env = (n, v) : env ctx}

-- | Each array element is a variable named like q[1].
elementName :: Identifier -> Int -> Identifier
elementName a k = a ++ "[" ++ show k ++ "]"

-- | Evaluate an expression under the current assignment.
eval :: Ctx -> Expr -> Eval Int
eval _ (IntLit n) = Known n
eval ctx (Var x) = maybe Unknown Known (lookup x (env ctx))
eval ctx (Index a i) = eval ctx i >>= element
  where
    element k = case lookup a (arrayLens ctx) of
        Just len | 1 <= k && k <= len -> eval ctx (Var (elementName a k))
        _ -> Invalid
eval ctx (Neg a) = negate <$> eval ctx a
eval ctx (BinOp op a b) =
    eval ctx a >>= \x ->
        eval ctx b >>= maybe Invalid Known . applyArith op x

-- | Apply a comparison operator.
compareWith :: CompareOperator -> Int -> Int -> Bool
compareWith OpEq = (==)
compareWith OpNe = (/=)
compareWith OpLt = (<)
compareWith OpLe = (<=)
compareWith OpGt = (>)
compareWith OpGe = (>=)

-- | The value of each element a macro was given. The first function
-- evaluates one element; the second handles a bare array name.
elements
    :: (Ctx -> a -> Eval b)
    -> (Ctx -> Identifier -> [Eval b])
    -> Ctx
    -> MacroArgs a
    -> [Eval b]
elements f _ ctx (Literal xs) = map (f ctx) xs
elements _ arr ctx (ArrayArg q) = arr ctx q
elements f _ ctx (Generator i lo hi body) =
    case (eval ctx lo, eval ctx hi) of
        (Known a, Known b) -> [f (bind i k ctx) body | k <- [a .. b]]
        _ -> [Invalid]

-- | The values of an array's elements, in index order.
arrayValues :: Ctx -> Identifier -> [Eval Int]
arrayValues ctx q =
    [eval ctx (Index q (IntLit k)) | k <- [1 .. len]]
  where
    len = fromMaybe 0 (lookup q (arrayLens ctx))

-- | Elements of sum/min/max/allDifferent.
exprElements :: Ctx -> MacroArgs Expr -> [Eval Int]
exprElements = elements eval arrayValues

-- | Elements of all/any. A bare array name has no meaning here.
constraintElements :: Ctx -> MacroArgs Constraint -> [Eval Bool]
constraintElements = elements evalConstraint (\_ _ -> [Invalid])

-- | Combine the results of all/any. Invalid beats everything; then the
-- decisive value (False for all, True for any) ends it even if some
-- elements are still unknown.
combine :: Bool -> [Eval Bool] -> Eval Bool
combine decisive rs
    | Invalid `elem` rs = Invalid
    | Known decisive `elem` rs = Known decisive
    | Unknown `elem` rs = Unknown
    | otherwise = Known (not decisive)

-- | Elements that are already known must be distinct, even if others
-- are not known yet, so clashes are found as early as possible.
allDifferent :: [Eval Int] -> Eval Bool
allDifferent rs
    | Invalid `elem` rs = Invalid
    | nub seen /= seen = Known False
    | Unknown `elem` rs = Unknown
    | otherwise = Known True
  where
    seen = [v | Known v <- rs]

-- | Sum, minimum or maximum. The minimum of nothing is invalid.
aggregate :: NumMacro -> [Int] -> Eval Int
aggregate Sum xs = Known (sum xs)
aggregate _ [] = Invalid
aggregate Min xs = Known (minimum xs)
aggregate Max xs = Known (maximum xs)

-- | Evaluate a constraint under the current (possibly partial) assignment.
evalConstraint :: Ctx -> Constraint -> Eval Bool
evalConstraint ctx (Compare op a b) =
    compareWith op <$> eval ctx a <*> eval ctx b
evalConstraint ctx (NumMacroC m args op e) = do
    xs <- sequenceA (exprElements ctx args)
    total <- aggregate m xs
    compareWith op total <$> eval ctx e
evalConstraint ctx (All args) = combine False (constraintElements ctx args)
evalConstraint ctx (Any args) = combine True (constraintElements ctx args)
evalConstraint ctx (AllDifferent args) = allDifferent (exprElements ctx args)
evalConstraint ctx (Not c) = not <$> evalConstraint ctx c
evalConstraint ctx (Connect op a b) =
    connect op (evalConstraint ctx a) (evalConstraint ctx b)

-- | Part E. Generated with Claude (Anthropic). Join two results with
-- /\, \/ or ->. This reuses 'combine', so a decisive side (False for /\,
-- True for \/) settles the result even when the other side is unknown, and
-- an invalid side still wins. That is what lets the search stop early.
-- a -> b is the same as (not a) \/ b.
connect :: Connective -> Eval Bool -> Eval Bool -> Eval Bool
connect And a b = combine False [a, b]
connect Or a b = combine True [a, b]
connect Implies a b = connect Or (not <$> a) b

-- | A constraint rules the assignment out if it is false or invalid. One
-- that cannot be decided yet does not.
rejects :: Eval Bool -> Bool
rejects Unknown = False
rejects (Known b) = not b
rejects Invalid = True

-- | The variables to search over, each with the values it may take.
type Vars = [(Identifier, [Int])]

-- | The values a domain allows.
domainValues :: Ctx -> Domain -> Maybe [Int]
domainValues ctx (Range lo hi) = do
    a <- known (eval ctx lo)
    b <- known (eval ctx hi)
    pure [a .. b]
domainValues _ (SetDomain vs) = Just vs

-- | 'Just' a value that is known.
known :: Eval a -> Maybe a
known (Known a) = Just a
known _ = Nothing

-- | Process one declaration: constants and array lengths go into the
-- context, variables (one per array element) go into the search list.
declare :: (Ctx, Vars) -> Declaration -> Maybe (Ctx, Vars)
declare (ctx, vs) (ConstantDeclaration n e) =
    (\v -> (bind n v ctx, vs)) <$> known (eval ctx e)
declare (ctx, vs) (VariableDeclaration n d) =
    (\vals -> (ctx, vs ++ [(n, vals)])) <$> domainValues ctx d
declare (ctx, vs) (ArrayDeclaration n len d) = do
    size <- known (eval ctx len)
    vals <- domainValues ctx d
    let items = [(elementName n k, vals) | k <- [1 .. size]]
    pure (ctx {arrayLens = (n, size) : arrayLens ctx}, vs ++ items)

-- | Backtracking search. The constraints are checked at every node, so a
-- partial assignment that already breaks one is abandoned at once. Every
-- solution is returned, lazily, as the full environment.
search :: Ctx -> [Constraint] -> Vars -> [Env]
search ctx cs vs
    | any (rejects . evalConstraint ctx) cs = []
    | otherwise = case vs of
        [] -> [env ctx]
        (v, vals) : rest ->
            concatMap (\x -> search (bind v x ctx) cs rest) vals

-- Parts B and E. Generated with Claude (Anthropic): branch and bound,
-- from 'Interval' down to 'solveProblem'.

-- | The smallest and largest value something can still take.
type Interval = (Int, Int)

-- | The smallest and largest of a non-empty list.
hull :: [Int] -> Interval
hull xs = (minimum xs, maximum xs)

-- | An interval covering the values a domain allows.
domainBounds :: [Int] -> Maybe Interval
domainBounds [] = Nothing
domainBounds vals = Just (hull vals)

-- | Apply a function to every pair of end points of two intervals. For
-- + - * and / the extreme results always happen at end points.
corners :: (Int -> Int -> a) -> Interval -> Interval -> [a]
corners f (a, b) (c, d) = f <$> [a, b] <*> [c, d]

-- | Bounds of a variable: its value if it is assigned, otherwise the
-- values its domain still allows.
varBounds :: Ctx -> Vars -> Identifier -> Maybe Interval
varBounds ctx vs x = case lookup x (env ctx) of
    Just v -> Just (v, v)
    Nothing -> lookup x vs >>= domainBounds

-- | Bounds of an operation, given bounds of its two operands. 'Nothing'
-- when no useful bound is known (powers, or a divisor that could be 0).
combineBounds :: ArithOp -> Interval -> Interval -> Maybe Interval
combineBounds Add (a, b) (c, d) = Just (a + c, b + d)
combineBounds Sub (a, b) (c, d) = Just (a - d, b - c)
combineBounds Mul x y = Just (hull (corners (*) x y))
combineBounds Div x y@(c, d)
    | c <= 0 && 0 <= d = Nothing
    | otherwise = hull <$> sequenceA (corners (applyArith Div) x y)
combineBounds Pow _ _ = Nothing

-- | The smallest and largest value an expression can still take, given
-- the values assigned so far and the domains of the variables that are
-- not assigned yet.
exprBounds :: Ctx -> Vars -> Expr -> Maybe Interval
exprBounds _ _ (IntLit n) = Just (n, n)
exprBounds ctx vs (Var x) = varBounds ctx vs x
exprBounds ctx vs (Index a i) = case eval ctx i of
    Known k -> varBounds ctx vs (elementName a k)
    _ -> Nothing
exprBounds ctx vs (Neg a) =
    (\(lo, hi) -> (negate hi, negate lo)) <$> exprBounds ctx vs a
exprBounds ctx vs (BinOp op a b) =
    exprBounds ctx vs a >>= \x ->
        exprBounds ctx vs b >>= combineBounds op x

-- | The best solution found so far: its objective value and its values.
type Best = Maybe (Int, Env)

-- | Branch and bound. Finds the solution with the smallest objective.
-- A branch is abandoned when a constraint is already broken, or when even
-- the smallest objective it could still reach is no better than the best
-- solution found so far.
minimiseBy :: Expr -> [Constraint] -> Ctx -> Vars -> Best -> Best
minimiseBy obj cs ctx vs best
    | any (rejects . evalConstraint ctx) cs || cannotImprove = best
    | otherwise = case vs of
        [] -> leaf
        (v, vals) : rest ->
            foldl (\b x -> minimiseBy obj cs (bind v x ctx) rest b) best vals
  where
    cannotImprove = case (best, exprBounds ctx vs obj) of
        (Just (b, _), Just (lo, _)) -> lo >= b
        _ -> False
    leaf = case eval ctx obj of
        Known v | maybe True ((v <) . fst) best -> Just (v, env ctx)
        _ -> best

-- | Solve a model: the first solution for satisfy, the best one for
-- minimize or maximize (maximizing e is minimizing -e). Constants are
-- left out of the answer.
solveProblem :: ADT -> Maybe [(String, Int)]
solveProblem adt = do
    (ctx, vs) <- foldM declare (Ctx [] [], []) (declarations adt)
    let cs = constraints adt
        names = map fst vs
        optimal e = snd <$> minimiseBy e cs ctx vs Nothing
        chosen = case solverGoal adt of
            Satisfy -> listToMaybe (search ctx cs vs)
            Minimize e -> optimal e
            Maximize e -> optimal (Neg e)
    sol <- chosen
    pure (reverse [(n, v) | (n, v) <- sol, n `elem` names])

getTime :: IO String
getTime = formatTime defaultTimeLocale "%Y-%m-%dT%H-%M-%S" <$> getCurrentTime

-------------------------------------------------------------------------------
-- Saving
-------------------------------------------------------------------------------

-- | The text of a saved solution: a comment with the time it was
-- generated, a blank line, then one "name = value;" line per variable.
--
-- >>> putStr (solutionFile "2026-09-18T06-05-58" [("x", 1), ("y", 2)])
-- -- Generated: 2026-09-18T06-05-58
-- <BLANKLINE>
-- x = 1;
-- y = 2;
solutionFile :: String -> [(String, Int)] -> String
solutionFile time solution =
    unlines (("-- Generated: " ++ time) : "" : map assignment solution)
  where
    assignment (name, value) = name ++ " = " ++ show value ++ ";"