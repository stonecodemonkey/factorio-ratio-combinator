# Ratio's lexer, parser and syntax tree

For mod authors who want to read Ratio scripts as data, for example to translate them to another language. The [remote interface](remote-interface.md) gives you a script's text. This page describes how to turn that text into a tree with Ratio's own lexer and parser, and every kind of node in that tree.

The [manual](manual.md) describes what each part of the language means. This page describes only the shape of the data.

## Contents

1. [Using the lexer and parser](#1-using-the-lexer-and-parser)
2. [Tokens](#2-tokens)
3. [The tree](#3-the-tree)
4. [Statements](#4-statements)
5. [Expressions](#5-expressions)
6. [Precedence](#6-precedence)
7. [Walking the tree](#7-walking-the-tree)
8. [What the parser doesn't check](#8-what-the-parser-doesnt-check)
9. [Stability](#9-stability)

---

## 1. Using the lexer and parser

Both files are plain Lua with no game calls and no `require`s, so they run in any mod's control stage, or outside the game:

| File | Function | Does |
| --- | --- | --- |
| `ratio/lexer.lua` | `lex(source)` | Text to a token array |
| `ratio/parser.lua` | `parse(tokens)` | Token array to a tree |

Load them from Ratio, with Ratio as an optional dependency:

```lua
local lexer  = require("__ratio-combinator__/ratio/lexer")
local parser = require("__ratio-combinator__/ratio/parser")

local function parse(source)
  local ok, result = pcall(function() return parser.parse(lexer.lex(source)) end)
  if ok then return result end
  return nil, result   -- { line = 3, col = 12, msg = "expected ')' but found the end of the line" }
end
```

Ratio is MIT-licensed, so you can also copy the two files into your mod. Your mod then works without Ratio, but it won't pick up syntax added in later versions.

**Errors** are raised, not returned. An error is a table `{ line, col, msg }`, with `line` and `col` counted from 1. Any other kind of error is a bug in Ratio.

**Limits.** Ratio refuses scripts over 8 KiB or 200 lines before lexing them. The lexer and parser themselves have no limits.

## 2. Tokens

`lex` returns an array of tables. Every token has `k` (its kind), `line` and `col`.

| `k` | Other fields | Example |
| --- | --- | --- |
| `NUM` | `v` (number), `dim`, `text` (as written) | `2k`, `1.5`, `30s`, `5/min` |
| `SIG` | `name`, `kind` (or nil), `quality` (or nil), `text` | `#iron-plate`, `#fluid:water`, `#iron-plate@rare` |
| `STR` | `v` (the text, `\"` already turned into `"`) | `"Iron plates"` |
| `KW` | `v` (the word) | `let`, `where`, `red_in`, `epic` |
| `IDENT` | `v` (the name) | `chest`, `rate`, `fn` |
| `OP` | `v` (the operator) | `+`, `==`, `:=`, `(` |
| `NEWLINE` | | the end of a logical line |
| `INDENT`, `DEDENT` | | a block opens or closes |
| `EOF` | | always the last token |

**Numbers** are converted by the lexer, and `dim` says what the number measures:

| `dim` | Means | `v` holds | Examples |
| --- | --- | --- | --- |
| `n` | A plain number | the value; `k`, `M` and `G` multiply by 1,000, 1,000,000 and 1,000,000,000 | `2k` is 2000 |
| `t` | A time | ticks | `1min` is 3600, `30s` is 1800, `5t` is 5 |
| `r` | A rate | per tick | `5/s` is 5/60 |

`_` is allowed between digits and ignored: `10_000`.

**Signals.** `#iron-plate` has `kind` nil: the name alone doesn't say whether it's an item, fluid or virtual signal, and Ratio looks it up in the game's prototypes. With a prefix, `kind` is one of `item`, `fluid`, `virtual`, `recipe`, `entity`, `location`, `asteroid` or `quality`. `quality` nil means normal quality.

**Keywords** (`KW`): `input const let mem out request show alert warn when every if then else and or not where each by in true false none it sig red green red_in green_in both_in normal uncommon rare epic legendary`.

`fn` and `return` are `IDENT` tokens, not keywords. They mean something only at the start of a line, so older scripts that use them as names still work.

**Lines and blocks.** The lexer applies the off-side rule, as Python does:

- Comments start with `--` and run to the end of the line. Blank lines and comments produce no tokens.
- A line joins the one above it (no `NEWLINE` between them) while a bracket `( [ {` is open, or when it starts with `where`, `each`, `by`, `and`, `or`, `then` or `else`.
- A line indented deeper than the one above gives an `INDENT`. Going back out gives one `DEDENT` for each block closed. Tabs are an error.

## 3. The tree

`parse` returns one table:

```lua
{ stmts = { statement, statement, ... } }
```

Every node is a table with these fields, plus its own fields from the tables below:

| Field | Holds |
| --- | --- |
| `k` | The kind of node, a string |
| `line`, `col` | Where it is in the source |

For a statement, `line` and `col` point at its first word. For an expression, they point at the token that made the node, which for an operator is the operator itself (see [Precedence](#6-precedence)).

Brackets leave no node: `(a + b)` gives the same `bin` node as `a + b`.

**An example.** This script:

```ratio
input chest = red_in
let short = 2k - chest where it > 0
out green short each 1 when short[#iron-plate@rare] > 0
```

parses to:

```lua
{ stmts = {
  { k = "input", name = "chest", port = "red" },
  { k = "let", name = "short",
    expr = { k = "clause", op = "where",
      a    = { k = "bin", op = "-",
               a = { k = "num", v = 2000, dim = "n" },
               b = { k = "name", name = "chest" } },
      body = { k = "cmp", op = ">",
               a = { k = "it" },
               b = { k = "num", v = 0, dim = "n" } } } },
  { k = "out", colour = "green",
    expr  = { k = "clause", op = "each",
              a = { k = "name", name = "short" },
              body = { k = "num", v = 1, dim = "n" } },
    guard = { k = "cmp", op = ">",
              a = { k = "index",
                    a = { k = "name", name = "short" },
                    i = { k = "sig", name = "iron-plate", quality = "rare", text = "#iron-plate@rare" } },
              b = { k = "num", v = 0, dim = "n" } } },
} }
```

(`line` and `col` left out.)

## 4. Statements

A field marked *opt* may be nil.

| `k` | Fields | Source |
| --- | --- | --- |
| `input` | `name`, `port`: `"red"`, `"green"` or `"both"` | `input chest = red_in` |
| `const` | `name`, `expr` | `const low = 200` |
| `let` | `name`, `expr` | `let short = low - chest` |
| `mem` | `name`, `expr` (the starting value) | `mem count = 0` |
| `update` | `name`, `op`: `":="`, `"+="` or `"-="`, `expr`, `guard` *opt* | `count += 1 when rose(on)` |
| `out` | `colour` *opt*: `"red"` or `"green"`, nil for both wires; `sig` *opt*: a `sig` node; `expr`; `guard` *opt* | `out green #A = 1`, `out short` |
| `show` | `label` (the text); `label_tok` (its `STR` token); `exprs` *opt*: an array of expressions; `expr` *opt*: the same as `exprs[1]`; `guard` *opt* | `show "Iron" c[#iron-plate]` |
| `alert` | `level`: `"alert"` or `"warn"`; `label`; `guard` *opt* | `warn "Low" when x < 5` |
| `request` | `expr`, `guard` *opt* | Always refused by Ratio's checker; it exists only to give a helpful error |
| `when` | `cond`, `body`: an array of statements | `when on:` and an indented block |
| `every` | `period` (an expression), `body`: an array of statements | `every 1s:` and an indented block |
| `fn` | `name`; `params`: an array of `{ name, line, col }`; `lets`: an array of `let` nodes; `body` (the value it returns); `last_line` | see below |

**Notes**

- `guard` is the expression after `when` at the end of a line. The statement does its work only on ticks when the guard is true.
- `out` without `sig` sends a bundle (`out short`). With `sig`, it sends one signal (`out #A = x`).
- `show` without `exprs` is a heading. A label with `{}` places, such as `"{}  {}"`, takes one value from `exprs` for each place, in order; `{1}`, `{2}` pick a value by position.
- **Where statements may appear:**
  - At the top level, anything.
  - In an `every` body: `let`, `update`, `out`, `show`, `alert`, `when`.
  - `every` only at the top level, never inside a `when` or another `every`.
  - In a `when` body: `update`, `out`, `show`, `alert`, `when`.
  - `fn` only at the top level.
- **Functions** have two forms. Both give a `fn` node; the one-line form has an empty `lets`.

  ```ratio
  fn spare(stock, item, keep) = max(stock[item] - keep, 0)

  fn km_left(done, total):
      let left = total - done
      return max(left, 0)
  ```

## 5. Expressions

**Leaves**

| `k` | Fields | Source |
| --- | --- | --- |
| `num` | `v`, `dim` (as in [Tokens](#2-tokens)) | `2k`, `1min`, `5/s` |
| `sig` | `name`, `kind` *opt*, `quality` *opt*, `text` | `#iron-plate@epic` |
| `qual` | `name`: one of the five tiers | `epic` |
| `bool` | `v`: true or false | `true` |
| `none` | | `none` |
| `it` | | `it`, the value of the current entry inside `where`, `each` or `by` |
| `sigvar` | | `sig`, the signal of the current entry |
| `port` | `port`: `"red"`, `"green"` or `"both"` | `red_in` used directly in an expression |
| `name` | `name` | `chest`, `now`, `logistics` |
| `str` | `v` | A quoted text, only allowed as a function argument |

**Compound nodes**

| `k` | Fields | Source |
| --- | --- | --- |
| `bundle` | `entries`: an array of `{ key, val }`, both expressions | `{#iron-plate: 2k, #coal: 500}` |
| `call` | `name`; `args`: an array of expressions; `named`: a table from argument name to expression | `top(c, 3)`, `quality_odds(0.248, from: epic)` |
| `index` | `a` (the bundle), `i` (the key) | `c[#iron-plate]` |
| `prop` | `a`, `name` (the property) | `logistics.contents`, `sig.quality`, `a1.quality` |
| `un` | `op`: `"-"` or `"not"`, `a` | `-x`, `not done` |
| `bin` | `op`: `^ * / % + -`, `and` or `or`; `a`; `b` | `a * 2` |
| `cmp` | `op`: `== != < <= > >=`, `a`, `b` | `x > 5` |
| `chain` | `ops`: an array of operators; `items`: an array with one more expression than `ops` | `0 < x <= 10` means `0 < x and x <= 10` |
| `conv` | `a`; `unit`: `"t"`, `"s"`, `"min"` or `"h"`; `per`: true for a rate | `t in s`, `r in /min` |
| `if` | `c`, `a` (then), `b` (else) | `if x > 0 then 1 else 0`; `else` is required |
| `clause` | `op`: `"where"`, `"each"` or `"by"`; `a` (the bundle); `body` | `c where it > 0`, `c each 1`, `c by sig.base` |

**Names.** A `name` can be any of these, and only the context tells them apart:

- The script's own `input`, `const`, `let` or `mem` names. `let` lines may come in any order.
- A parameter or block `let` inside a `fn`.
- A built-in global: `now`, `tick`, `here`, `best_quality`, `platform`, `logistics`, `silo`, `trains`, `wagon`, `daylight`. Most of these are records, read with `prop`, as in `logistics.contents`.

A `call`'s `name` is either one of the script's own functions or a built-in such as `max`, `rate`, `top` or `argmax`. Ratio's [manual](manual.md) lists every built-in, and `ratio/builtins.lua` holds their names.

## 6. Precedence

From the loosest binding to the tightest:

| Level | Operators | Grouping | Node |
| --- | --- | --- | --- |
| 1 | `where`, `each`, `by` | left to right | `clause` |
| 2 | `if ... then ... else ...` | the `else` branch can be another `if` | `if` |
| 3 | `or` | left | `bin` |
| 4 | `and` | left | `bin` |
| 5 | `not` | prefix | `un` |
| 6 | `== != < <= > >=` | two or more make a `chain` | `cmp`, `chain` |
| 7 | `in` | at most one | `conv` |
| 8 | `+ -` | left | `bin` |
| 9 | `* / %` | left | `bin` |
| 10 | `-` | prefix | `un` |
| 11 | `^` | right | `bin` |
| 12 | `[...]`, `.name`, calls | left | `index`, `prop`, `call` |

Because `where` binds loosest, `low - chest where it > 0` means `(low - chest) where (it > 0)`. Inside the body, `it` and `sig` refer to each entry of the bundle on the left. A body can itself hold a `where`, so clauses nest.

`-x ^ 2` is `-(x ^ 2)`.

The `line` and `col` of `bin`, `clause`, `conv`, `index` and `prop` point at the operator: the `+`, the `where`, the `in`, the `[` or the `.`. Those of `cmp` and `chain` point at the left-hand value.

## 7. Walking the tree

This function visits every expression below a statement in source order. It is the same walk Ratio uses internally:

```lua
local function each_child(n, f)
  local k = n.k
  if k == "un" or k == "conv" or k == "prop" then f(n.a)
  elseif k == "bin" or k == "cmp" then f(n.a); f(n.b)
  elseif k == "index" then f(n.a); f(n.i)
  elseif k == "clause" then f(n.a); f(n.body)
  elseif k == "if" then f(n.c); f(n.a); f(n.b)
  elseif k == "chain" then for _, e in ipairs(n.items) do f(e) end
  elseif k == "call" then
    for _, e in ipairs(n.args) do f(e) end
    local keys = {}
    for key in pairs(n.named) do keys[#keys + 1] = key end
    table.sort(keys)                                  -- pairs() order isn't fixed
    for _, key in ipairs(keys) do f(n.named[key]) end
  elseif k == "bundle" then
    for _, e in ipairs(n.entries) do f(e.key); f(e.val) end
  end
end

-- The expressions a statement holds directly.
local function statement_exprs(s, f)
  for _, key in ipairs({ "period", "cond", "expr", "guard" }) do
    if s[key] and not (key == "expr" and s.exprs) then f(s[key]) end
  end
  if s.exprs then for _, e in ipairs(s.exprs) do f(e) end end
  if s.sig then f(s.sig) end
  if s.lets then for _, l in ipairs(s.lets) do f(l.expr) end end
  if s.k == "fn" then f(s.body) end
end

local function walk_statements(stmts, visit)
  for _, s in ipairs(stmts) do
    visit(s)
    if s.body and (s.k == "when" or s.k == "every") then
      walk_statements(s.body, visit)
    end
  end
end
```

For example, to list every function a script calls, built-in or its own:

```lua
local function calls(tree)
  local found = {}
  local function expr(n)
    if n.k == "call" then found[n.name] = true end
    each_child(n, expr)
  end
  walk_statements(tree.stmts, function(s) statement_exprs(s, expr) end)
  return found
end
```

Two things to watch for:

- On a `show`, `expr` is the same table as `exprs[1]`. Visit one or the other, or you'll see the first value twice.
- On a `fn`, `body` is an expression, but on `when` and `every` it's an array of statements.

## 8. What the parser doesn't check

The parser only checks the grammar. A tree can parse and still be refused by Ratio's checker, which runs next. The checker finds, among other things:

- names that aren't defined, or are defined twice
- a `let` that depends on itself
- wrong types, such as a number where a bundle is needed, or a time added to a plain number
- unknown signals, qualities, built-ins and record properties
- a built-in called with the wrong arguments
- `out` on a billboard, any `request`, and `every` periods outside 2t to 1h

To find out whether a script is valid, use the `status` from the remote interface: `"error"` means Ratio refused it. A translator can trust that a script with any other status passed these checks.

The checker also adds its own fields to the nodes and expands `fn` calls into their bodies. That work is internal and isn't covered here: walk the tree straight from `parse`.

## 9. Stability

The token and node shapes on this page follow the same promise as the language: a script that works keeps working, and keeps the same tree.

- New syntax adds new node kinds, or new optional fields on existing ones. Code that reaches a `k` it doesn't know should report the script as not translatable, rather than guess.
- Existing kinds and fields keep their names and meanings.
- Error messages may change wording. Don't match on `msg`.
