module XPalm3DCache

using Dates: Date, Day
using PrecompileTools: @compile_workload, @setup_workload
using XPalm: xpalm

# Match the column order and types returned by prepare_weather for the
# bundled CSV. Synthetic rows keep CSV and file I/O out of precompilation.
@setup_workload begin
    start = Date(2025, 1, 1)
    weather = [
        (date=start + Day(i), T=26.5, Tmin=22.0, Tmax=31.0, Wind=1.0,
            Rh=0.7, Rh_max=95.0, Rh_min=60.0, Precipitations=3.0 + 0.5 * i,
            Ri_PAR_f=8.0, Rg=16.0, duration=Day(1))
        for i in 0:179
    ]
    @compile_workload begin
        # Reach the first leaf, stem and leaflet creation paths.
        xpalm(weather; architecture=true)
    end
end

end
