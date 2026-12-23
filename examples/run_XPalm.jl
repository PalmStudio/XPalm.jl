# Run from the examples environment.
using XPalm, DataFrames, CSV, YAML, JSON
using CairoMakie, AlgebraOfGraphics

raw = CSV.read(joinpath(pkgdir(XPalm), "0-data", "meteo.csv"), DataFrame)
weather = XPalm.prepare_weather(raw; humidity_extrema_in_percent=false)
outputs = Dict(
    :Scene => (:lai, :ET0),
    :Plant => (:leaf_area, :biomass_bunch_harvested),
    :Soil => (:ftsw,),
)

# Reuse the prepared rows with a fresh palm for each parameter set.
baseline = xpalm(weather, DataFrame; vars=outputs)
parameters = YAML.load_file(joinpath(@__DIR__, "xpalm_parameters.yml"); dicttype=Dict{String,Any})
parameters["radiation"]["k"] = 0.6
adjusted = xpalm(weather, DataFrame; palm=XPalm.Palm(; parameters), vars=outputs)

# The JSON template uses the same parameter hierarchy.
json_parameters = JSON.parsefile(joinpath(@__DIR__, "xpalm_parameters.json"); dicttype=Dict{String,Any})
json_parameters["radiation"]["k"] = 0.6

# A scale can have several objects per timestep. Match dates by timestep.
for results in (baseline, adjusted), table in values(results)
    table.date = raw.date[table.timestep]
end
first(adjusted[:Plant], 5)
data(adjusted[:Scene]) * mapping(:date, :lai) * visual(Lines) |> draw
data(adjusted[:Plant]) * mapping(:date, :leaf_area) * visual(Lines) |> draw
data(adjusted[:Soil]) * mapping(:date, :ftsw) * visual(Lines) |> draw
