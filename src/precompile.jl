using PrecompileTools: @compile_workload, @setup_workload

@setup_workload begin
    # Match the column order and types of the bundled daily weather after preparation.
    # Run through the first phytomer and reproductive organ with the default LAI output.
    start = Dates.Date(2025, 1, 1)
    forcing = [
        (date=start + Dates.Day(i), T=26.5, Tmin=22.0, Tmax=31.0, Wind=1.0,
            Rh=0.7, Rh_max=95.0, Rh_min=60.0, Precipitations=3.0 + 0.5 * i,
            Ri_PAR_f=8.0, Rg=16.0, duration=Dates.Day(1))
        for i in 0:1057
    ]

    @compile_workload begin
        xpalm(forcing)
    end
end
