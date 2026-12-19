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
    raw = CSV.read(joinpath(pkgdir(XPalm), "0-data", "meteo.csv"), DataFrame; limit=3, ntasks=1)
    weather = XPalm.prepare_weather(raw; humidity_extrema_in_percent=false)
    parameters = XPalm.default_parameters()
    parameters["radiation"]["k"] = 0.6
    palm = XPalm.Palm(; parameters)
    light = only(filter(app -> app.model isa XPalm.Models.Beer, XPalm.model_applications(palm)))
    @test light.model.k == 0.6
    results = XPalm.xpalm(weather, DataFrame; palm, vars=Dict(:Scene => (:ET0, :lai)))
    scene = results[:Scene]
    @test scene.ET0[1] ≈ 1.9011409688898888
    @test raw.date[scene.timestep] == raw.date
end
