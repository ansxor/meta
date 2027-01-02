---
name: my-code-style
description: >
  Architecture and code style for this user: entry points that read like
  high-level pseudocode, explicit stage types, pure transformations in the
  middle with effects pushed to the boundary, deep modules with flat control
  flow, and crisp, comment-light code style. Use when refactoring, cleaning up,
  or reviewing existing working code—or when explicitly asked to apply the
  user's style/architecture. Do not load during initial prototyping or
  first-pass implementation.
---

# My Code Style

A working rough version comes first. Do not invent stage types, protocols, or
abstraction boundaries speculatively before the code works and its real
invariants and seams are known—apply these principles once the behavior is
proven and ready to clean up.

Design code so opening an entry point shows the complete execution pipeline on
one screen—a clear sequence of named representations flowing from inputs to
outputs, with pure logic in the core and side effects at the edges.

**Measure of success:** how quickly a reader understands the system and safely
changes one piece in isolation, not how few files or functions exist.

## Principles

### 1. Linear, Dependency-Respecting Pipelines

Express workflows as data flowing left-to-right through named stage types
(`Request → Tokens → Program → Output`).

- **Inside one module / linear pipeline:** prefer fluent consuming methods
  (`request.tokenize()?.compile()?.execute()`). Taking `self` by value (Rust)
  or `&&` / `[[nodiscard]]` (C++) moves ownership forward so stale
  intermediate values cannot be accidentally reused.
- **Across module boundaries / fan-out types:** never flip a dependency arrow
  just to get dot-syntax. When a data type (`Ast`) has several downstream
  consumers (compiler, formatter, linter), keep the type decoupled—use
  extension traits, pipe operators (`|>`), or short linear bindings
  (`tokens = tokenize(request); program = compile(tokens)`).
- **Pass context explicitly** (`tokens.compile(&symbols)`): never hide
  dependencies in globals or stuff unrelated context onto a data type just to
  shorten a call.
- **Separate transforms from cascades:** transformations return a new type;
  builder/configuration cascades mutate `&mut Self` and stay separate.
- **Use the language's railway idiom** (`?`, `std::expected::and_then`) for
  fallible steps instead of checking upstream errors inside every type.

### 2. Deep Modules, Flat Control Flow

- **No pass-through layers:** avoid `Controller → Service → Manager → Impl`
  chains that only rename or forward calls. Every boundary must absorb real
  complexity, and the primary entry point should tell the whole workflow on one
  screen.
- **Flat control flow:** inside implementations, prefer guard clauses, early
  returns, and named helper steps over deeply nested `for`/`if` pyramids.
- **Flat, type-centered layout:** group data definitions with their cohesive
  operations. Introduce modules only for real boundaries—never one file per
  method, and never folders that exist only to name a layer.

### 3. Parse, Don't Validate & Explicit State Machines

- **Stage types carry invariants:** validate once at the boundary and construct
  a stricter type so downstream code never re-checks `Option`, `null`, or
  magic sentinels.
- **Make illegal states unrepresentable:** model branching and lifecycles with
  sum types (`enum`, `std::variant`, discriminated unions), never boolean soup
  (`isLoading && !hasError && hasStarted`).

### 4. Functional Core, Imperative Shell

- **Push effects to the edges:** read I/O, clocks, randomness, and external
  state at the start, write at the end, or pass them in as explicit arguments /
  effect handlers.
- **Isolated testability by construction:** every intermediate type is directly
  constructible and every middle-of-pipeline transformation is tested as
  `input (+ explicit context) → output` with zero hidden setup, running
  services, or global state.

### 5. Coordinators Own Cross-Peer State (The Manager Test)

*The test:* Does this manager/mediator own state or a protocol that belongs to
**none** of the individual participants?

- **Yes → keep it, and name it after what it owns** (`Bus`, `Scheduler`,
  `Session`, `Pool`—not generic `FooManager`). It owns routing, ordering,
  timing, buffering, or protocol state between peers that should not know about
  each other, and talks to them through protocol seams so each side tests in
  isolation.
- **No → delete it.** A stateless `*Manager` / `*Service` / `*Handler` acting
  on one type's data belongs on that type (or as a pure function); a 1:1
  forwarding wrapper should vanish.

### 6. Plain Methods by Default, Shared Protocols When Earned

- Start with concrete types and plain methods/functions. Do not wrap a single
  type in a trait or interface unless a test/effect seam needs substitution.
- Introduce a named protocol (named for the capability: `Render`, `Step`,
  `Encode`) only when multiple types genuinely share the same semantics—a
  caller can use any implementor without knowing which one it has.
- Closed set of cases you match over → sum type. Open set new types will join
  → protocol. Prefer static polymorphism (generics/traits/concepts) unless
  runtime openness is required.

### 7. Scannable Code Style

- **Comments explain *why*, never *what*:** keep comments only for non-obvious
  intent (external quirks, invariants, domain formulas, workarounds). Drop
  narrating docstrings, trailing field comments, and ASCII section banners;
  extract a well-named variable or helper instead.
- **One idea per line:** name intermediate values and boolean conditions rather
  than cramming nested comprehensions, chained ternaries, or cryptic
  single-letter domain names (`e`, `r`, `c`).
- **Explicit types over implicit glue:** use structs, dataclasses, or enums
  instead of nested tuples, untyped dicts, or magic-value branches.
- **Match the existing codebase:** when extending or refactoring an existing
  repo, follow its established conventions unless explicitly asked to change
  them.

## Design & Refactoring Workflow

1. **Map:** trace public entry points, primary data representations, existing
   tests, invariants, effect boundaries, and performance constraints.
2. **Cut:** identify pass-through layers, stateless managers, inverted
   dependencies, boolean soup, deep control-flow nesting, hidden effects, and
   comment noise.
3. **Design:** sketch the target entry-point flow, stage types, pure core vs.
   effect seams, coordinators, and flattest practical module layout.
4. **Implement & validate:**
   - Migrate every caller and delete obsolete shims; preserve public APIs and
     behavior unless changes are authorized; avoid unrelated feature work.
   - Run tests, static checks, and check for unintended copies/regressions.
   - Confirm the entry point reads as the workflow and each stage/coordinator
     can be tested in isolation.
