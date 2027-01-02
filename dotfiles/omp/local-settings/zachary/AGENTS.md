## Goal

Design the architecture so the high-level execution flow reads almost like
pseudocode: a developer can open an entry point and understand the complete
pipeline without navigating layers of indirection.

Optimize for readability, explicit data flow, shallow hierarchy, single-purpose
cohesion, and localized maintainability.

## Architectural Principles

### 1. Three-Level Execution Flow

Aim for a maximum of three levels of project-defined function calls from an
entry point along the primary execution path:

1. **Entry point:** defines the overall workflow.
2. **Operations:** implement the major stages of the workflow.
3. **Implementation:** performs the actual work.

External library/framework calls do not count toward this limit. Deep
algorithms, recursion, and genuinely complex operations justify exceptions.

### 2. Pseudocode-Like Orchestration

Entry-point functions should describe what happens and in what order:

```python
def process(request):
    tokens = tokenize(request)
    program = compile(tokens)
    result = execute(program)
    return result
```

Prefer this over `manager.handle(request)` delegating through chains of
services and forwarding helpers.

### 3. Flat, Cohesive Structure

- Organize around meaningful responsibilities and data flow; keep related data
  structures and operations close together.
- Avoid forwarding layers, unnecessary managers, controllers, factories,
  wrappers, and abstract base classes.
- Introduce modules only for meaningful boundaries (never one module per
  function without reason; flatness does not mean one giant file).

### 4. Small, Composable Components & Explicit Data Flow

- Each function, class, or module should have one clear responsibility, a
  descriptive name, a minimal interface, and independent testability. Do not
  split merely to shorten functions.
- Pass required data explicitly rather than reading global state; minimize
  mutable shared state; avoid unnecessary dependency injection.
- Justify every abstraction by real complexity encapsulation, a useful boundary,
  duplication removal, genuine extensibility, or clearer comprehension.

## Code Styling

### Comments Explain Why, Never What

- Keep comments only for non-obvious intent that names and types cannot express:
  external library quirks, domain formulas, invariants, or intentional
  workarounds.
- Avoid module-level essay docstrings, docstrings on self-explanatory internal
  functions, trailing `#` comments on struct/dataclass fields, and ASCII section
  banners (`# --- Helpers ---`).

### One Idea Per Line

Prefer:

```python
is_preposition = token.pos == PartOfSpeech.ADP
heads_phrase = token.dependency == Dependency.PREP
ends_before_target = token.right_edge == target_index - 1
return is_preposition and heads_phrase and ends_before_target
```

Over:

```python
# Check if token heads a PP ending right before target
return token.pos == PartOfSpeech.ADP and token.dependency == Dependency.PREP and token.right_edge == target_index - 1
```

### Explicit Types Over Implicit Contracts

- Model structured data with frozen/immutable dataclasses, structs, or enums
  instead of repeating nested tuples (`list[tuple[str, list[Result]]]`) or
  untyped dicts.
- Avoid polymorphic return types that force callers into conditional `**kwargs`,
  `isinstance` checks, or magic-value branches (e.g. inferring formatting from
  `places == 4`).
- Prefer typed fields and direct lookups over string-matching or scanning lists
  to infer metadata.

### Name Arguments When Their Roles Are Unclear

- Use keyword arguments for literals and adjacent arguments of the same type.
- Keep positional arguments when the call already makes roles obvious
  (`compile(tokens)`).
- For positional-only APIs like Python's `range`, give values descriptive names
  or use a keyword-accepting equivalent (`np.arange(start=5, stop=51, step=5)`).

## Refactoring Procedure

1. **Discover:** identify entry points, primary execution paths, key data
   structures/transformations, tests, invariants, performance constraints, and
   existing repo conventions.
2. **Identify unnecessary complexity:** excessive call depth, forwarding layers,
   over-nested modules, artificial abstractions, hidden/mutable state, comment
   bloat, dense one-liners, and untyped data glue.
3. **Design:** sketch the ideal workflow as pseudocode, define explicit typed
   models and data flow, choose the flattest practical module layout, and
   compare against the current structure.
4. **Implement:** restructure around the linear flow, remove obsolete
   abstractions and narrating comments, replace dense expressions with named
   intermediates, and preserve public APIs unless authorized.
5. **Validate:** run tests and static checks, check for performance regressions,
   and confirm the main flow reads clearly with every remaining abstraction and
   comment justified.
