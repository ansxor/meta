## Engine performance

Target the Pentium M without slowing down other machines. Benchmark
each optimization independently on both native and Pentium M-targeted
builds, covering lit and unlit rendering. Measure startup, baking,
streaming and steady-state frame time separately so an overall speedup
doesn't hide a regression. Report the actual hardware used: a Pentium M
build running on a modern CPU is not a Pentium M measurement.

## Module format (C/C++)

```c
typedef struct {
  /* data */
} modulename;

int modulename_init(modulename *m);        /* error return IF it can fail; 0 is success */
void modulename_free(modulename *m);       /* only if holding data that must be freed */
int modulename_dothing(modulename *m, int arg);
/* etc. */
```

Conventions: typedef'd module type, function names prefixed with the
module name, module pointer first in the argument list. An initializer
that cannot fail returns `void`. For a rare value type, a constructor
named after the type's default signals value semantics instead:

```c
modulename modulename_default(void);
```

## Composition and testing detail

Group data by who writes it and how long it lives. The test for a good
boundary: one leaf can be replaced or dropped, or the way a compound
uses it changed, without taking down half the system. Test compounds
against real leaves rather than mocks of siblings; write comprehensive
tests that assert valuable behavior — chasing 100% coverage matters
less than tests that would catch a real regression.
