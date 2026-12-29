using CSV, Test, XPalm, XPalm3DCache
using XPalm.PlantSimEngine: collect_outputs, model_objects

@testset "Default CSV weather with the optional 3D cache" begin
    raw = CSV.File(joinpath(pkgdir(XPalm), "0-data", "meteo.csv"); limit=90, ntasks=1)
    weather = XPalm.prepare_weather(raw; humidity_extrema_in_percent=false)

    architecture = xpalm(weather; architecture=true)
    physiology = xpalm(weather)
    lai(sim) = [row.value for row in collect_outputs(sim, :Scene__lai; sink=nothing)]
    series = lai(architecture)
    @test length(series) == 90
    @test all(isfinite, series)
    @test series == lai(physiology)
    @test length(model_objects(architecture.model; scale=:Leaf)) == 10
    @test length(model_objects(architecture.model; scale=:Leaflet)) == 42
end
