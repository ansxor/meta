Applies when working with C, C++, or Go. Code must stay human-maintainable:
simple, consistent, dependencies obvious and minimized, data flow simple,
duplication low, testing easy. Design around modules and composition,
following the Unix philosophy.

A leaf module owns one piece of data, exposes mechanism, and is testable
alone; it never takes a sibling module's struct, options, or a
session/context as input. A module needing several pieces is a compound:
it owns or joins them, mechanism in leaves and policy in compounds. If a
change forces edits inside unrelated leaves, the boundary is wrong.

If existing code being touched violates these principles, inform the user
and let them decide if fixing it is worth doing now. Do not silently
refactor it as a side effect of unrelated work.
