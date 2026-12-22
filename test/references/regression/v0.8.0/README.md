# XPalm 0.8.0 full-cycle reference

This directory preserves the three numerical CSVs reviewed under
`v0.7.0-lifecycle-dev`. Only the baseline ID and release state changed in
`metadata.toml`. Its source fingerprints, generator version, date and
environment still describe the original run with XPalm 0.7.0 plus the
lifecycle and water corrections, using PlantSimEngine 0.15.0.

## What this run checks

The reference uses all 4,160 days of `0-data/meteo.csv`, the default
parameters, seeds of 1 for sex determination and abortion, and
`architecture=false`. To isolate changes in the model, this test preserves
the historical raw humidity values. For new simulations with this CSV,
use `XPalm.prepare_weather(raw; humidity_extrema_in_percent=false)`.
The example and regression test therefore have different water balances.

The [lifecycle changes](../../../../docs/src/reproductive_lifecycle.md)
separate leaf pruning from harvest, preserve abortion decisions, reset
harvest pulses and restore recharge of the rooted soil. With the historical
inputs the simulation now produces 220 bunches, compared with 118 in
[0.7.0](../v0.7.0/README.md). These are simulated counts for regression
testing. The reference does not include recalibration or catch-up growth.

Compare dates, timesteps, organ counts and harvest events exactly. Continuous
variables use `rtol = atol = 1e-8`. The tests also check nonnegative stocks,
cumulative yield and agreement between daily pulses and cumulative totals.
See the [reference guide](../README.md) before generating a new comparison.
