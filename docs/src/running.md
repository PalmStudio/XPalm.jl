# Programmatically running the model

Start with the daily weather file included in XPalm. The default simulation
tracks the leaf area index (LAI) of the scene.

```julia
using XPalm, CSV, DataFrames

raw = CSV.File(joinpath(pkgdir(XPalm), "0-data", "meteo.csv"))
meteo = XPalm.prepare_weather(raw; humidity_extrema_in_percent=false)

results = xpalm(meteo, DataFrame)
scene = results[:Scene]
scene.date = raw.date[scene.timestep]
first(scene, 5)
```

!!! note
    You need to install the `CSV` and `DataFrames` packages to run the example above. You can install them by running `] add CSV DataFrames`.

You can also pass a `DataFrame` directly to `xpalm` when the humidity extrema
are already in percent. XPalm converts its columns to daily rows before building
the scene. To run several scenarios with the same weather, prepare `meteo` once
and reuse it. The output format is independent of the input format. Calling
`xpalm(meteo)` returns a PlantSimEngine simulation.

With a version of PlantSimEngine that provides `prepare_daily_weather`,
the default physiology run prepares the daily inputs used by the models.
You can pass a native PlantMeteo `Weather` or prepared rows to the same
`xpalm` call. If the required fields have the same types, the simulation
can reuse compiled code even when other columns differ or appear in
another order. Station metadata remains on `simulation.model.environment`
when you supply a `Weather`.

Each call prepares a new snapshot. Changes made after the simulation
starts do not affect that run. Use `xpalm_scene` when you need the full
weather rows in custom models. Architecture runs and earlier versions of
PlantSimEngine retain the original sampling path. The first call can
require more compilation for these cases or for different output types.

Preparing the weather leaves the original table unchanged. If you edit the
source data, prepare the rows again to pick up the changes.

#### Optional 3D precompilation

Use `xpalm(meteo; architecture=true)` directly for occasional 3D runs.
If you run 3D simulations in several Julia sessions, you can precompile
the default architecture workload once with `XPalm3DCache`. It stores
compiled code. Each call still builds a palm and runs the model on the
weather you supply.

In a project with XPalm 0.8 and CSV installed, add the helper once.
Julia downloads the subpackage from the XPalm repository and records
the revision in your project's `Manifest.toml`. You can keep using XPalm
from the General registry.

```julia
using Pkg
Pkg.add(url="https://github.com/PalmStudio/XPalm.jl.git", subdir="lib/XPalm3DCache")
```

Open a fresh Julia session with the same project and load the helper
before the first 3D simulation.

```julia
using XPalm, XPalm3DCache, CSV

file = joinpath(pkgdir(XPalm), "0-data", "meteo.csv")
raw = CSV.File(file; limit=90, ntasks=1)
weather = XPalm.prepare_weather(raw; humidity_extrema_in_percent=false)
simulation = xpalm(weather; architecture=true)
```

Precompilation runs 180 synthetic days to cover organ creation. Budget
several minutes and extra disk space when building the cache. Loading
the helper also takes time in each session. Julia can rebuild the cache
after a dependency or version change. Different weather column types,
column order, models or output requests can still trigger compilation.

For physiology alone, use XPalm as usual. To skip loading the helper, omit
`XPalm3DCache` from your imports. To also skip its precompilation when
updating your project, remove it with `Pkg.rm("XPalm3DCache")`.

!!! tip "Testing a local checkout"
    If your project uses a development checkout of XPalm, you can track the
    helper in that checkout by replacing the `Pkg.add` call above with
    `Pkg.develop(path=joinpath(pkgdir(XPalm), "lib", "XPalm3DCache"))`
    after `using XPalm`. Keep that checkout at the same path.

#### Advanced Usage

Customize palm parameters and request multiple outputs:

```julia
# Read the parameters from a YAML file (provided in the example folder of the package).
using XPalm, CSV, DataFrames, YAML
parameters = YAML.load_file(joinpath(pkgdir(XPalm), "examples", "xpalm_parameters.yml"); dicttype=Dict{String,Any})
parameters["radiation"]["k"] = 0.6

# Load example meteorological data
raw = CSV.read(joinpath(pkgdir(XPalm), "0-data", "meteo.csv"), DataFrame)
meteo = XPalm.prepare_weather(raw; humidity_extrema_in_percent=false)

# Create palm with custom parameters
p = XPalm.Palm(parameters=parameters)

# Run simulation with multiple outputs
results = xpalm(
    meteo,
    DataFrame,
    vars = Dict(
        :Scene => (:lai,),
        :Plant => (:leaf_area, :biomass_bunch_harvested),
        :Soil => (:ftsw,)
    ),
    palm = p,
)
for table in values(results)
    table.date = raw.date[table.timestep]
end
first(results[:Plant], 5)
```

You can also import the parameters from a JSON file using the `JSON` package:

```julia
using JSON # You first need to install the JSON package by running `] add JSON`
params = open(joinpath(dirname(dirname(pathof(XPalm))), "examples/xpalm_parameters.json"), "r") do io
    JSON.parse(io; dicttype=Dict{String,Any}, inttype=Int64)
end
```

!!! note
    The configuration file must contain all the parameters required by the model. Template files are available from the `examples` folder.

## Potential fruit dry mass

The `reproduction.yield_formation.potential_fruit_weight_at_maturity`
parameter represents the potential mean dry mass per fruit at the end of
filling in a bunch from a mature palm. XPalm adjusts that value for palm age
and multiplies it by the fruit count to compute the potential dry mass of
all fruits in the bunch.

For each dissected bunch, divide the total dry mass of the fruits by the
count of those same fruits. Keep the stalk and spikelets separate from the
fruit mass. For example, 6 kg of fruit dry matter from 1,000 fruits gives
a mean of 6 g of dry matter per fruit. Use the upper range of these bunch
means from well-filled bunches on mature palms under favorable growing
conditions to inform the potential.

## Prepare daily humidity once

The bundled `0-data/meteo.csv` contains fractional `Rh_min` and `Rh_max`.
For example, the first day has about 0.378 and 0.933. The `ET0_BP` equation
expects percentages, so the example converts these to 37.8 and 93.3 before
simulation. It leaves the daily mean `Rh` unchanged.

If your data already contain percentages, use
`humidity_extrema_in_percent=true`. No value-based detection is performed.
Existing calls to `xpalm(raw, ...)` still pass values through unchanged,
including the historical interpretation of the bundled file. The 4,160-day
regression test retains those inputs to isolate changes to the model.
For new work, prepare the weather once and check your calibration. Changing
humidity units can affect soil water and growth even if the final harvest
total stays the same.

!!! note
    In the bundled example, nine days have a reported mean humidity above
    the daily maximum. The reader leaves these observations unchanged.
    Check the source measurements before using this example for calibration.

See [`XPalm.prepare_weather`](@ref) for the daily input requirements.

## Meteorological input contracts

Models that read meteorological forcing declare those fields separately from
their status inputs. PlantSimEngine checks the declarations before numerical
execution and reports missing fields with the affected model application.

| Model | Environment fields |
|---|---|
| `ET0_BP` | `Tmin`, `Tmax`, `Rh_min`, `Rh_max`, `Rg`, `Wind`, `date` |
| `DailyDegreeDays`, `DegreeDaysFTSW`, `RmQ10FixedN` | `Tmin`, `Tmax` |
| `Beer` | `Ri_PAR_f` |
| `FTSW`, `FTSW_BP` | `Precipitations`, `Ri_PAR_f` |

These are the existing names read by the kernels. A scenario can remap source
names with `PlantSimEngine.Environment`. The declarations check field presence;
the numerical formulas and their unit assumptions are unchanged.

## Daily light quantity chain

XPalm's bundled meteorological file contains daily PAR energy, not an
instantaneous irradiance. The light and carbon chain keeps the public name
`aPPFD` at Scene, Soil, and Plant scales; the selected object and the
`VariableContract` state which quantity is being connected.

| Stage | Quantity | Contract |
|---|---|---|
| Meteorological input | `Ri_PAR_f` | MJ PAR m[ground]⁻² d⁻¹ |
| `Beer` on `Scene` | `aPPFD` | mol photon m[ground]⁻² d⁻¹, daily total per ground area |
| `FTSW` / `FTSW_BP` on `Soil` | `aPPFD` | the same daily total per ground area |
| `SceneToPlantLightPartitioning` on `Plant` | `aPPFD` | mol photon plant⁻¹ d⁻¹, daily total per plant |
| `ConstantRUEModel` / `RUE_FTSW` on `Plant` | `aPPFD` | the same daily total per plant |
| RUE output | `carbon_assimilation` | g CH₂O-equivalent plant⁻¹ d⁻¹ |

The numerical conversion is

```math
aPPFD_{scene} = Ri_{PAR} \times \left(1 - \exp(-k\,LAI)\right) \times 4.57.
```

The same factor 4.57 converts MJ to mol here as converts J to μmol for an
instantaneous flux: the factors of one million cancel. The partition model then
computes

```math
aPPFD_{plant} = aPPFD_{scene} \times A_{scene} \times
\frac{A_{leaf,plant}}{A_{leaf,scene}}.
```

For XPalm's representative one-palm scene,
`A_scene = 10000 / planting_density` in m². For several plants, the leaf-area
fractions sum to one, so the sum of plant totals equals
`aPPFD_scene * A_scene`. The RUE models divide the plant total by 4.57 to recover
MJ PAR plant⁻¹ d⁻¹ before applying RUE. The soil-water models deliberately use
the Scene value instead, because their light interception fraction compares two
ground-area daily totals.

Subdaily `PlantMeteo.Atmosphere` forcing uses W m⁻² for radiation.
`PlantMeteo.to_daily` integrates those values with the step duration into
MJ m⁻² for each daily step; XPalm's maintained CSV is already in that daily
form. This forcing conversion is an input-boundary responsibility and is not
inferred from the numeric value.

`aPPFD_scene` remains only as the local input port of the partition model,
because the ground-area input and plant-total output coexist there. It does not
introduce a second public variable naming scheme.

## Assimilate currency and photosynthesis coupling

XPalm uses one assimilate currency after photosynthesis: grams of
CH₂O-equivalent. The RUE models, a future biochemical photosynthesis adapter,
maintenance respiration, organ demand, allocation, and reserves must all meet
this same boundary. Structural organ `biomass` remains dry mass in gDM.

The bundled RUE path already produces the expected quantity. Its `RUE`
parameter is in g CH₂O-equivalent MJ⁻¹, so `carbon_assimilation` is a daily
plant total in g CH₂O-equivalent plant⁻¹ d⁻¹. Maintenance coefficients are in
g CH₂O-equivalent gDM⁻¹ d⁻¹, while construction costs convert growth in gDM
into demand in g CH₂O-equivalent.

A Farquhar model normally produces a CO₂ flux, for example in
μmol CO₂ m⁻² s⁻¹. Do not bind that rate directly to `carbon_assimilation`.
An explicit adapter must first integrate over leaf area and time, sum the leaf
totals at plant scale, and then apply

```math
m_{CH_2O}\,[g] = n_{CO_2}\,[mol] \times 30.026.
```

Thus 1 μmol of fixed CO₂ corresponds to `30.026e-6` g CH₂O-equivalent. The
adapter must also make the gross-versus-net convention explicit: XPalm's RUE
path is gross production before the model subtracts maintenance respiration.
If the biochemical model supplies net assimilation that already subtracts
day respiration, either convert it to the same gross boundary or replace the
downstream respiration treatment so respiration is not counted twice.

PlantSimEngine's `VariableContract` declarations cover inputs and outputs in
this chain. They leave runtime values as ordinary numbers, but compilation
rejects a direct connection when unit, spatial basis, time basis, aggregation,
or extensive/intensive meaning differs. The conversion therefore remains a
small, visible model rather than an implicit coefficient inside allocation.

#### Importing the models

The models are available from the `Models` submodule. To import all models, you can use the following command:

```julia
using XPalm
using XPalm.Models
```

#### More examples

The package provides an example script in the `examples` folder. To run it, you first have to place your working directory inside the folder, and then activate its environement by running `] activate .`.

You can also find example applications in the [Xpalm applications Github repository](https://github.com/PalmStudio/XPalm_applications).
