@testset "Daily humidity preparation for ET0_BP" begin
    raw = CSV.read(joinpath(pkgdir(XPalm), "0-data", "meteo.csv"), DataFrame)
    original = copy(raw)
    daily = XPalm.prepare_weather(raw; humidity_extrema_in_percent=false)
    @test raw == original
    @test length(daily) == nrow(raw)
    @test all(row.duration == Day(1) for row in daily)
    @test getproperty.(daily, :Rh_min) ≈ 100 .* raw.Rh_min
    @test getproperty.(daily, :Rh_max) ≈ 100 .* raw.Rh_max
    @test getproperty.(daily, :Rh) == raw.Rh
    @test getproperty.(daily, :Ri_PAR_f) == raw.Ri_PAR_f
    @test getproperty.(daily, :Rg) == raw.Rg
    @test XPalm.prepare_weather(daily; humidity_extrema_in_percent=true) == daily
    @test_throws ArgumentError XPalm.prepare_weather(daily; humidity_extrema_in_percent=false)

    # Every numeric value below one is legal in *both* conventions.
    source = [(Rh_min=0.25, Rh_max=0.75)]
    fractions = only(XPalm.prepare_weather(source; humidity_extrema_in_percent=false))
    percents = only(XPalm.prepare_weather(source; humidity_extrema_in_percent=true))
    @test fractions.Rh_max == 75
    @test percents.Rh_max == 0.75
    for invalid in (
        (Rh_min=0.9, Rh_max=0.8), (Rh_min=missing, Rh_max=0.9),
        (Rh_min=-0.1, Rh_max=0.9), (Rh_min=0.2, Rh_max=Inf),
        (Rh_min=0.2, Rh_max=0.9, duration=Hour(1)), (Rh=0.5,),
    )
        @test_throws ArgumentError XPalm.prepare_weather([invalid]; humidity_extrema_in_percent=false)
    end

    # Compare one simulated day with independently supplied percentage extrema.
    historical = merge(first(daily), (Rh_min=37.8472404479981, Rh_max=93.3362274169922))
    function daily_et0(row)
        scene = test_scene(:Scene, XPalm.Models.ET0_BP(); environment=[row])
        run!(scene)
        return test_status(scene, :Scene).ET0
    end
    @test daily_et0(first(daily)) ≈ daily_et0(historical)
    @test daily_et0(first(daily)) ≈ 1.9011409688898888
end

@testset "Prepared weather in the public XPalm runner" begin
    raw = CSV.read(joinpath(pkgdir(XPalm), "0-data", "meteo.csv"), DataFrame; limit=30, ntasks=1)
    weather = XPalm.prepare_weather(raw; humidity_extrema_in_percent=false)
    parameters = XPalm.default_parameters()
    parameters["radiation"]["k"] = 0.6
    palm = XPalm.Palm(; parameters)
    light = only(filter(app -> app.model isa XPalm.Models.Beer, XPalm.model_applications(palm)))
    @test light.model.k == 0.6
    vars = Dict(
        :Scene => (:ET0, :lai),
        :Soil => (:ftsw,),
        :Plant => (:aPPFD, :carbon_assimilation),
    )
    results = XPalm.xpalm(weather, DataFrame; palm, vars)
    scene = results[:Scene]
    @test scene.ET0[1] ≈ 1.9011409688898888
    @test raw.date[scene.timestep] == raw.date

    # This month includes a dry spell. Assimilation uses yesterday's soil water.
    plant = results[:Plant]
    soil = results[:Soil]
    @test plant.timestep == soil.timestep == scene.timestep
    radiation = parameters["radiation"]
    previous_ftsw = [1.0; soil.ftsw[1:end-1]]
    reduction = min.(1.0, previous_ftsw ./ radiation["threshold_ftsw"])
    @test minimum(reduction) < 1
    potential = plant.aPPFD ./ PlantSimEngine.Constants().J_to_umol .* radiation["RUE"]
    @test plant.carbon_assimilation ≈ potential .* reduction
end

@testset "Weather tables reach the runner as daily rows" begin
    day = (date=Date(2025, 1, 1), T=25.0f0, Rh_min=0.25, Rh_max=0.75, station=:a)
    daily = [merge(day, (duration=Day(1),))]
    @test XPalm._ensure_meteo_duration(daily) === daily
    @test XPalm._ensure_meteo_duration([day]) == daily
    @test XPalm._ensure_meteo_duration(DataFrame([day])) == daily

    source = DataFrame([merge(day, (duration=Hour(24),))])
    original = copy(source)
    for table in (source, view(source, :, :), XPalm.Tables.columntable(source))
        rows = XPalm._ensure_meteo_duration(table)
        @test rows isa Vector{<:NamedTuple}
        @test isconcretetype(eltype(rows))
        @test only(rows) === merge(day, (duration=Hour(24),))
    end
    @test source == original
    native = PlantSimEngine.Weather([PlantSimEngine.Atmosphere(;
        date=day.date, duration=Day(1), T=26.5, Tmin=22.0, Tmax=31.0,
        Rh=0.7, Rh_min=60.0, Rh_max=95.0, Wind=1.0, P=100.0,
        Rg=16.0, Ri_SW_f=16.0, Ri_PAR_f=8.0, Precipitations=3.0,
    )])
    @test XPalm._ensure_meteo_duration(native) === native
end

@testset "Column and row weather agree across public calls" begin
    weather = CSV.read(joinpath(pkgdir(XPalm), "0-data", "meteo.csv"), DataFrame; limit=30, ntasks=1)
    raw = copy(weather)
    simulation = xpalm(weather)
    @test weather == raw
    weather.duration = fill(Day(1), nrow(weather))
    rows = XPalm.Tables.rowtable(weather)
    @test simulation.model.environment == rows
    @test xpalm(weather).model.environment == rows
    @test xpalm(rows).model.environment === rows

    vars = Dict(:Scene => (:ET0, :lai), :Soil => (:ftsw,))
    tables = xpalm(weather, DataFrame; vars)
    by_row = xpalm(rows, identity; vars)
    @test all(isequal(tables[key], DataFrame(by_row[key])) for key in keys(vars))
    @test tables[:Scene].lai == [r.value for r in collect_outputs(simulation, :Scene__lai; sink=nothing)]
end

if isdefined(PlantSimEngine, :prepare_daily_weather)
    @testset "Daily drivers share a simulation type across weather layouts" begin
        raw = CSV.File(joinpath(pkgdir(XPalm), "0-data", "meteo.csv"); limit=3, ntasks=1)
        rows = XPalm.prepare_weather(raw; humidity_extrema_in_percent=false)
        weather = PlantSimEngine.Weather([
            PlantSimEngine.Atmosphere(; row..., P=100.0, Ri_SW_f=row.Rg, station=:a)
            for row in rows
        ], (site=:demo,))
        alternate = PlantSimEngine.Weather([
            PlantSimEngine.Atmosphere(;
                row.date, row.duration, row.T, row.Wind, row.Rh,
                row.Rh_min, row.Rh_max, row.Tmax, row.Tmin, row.Precipitations,
                row.Rg, row.Ri_PAR_f, P=100.0, Ri_SW_f=row.Rg,
            ) for row in rows
        ])
        @test typeof(alternate) !== typeof(weather)
        by_rows = xpalm(rows)
        by_weather = xpalm(weather)
        other = xpalm(alternate)
        @test typeof(by_weather) === typeof(by_rows) === typeof(other)
        @test by_weather.model.environment === weather
        @test by_rows.model.environment === rows
        @test other.model.environment === alternate
        @test output_values(by_weather, :Scene__lai) == output_values(by_rows, :Scene__lai)
        @test output_values(other, :Scene__lai) == output_values(by_rows, :Scene__lai)
    end
end
