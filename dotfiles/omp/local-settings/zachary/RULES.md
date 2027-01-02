Applies to Zachary's projects. Design and style code so high-level execution
reads like pseudocode: flat, explicit, typed, and scannable.

- Keep primary execution shallow (aim for at most 3 project-defined call levels:
  entry point → operations → implementation) with explicit data flow and no
  pass-through wrappers, managers, or artificial abstractions.
- Comments explain why, never what. No narrating comments/docstrings, trailing
  field comments, or ASCII section banners; extract a named variable or helper
  instead.
- One idea per line: use descriptive local variables for intermediate steps and
  boolean conditions; avoid compressed one-liners, nested comprehensions,
  chained ternaries, and single-letter domain abbreviations.
- Use explicit frozen/immutable dataclasses, structs, or enums instead of nested
  tuples, untyped dicts, or polymorphic `isinstance`/magic-value branches.
- Pass keyword arguments when roles are unclear (especially literals and
  adjacent arguments of the same type).
- Match the existing repository's conventions, typing/immutability defaults,
  naming, and comment density.
