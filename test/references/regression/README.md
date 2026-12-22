# XPalm numerical regression references

Run `test/runtests.jl reference-regression` in the test environment to compare
the default 4,160-day trajectory against [v0.8.0](v0.8.0/README.md).
The test deliberately uses the same raw weather as earlier releases.
For a new simulation, follow the [daily humidity guide](../../../docs/src/running.md).

- [v0.8.0](v0.8.0/README.md) records the corrected reproductive lifecycle
  and the recharge of soil water accessible to the roots.
- [v0.7.0](v0.7.0/README.md) preserves the previous lifecycle and soil model.
  The tests check the hashes of all five files in this directory.
- [v0.6.1](v0.6.1/README.md) provides the earlier historical comparison.

## Review a new candidate

Use a fresh output directory and keep the released files intact.

```julia
using XPalm
include(joinpath(pkgdir(XPalm), "scripts", "generate_reference_regression.jl"))
candidate = mktempdir()
write_reference_regression(joinpath(candidate, "candidate-dev"))
```

Compare the inputs, source fingerprints, trajectory checkpoints, harvest events
and summary against the previous release. Explain each scientific difference
before adopting a new baseline. The generator protects released directories
even when `XPALM_UPDATE_REFERENCE=true`.
