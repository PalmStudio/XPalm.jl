"""
    XPalm.prepare_weather(table; humidity_extrema_in_percent)

Prepare daily weather rows for XPalm once, before running one or more scenarios.
Set `humidity_extrema_in_percent=false` for the bundled CSV, where `Rh_min`
and `Rh_max` are fractions. Set it to `true` for historical files that supply
percentages. The returned rows contain percentages for `ET0_BP`, preserve
the mean `Rh` and other fields, and include a one-day duration.

The input must already contain daily energy totals in MJ m⁻² for `Rg` and
`Ri_PAR_f`. This function does not aggregate subdaily weather or alter the
source table. Use the returned rows directly in `xpalm` or `xpalm_scene`.
"""
function prepare_weather(table; humidity_extrema_in_percent::Bool)
    upper = humidity_extrema_in_percent ? 100 : 1
    return map(enumerate(Tables.namedtupleiterator(table))) do (i, row)
        hasproperty(row, :Rh_min) && hasproperty(row, :Rh_max) ||
            throw(ArgumentError("Weather row $i requires Rh_min and Rh_max."))
        lo, hi = row.Rh_min, row.Rh_max
        lo isa Real && hi isa Real && 0 <= lo <= hi <= upper ||
            throw(ArgumentError("Weather row $i requires 0 ≤ Rh_min ≤ Rh_max ≤ $upper."))
        duration = get(row, :duration, Dates.Day(1))
        daily = duration isa Real ? duration == 86400 : isequal(duration, Dates.Day(1))
        daily || throw(ArgumentError("Weather row $i must span one day. Aggregate subdaily data first."))
        humidity = humidity_extrema_in_percent ? (Rh_min=lo, Rh_max=hi) :
                   (Rh_min=100 * lo, Rh_max=100 * hi)
        merge(row, humidity, (duration=Dates.Day(1),))
    end
end

"""
    xpalm(meteo; vars=Dict(:Scene => (:lai,)), architecture=false, palm=Palm(initiation_age=0, parameters=default_parameters()))
    xpalm(meteo, sink; vars=Dict(:Scene => (:lai,)), architecture=false, palm=Palm(initiation_age=0, parameters=default_parameters()))

Run the XPalm model with daily weather. Raw rows use percent humidity extrema for
`ET0_BP`. Call [`XPalm.prepare_weather`](@ref) first for fractional extrema.
Column-oriented tables are read into named tuples before the scene is built.
This preserves the values and supplied durations. Without a duration, each
row spans one day. Reuse prepared rows across runs to avoid copying columns.

# Arguments

- `meteo`: daily weather as a Tables.jl table, for example a DataFrame or a vector of named tuples.
- `sink`: a function that converts each table of output rows, for example `DataFrame`.
- `vars`: A dictionary with the outputs to be returned for each scale of simulation
- `architecture`: A boolean indicating whether to compute the 3D architecture of the palm (default is false)
- `palm`: the Palm object with the parameters of the model

# Returns

A `PlantSimEngine.Simulation`, or a dictionary of tables keyed by scale when
`sink` is supplied. Each table includes `timestep` and `node` identifiers.

# Example

```julia
using XPalm, CSV, DataFrames
raw = CSV.read(joinpath(pkgdir(XPalm), "0-data", "meteo.csv"), DataFrame)
weather = XPalm.prepare_weather(raw; humidity_extrema_in_percent=false)
results = xpalm(weather, DataFrame; vars=Dict(:Scene => (:lai,)))
results[:Scene]
```
"""
function xpalm(meteo, sink; vars=Dict(:Scene => (:lai,)), architecture=false, palm=Palm(initiation_age=0, parameters=default_parameters(), architecture=architecture))
    sim = xpalm(meteo; vars, architecture, palm)
    return _collect_xpalm_outputs(sim, sink, vars)
end

function xpalm(meteo; vars=Dict(:Scene => (:lai,)), architecture=false, palm=Palm(initiation_age=0, parameters=default_parameters(), architecture=architecture))
    return _run_xpalm(_ensure_meteo_duration(meteo), palm, architecture, vars)
end

# Specialize the scene and runner on the prepared rows, independently of the input table.
function _run_xpalm(weather, palm, architecture, vars)
    apps = model_applications(palm; architecture)
    # Only the standard physiology applications have audited daily field reads.
    environment = if !architecture && isdefined(PlantSimEngine, :prepare_daily_weather)
        PlantSimEngine.prepare_daily_weather(weather, apps)
    else
        weather
    end
    return _run_daily_scene(palm, apps, environment, _nsteps(weather), vars)
end

function _run_daily_scene(palm, apps, environment, steps, vars)
    scene = _xpalm_scene(palm, apps, environment)
    return PlantSimEngine.run!(scene; steps, outputs=_output_requests(vars))
end

function xpalm_scene(palm::Palm; architecture=false, environment=nothing)
    return _xpalm_scene(palm, model_applications(palm; architecture), environment)
end

function _xpalm_scene(palm, applications, environment)
    return PlantSimEngine.CompositeModel(
        palm.mtg;
        applications,
        environment=environment,
        status=_xpalm_initial_status,
    )
end

function _xpalm_initial_status(node)
    attrs = MultiScaleTreeGraph.node_attributes(node)
    status_data = Dict{Symbol,Any}()
    for (key, value) in pairs(attrs)
        key_symbol = Symbol(key)
        key_symbol == :plantsimengine_status && error(
            "XPalm cannot import the legacy `plantsimengine_status` MTG " *
            "attribute as runtime state. Remove it from the persisted graph " *
            "and resolve live status with `PlantSimEngine.model_status`.",
        )
        status_data[key_symbol] = value
    end
    if MultiScaleTreeGraph.symbol(node) in
       (:Phytomer, :Internode, :Leaf, :Male, :Female)
        defaults = (
            plant_age=-9999,
            initiation_age=0,
            TT_since_init=0.0,
            state=:undetermined,
            sex=:undetermined,
        )
        for (key, value) in pairs(defaults)
            get!(status_data, key, value)
        end
    end
    status_data[:node] = node
    return PlantSimEngine.Status((; status_data...))
end

function _output_requests(vars)
    isnothing(vars) && return :all
    requests = PlantSimEngine.OutputRequest[]
    for (scale, variables) in pairs(vars)
        for variable in variables
            scale_symbol = Symbol(scale)
            variable_symbol = Symbol(variable)
            push!(
                requests,
                PlantSimEngine.OutputRequest(
                    scale_symbol,
                    variable_symbol;
                    name=Symbol(scale_symbol, "__", variable_symbol),
                ),
            )
        end
    end
    return requests
end

function _collect_xpalm_outputs(sim, sink, vars)
    isempty(vars) && return Dict{Symbol,Any}()
    requested = PlantSimEngine.collect_outputs(sim; sink=nothing)
    rows_by_scale = Dict{Symbol,Dict{Tuple{Int,Any},Dict{Symbol,Any}}}()

    for rows in values(requested)
        for row in rows
            scale_rows = get!(rows_by_scale, row.scale) do
                Dict{Tuple{Int,Any},Dict{Symbol,Any}}()
            end
            row_key = (row.timestep, row.object_id)
            values_at_step = get!(scale_rows, row_key) do
                Dict{Symbol,Any}(
                    :timestep => row.timestep,
                    :node => row.object_id,
                )
            end
            values_at_step[row.variable] = row.value
        end
    end

    outputs = Dict{Symbol,Any}()
    for (scale, variables) in pairs(vars)
        scale_symbol = Symbol(scale)
        variable_names = Tuple(Symbol.(variables))
        fields = (:timestep, :node, variable_names...)
        scale_rows = get(
            rows_by_scale,
            scale_symbol,
            Dict{Tuple{Int,Any},Dict{Symbol,Any}}(),
        )
        row_keys = sort!(collect(keys(scale_rows)); by=key -> (key[1], string(key[2])))
        rows = [
            NamedTuple{fields}(
                Tuple(get(scale_rows[key], field, missing) for field in fields),
            )
            for key in row_keys
        ]
        outputs[scale_symbol] = sink(rows)
    end
    return outputs
end

function _nsteps(meteo)
    rows = Tables.rows(meteo)
    n = 0
    for _ in rows
        n += 1
    end
    return n
end

"""
    _ensure_meteo_duration(meteo)

Prepare column tables once, before their type reaches the scene. Keep existing
row sources (including PlantMeteo weather) when they already define a duration.
"""
function _ensure_meteo_duration(meteo)
    first_state = iterate(Tables.rows(meteo))
    isnothing(first_state) && return meteo
    if hasproperty(first_state[1], :duration)
        return Tables.columnaccess(meteo) ? Tables.rowtable(meteo) : meteo
    end
    return [merge(row, (duration=Dates.Day(1),)) for row in Tables.namedtupleiterator(meteo)]
end
