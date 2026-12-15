#set page(paper: "a4", margin: 2.2cm)
#set text(size: 10.5pt)
#set par(justify: true)
#show raw.where(block: false): box.with(fill: luma(240), inset: (x: 2pt), outset: (y: 3pt), radius: 2pt)
#set table(stroke: 0.5pt + luma(180))
#show table.cell.where(y: 0): strong

= Scope and method

I inventoried every variant constructor declared in `compiler/src/CIL/*.mli` (185 generated
modules, 1 746 constructors) and in the hand-written `compiler/src/*.ml{,i}` (410 constructors),
then scanned the 71 `.ml` + 59 `.mli` hand-written files for every occurrence, resolving module
aliases (`module W = Wsize`, ...) and recording whether the defining module is `open`ed in that
file. Scripts are in the session scratchpad.

Caveats: the parser is heuristic (comments and string literals stripped, polymorphic variants
excluded --- `syntax.ml` uses those exclusively, so the parser AST does not take part in this
question); `Datatypes.nat`'s `O`/`S` collide with `Map.S`/`Set.S` and are excluded from the counts.

*Headline:* 5 074 constructor occurrences, 829 qualified (16 %) / 4 245 unqualified (84 %).
Restricted to constructors that come from the extracted Rocq code: 1 679 occurrences,
*532 qualified (32 %) / 1 147 unqualified (68 %)*.

= Four mechanisms are in play

+ *`open M` at the top of the file* → everything unqualified. 32 of the 185 extracted modules are
  opened somewhere.
+ *Re-export*: `prog.ml` does `include CoreIdent` and `prog.mli` exposes `module E = Expr`, so the
  49 files that `open Prog` get `CoreIdent`'s constructors bare and `Expr`'s under `E.`
  (114 bare `CoreIdent` uses vs 2 qualified).
+ *Shadowing*: `prog.ml` re-declares the AST (`gexpr`, `glval`, `ginstr_r`) with the same
  constructor names as `Expr` (`Pvar`, `Pget`, `Cassgn`, ...). 1 122 occurrences of such names:
  1 020 bare (= the OCaml AST), 55 `Expr.`, 47 `Prog.`.
+ *Type-directed disambiguation with no `open` at all.* `dune printenv` gives
  `-w @1..3@5..28@30..39@43@46..47@49..57@61..62@67@69-40`: warning 40 is explicitly off and 41/42
  are not in any enabled range. So `compile.ml:206` can write `RAstack (...)` with no `open Expr`
  and no warning. *39 (file, module) pairs rely on this.*

= Per-module picture (extracted modules)

#table(
  columns: (1fr, auto, auto, auto, auto),
  align: (left, right, right, right, right),
  table.header([Module], [qual], [unqual], [files], [opened in]),
  [`Arch_decl`], [0], [137], [6], [6],
  [`Operators`], [1], [355], [11], [7],
  [`X86_decl`, `Arm_decl`, `Arm_instr_decl`, `Armv8a_*`, `Riscv_*`, `Linear`, `Label`, `Fexpr`, `Values`], [0--3], [2--45], [1--3], [all/most],
  [`Wsize`], [*229*], [*267*], [28], [11],
  [`Expr`], [59], [55], [16], [1],
  [`Sopn`], [39], [84], [13], [1],
  [`Pseudo_operator`], [15], [15], [7], [1],
  [`Datatypes`], [31], [26], [15], [0],
  [`Utils0`], [24], [25], [11], [1],
  [`Stack_alloc`], [3], [18], [3], [1],
  [`Slh_ops`], [1], [14], [3], [0],
  [`Memory_model`], [1], [15], [5], [1],
  [`Warray_`], [23], [4], [8], [1],
  [`Type`], [18], [6], [5], [1],
  [`Compiler`], [37], [0], [3], [0],
  [`Compiler_util`], [19], [6], [2], [0],
  [`BinNums`], [12], [4], [2], [0],
  [`Global`], [10], [0], [4], [0],
  [`Syscall_t` (hand-written)], [8], [1], [8], [0],
  [`FInfo` (hand-written)], [7], [43], [10], [0],
)

The 166 (file, module) pairs split as:

#table(
  columns: (1fr, auto),
  align: (left, right),
  table.header([], [count]),
  [qualified only, module not opened], [58],
  [unqualified only, module opened], [43],
  [unqualified only, *module not opened* (warning 40 off)], [39],
  [*mixed in the same file*], [26 (23 without `open`, 3 with)],
)

= The tendency

*The `open` decision is per #emph[file], not per type, and it is reliable: once a file opens a
module, 43 of 46 pairs never qualify it again.* All the inconsistency sits in files that do
#emph[not] open the module --- there, 58 pairs qualify, 39 don't, and 23 do both.

Three file "worlds" explain most of the pattern:

- *Printers and architecture descriptions* (`pp_x86.ml`, `pp_arm_m4.ml`, `pp_riscv.ml`,
  `*_arch_full.ml`, `printLinear.ml`, `printFexpr.ml`) open the `arch_decl`/`*_decl`/`Linear`
  family and never qualify.
- *Passes over the OCaml AST* (`alias.ml`, `regalloc.ml`, `subst.ml`, ...) open `Prog`, `Utils`,
  often `Wsize`/`Operators`, and qualify extracted leaf modules.
- *Files written in the extracted world* (`conv.ml`, `evaluator.ml`, `stackAlloc.ml`, `compile.ml`)
  go either way; `evaluator.ml` is the only file opening `Expr`, `Type`, `Utils0`, `Warray_`
  wholesale.

Secondary (weak) tendency: usage density. For a (file, module) pair used once, 54 % of references
are qualified; used 2--3 times, 53 %; more than 10 times, 29 %. Constructors with a
self-documenting prefix (`AT_none`, `RAstack`, `SLHinit`, `SavedStackReg`, `U64`) drift to bare;
generically named ones (`Ok`/`Error`, `Lt`/`Gt`/`Eq`, `Aligned`) stay qualified.

= Inconsistency hot spots

- `src/pretyping.ml` spells the #emph[same] `Wsize` constructors three ways: `W.Signed` (197 uses
  via the local alias), `Wsize.Signed` (`:1764`--`:1773`), bare `Signed` (`:1166`--`:1169`). Same
  file, same type, same line kind (`CF_LT ...`).
- `src/varalloc.ml`: `Datatypes.Lt | Datatypes.Eq | Datatypes.Gt` at `:140`--`:142`, bare
  `Lt | Eq | Gt` at `:369`--`:371`.
- `src/stackAlloc.ml`: bare `SavedStackNone` at `:169`, `Expr.SavedStackReg/Stk/None` at
  `:473`--`:475`.
- `src/alias.ml:273`--`274`, the case you spotted: `Sopn.Oslh (SLHprotect_ptr_fail _)` qualifies
  the outer constructor but not the inner `Slh_ops` one, while the next line qualifies both ---
  `Sopn.Opseudo_op (Pseudo_operator.Oswap _)`. The same file writes `Sub of Wsize.wsize` at `:15`
  although it does `open Wsize` at `:4`.
- `Syscall_t.RandomBytes` in 7 files, bare `RandomBytes` in `ct_checker_forward.ml`.
- Alias spellings are per-file inventions: `L = Location` ×9, `W = Wsize` ×6, `T = Type` ×5,
  `E = Expr` ×5, `S = Syntax` ×4, `A = Annotations` ×3, `P = Prog` ×2, and `C = Expr` ×1 --- so
  `Expr` is reachable as `Expr`, `E` #emph[and] `C`.
- 9 of the 17 files that `open Wsize` still write `Wsize.` somewhere.

= Proposed convention

+ *One spelling per module per file.* A file either `open`s a module --- and then never qualifies
  it, constructors #emph[and] record labels #emph[and] type names --- or never opens it and
  qualifies every reference. This single rule resolves all 26 mixed pairs and is the one the
  codebase already follows 93 % of the time wherever an `open` exists.

+ *Make it checkable: `src/dune` carries `-w -9+40`.* Warning 40 (`name-out-of-scope`) turns
  "constructor, record label or type name of a module I did not open" into a diagnostic instead of
  an invisible convention. This is what previously let the no-`open` pairs drift, and it is the
  rule's only enforcement mechanism: the warning text ends with #emph[will not be selected if the
  type becomes unknown], which is exactly the fragility at stake.

+ *Which modules may be opened* --- the vocabulary a file is #emph[written in], never a module it
  merely touches:
  - always: `Utils`, and `Prog` for OCaml-AST code;
  - the architecture family (`Arch_decl`, `X86_decl`, `Arm_decl`, `Arm_instr_decl`, `Armv8a_*`,
    `Riscv_*`, `Linear`, `Label`, `Fexpr`) in printers and `*_arch_full.ml`;
  - `Wsize` and `Operators`, pervasive leaf vocabularies (`U64`, `Signed`, `Oadd`);
  - `Pseudo_operator` and `Slh_ops` in the files that rewrite or classify those operators. Their
    59 exported names collide with nothing exported by `Utils`, `Prog`, `Wsize`, `Operators`,
    `PrintCommon`, `Annotations` or `Architecture` --- only the inert `__ = Obj.t` alias that every
    extracted module carries.
  - everything else is qualified: `Sopn`, `Syscall_t`, `Warray_`, `Memory_model`, `Stack_alloc`,
    `Global`, `Compiler`, `Compiler_util`, `Datatypes`, `BinNums`, `Utils0`, `FInfo`, `Varalloc`,
    `Alias`, `Regalloc`. These appear a handful of times per file and their names (`Ok`, `Lt`,
    `Aligned`, `Ospill`) carry no context.

+ *An `open` is only admissible if it shadows nothing the file uses.* `open` is not free: adding
  `open Arch_decl` to `regalloc.ml` shadows `Sopn`'s `ADExplicit`/`ADImplicit`, which have a
  different arity --- a hard type error. Adding `open Wsize` to `arch_full.ml` or
  `armv8a_arch_full.ml` silently shadows `Arch_decl`'s `Reg`. Compile a candidate `open` with
  `-w +44+45` once before adopting it; those two warnings are too noisy to keep enabled (`open
  Utils` shadows `List`, `open Prog` shadows `Lnone`, by design), but they are the right one-shot
  check.

+ *Nested patterns need no separate rule: #emph[#smallcaps[item 4 collapses into item 1]].* The
  inner constructor of `Sopn.Opseudo_op (…)` / `Sopn.Oslh (…)` / `Sopn.Oasm (…)` obeys the same
  per-file rule as any other name --- bare when its module is opened, qualified otherwise. What is
  excluded is the prefix appearing and vanishing inside one construct, as in
  `toEC.ml` `(Pseudo_operator.Odeclassify _ | Odeclassify_mem _)`, or `alias.ml` writing
  `Sopn.Oslh (SLHprotect_ptr_fail _)` next to `Sopn.Opseudo_op (Pseudo_operator.Oswap _)`.

  Qualifying the inner level is #emph[not] information-free, which is why it was tempting to
  mandate it: `Sopn.sopn` has three constructors and each pins its payload module, so the outer
  constructor already determines the inner one on the same line, and the names self-prefix (`O*`,
  `SLH*`). Every inner constructor name is unique across the 1 746 extracted constructors, bar
  `Odeclassify`/`Odeclassify_mem`, which `Asm_gen.declassify_op` also defines and which no
  hand-written file references. The decisive argument is therefore not readability but warning 40:
  a bare inner constructor is resolved by type-directed disambiguation, so it must be covered by
  an `open`.

+ *Use the real module name; keep only the aliases declared in `prog.mli`.* That is `E = Expr` (and
  `L = Location`, re-exported through `CoreIdent`). The per-file `W`, `T`, `S`, `A`, `P`, `C` are
  local inventions --- `C` and `E` both mean `Expr` --- but they are entrenched in `pretyping.ml`
  (197 `W.` uses) and `conv.ml`, whose job is to hold two ASTs side by side; those two files
  qualify with their aliases consistently and are left alone. `-short-paths` is on, so full names
  stay readable in error messages.

+ *Keep `Expr.`/`Prog.` qualification meaningful.* Where a name exists in both (`Pvar`, `Cassgn`,
  ...), bare means the OCaml AST and `Expr.`/`E.` means the extracted AST; the redundant `Prog.`
  prefix (47 uses) should go, so that a prefix always signals "this is the extracted AST".

= What applying it cost

Enabling warning 40 reported *650 sites, none of them in `src/CIL/`*: extracted modules `open` all
their dependencies, so the extracted code already satisfies the rule. Of the 650, 433 were
constructors, 200 record-label accesses and 17 record literals (which warn once for the whole
literal, and are silenced by qualifying one field).

#table(
  columns: (1fr, auto),
  align: (left, right),
  table.header([Change], [sites]),
  [`open` added (`Wsize`, `Pseudo_operator`, `Slh_ops`, `Memory_model`, `Operators`)], [113],
  [qualified with the module name or the file's existing alias], [520],
  [record literals: first field qualified], [17],
  [`open` candidates rejected for shadowing (`Arch_decl`, `Wsize`)], [3],
)

Two shapes did not survive blind qualification and were rewritten by hand: a four-field access
chain `icc.Arch_decl.icall_reg …`, repeated at five sites in `regalloc.ml`, became the record
pattern `let { Arch_decl.icall_reg; icall_regx; icall_xreg; icall_rflag } = …`; and
`pi.Varalloc.pi_align.Varalloc.ac_strict.Varalloc.get_ws` in `stackAlloc.ml` became
`Varalloc.(pi.pi_align.ac_strict.get_ws)`.

The pre-existing redundant qualifications --- 230 occurrences in files that open the module they
qualify, such as `open Format` next to `Format.fprintf` --- are left untouched except in the files
that gained an `open` here; several of them disambiguate a deliberately shadowed name
(`let hierror = hierror ~kind:… in` then `Utils.hierror`) and need case-by-case judgement.

The refactor is name resolution only, and that is measurable: the compiler built before and
after produces byte-identical assembly on the 541 inputs of `tests/success` and identical
diagnostics on the 315 inputs of `tests/fail`, `tests/warning` and `tests/exec`. Qualification is
sound by construction here --- warning 40 names the type each out-of-scope name was already being
resolved to, and that is the module the prefix states.

A one-line audit for reviewers:

```sh
# a module both opened and qualified in the same file
for f in src/*.ml src/*.mli; do
  for m in $(sed -n 's/^open \([A-Z][A-Za-z0-9_]*\)$/\1/p' "$f"); do
    grep -q "\b$m\." "$f" && echo "$f: opens $m yet qualifies it"
  done
done
```
