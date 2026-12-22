"""
    FemaleFinalPotentialFruits(;
        days_increase_number_fruits=2379,
        days_maximum_number_fruits=6500,
        fraction_first_female=0.3,
        potential_fruit_number_at_maturity=2000,
        potential_fruit_weight_at_maturity=6.5,
        stalk_max_biomass=2100.0,
        oil_content=0.25
    )

# Arguments

- `days_increase_number_fruits`: age at which the number of fruits starts to increase (days)
- `days_maximum_number_fruits`: age at which the palm makes bunch of mature size with the highest number of fruits (days).
- `fraction_first_female`: size of the first bunches on a young palm relative to the size 
at maturity (dimensionless)
- `potential_fruit_number_at_maturity`: potential number of fruits at maturity (number of fruits)
- `potential_fruit_weight_at_maturity` gives the potential mean dry mass per fruit
  at the end of filling in a bunch from a mature palm (gDM per fruit). Estimate it
  from the upper range of bunch means for well-filled bunches, using total fruit
  dry mass divided by the corresponding fruit count.
- `stalk_max_biomass`: maximum dry mass of the stalk (gDM)
- `oil_content`: oil dry-mass fraction of the fruit (gDM oil gDM⁻¹ fruit)

# Inputs

- `sex`: determined sex supplied when the organ is created (`:Male` or `:Female`).
- `initiation_age`: age at which the palm starts to make bunches (days)

# Outputs

- `potential_fruits_number`: potential number of fruits (number of fruits)
- `final_potential_fruit_biomass` gives the age-adjusted potential mean dry mass
  per fruit (gDM per fruit).
- `final_potential_biomass_stalk`: potential stalk dry mass (gDM)
- `final_potential_biomass_oil_fruit`: potential oil dry mass per fruit (gDM)
- `final_potential_biomass_non_oil_fruit`: potential non-oil dry mass per fruit (gDM)

# Examples

```jl
using PlantSimEngine
using XPalm
using XPalm.Models 

model = FemaleFinalPotentialFruits()
scene = CompositeModel(
    model;
    scale=:Female,
    status=(initiation_age=5000.0, sex=:Female),
)
run!(scene)
only(model_objects(scene; scale=:Female)).status.potential_fruits_number
```
"""
struct FemaleFinalPotentialFruits{T,I} <: AbstractFinal_Potential_BiomassModel
    days_increase_number_fruits::I
    days_maximum_number_fruits::I
    fraction_first_female::T
    potential_fruit_number_at_maturity::I
    potential_fruit_weight_at_maturity::T
    stalk_max_biomass::T
    oil_content::T
end

function FemaleFinalPotentialFruits(;
    days_increase_number_fruits=2379,
    days_maximum_number_fruits=6500,
    fraction_first_female=0.3,
    potential_fruit_number_at_maturity=2000,
    potential_fruit_weight_at_maturity=6.5,
    stalk_max_biomass=2100.0,
    oil_content=0.25
)

    # Check the type of the inputs, promote them if necessary:
    days_increase_number_fruits, days_maximum_number_fruits, potential_fruit_number_at_maturity = promote(days_increase_number_fruits, days_maximum_number_fruits, potential_fruit_number_at_maturity)
    fraction_first_female, potential_fruit_weight_at_maturity, stalk_max_biomass, oil_content = promote(fraction_first_female, potential_fruit_weight_at_maturity, stalk_max_biomass, oil_content)

    FemaleFinalPotentialFruits(
        days_increase_number_fruits,
        days_maximum_number_fruits,
        fraction_first_female,
        potential_fruit_number_at_maturity,
        potential_fruit_weight_at_maturity,
        stalk_max_biomass,
        oil_content
    )
end

PlantSimEngine.inputs_(::FemaleFinalPotentialFruits) = (
    initiation_age=PlantSimEngine.Required(Real),
    sex=PlantSimEngine.Required(Symbol),
)
PlantSimEngine.outputs_(::FemaleFinalPotentialFruits) = (potential_fruits_number=-9999, final_potential_fruit_biomass=-Inf, final_potential_biomass_stalk=-Inf, final_potential_biomass_oil_fruit=-Inf, final_potential_biomass_non_oil_fruit=-Inf, final_potential_oil_biomass=-Inf, final_potential_non_oil_biomass=-Inf)
PlantSimEngine.variable_contracts_(::FemaleFinalPotentialFruits) = (
    final_potential_fruit_biomass=_STRUCTURAL_DRY_MASS,
    final_potential_biomass_stalk=_STRUCTURAL_DRY_MASS,
    final_potential_biomass_oil_fruit=_STRUCTURAL_DRY_MASS,
    final_potential_biomass_non_oil_fruit=_STRUCTURAL_DRY_MASS,
    final_potential_oil_biomass=_STRUCTURAL_DRY_MASS,
    final_potential_non_oil_biomass=_STRUCTURAL_DRY_MASS,
)

function PlantSimEngine.run!(m::FemaleFinalPotentialFruits, st, environment, constants, context=nothing)
    coeff_dev = age_relative_value(st.initiation_age, m.days_increase_number_fruits, m.days_maximum_number_fruits, m.fraction_first_female, 1.0)

    st.potential_fruits_number = floor(Int, coeff_dev * m.potential_fruit_number_at_maturity)
    st.final_potential_fruit_biomass = coeff_dev * m.potential_fruit_weight_at_maturity
    st.final_potential_biomass_stalk = coeff_dev * m.stalk_max_biomass
    st.final_potential_biomass_oil_fruit = st.final_potential_fruit_biomass * m.oil_content
    st.final_potential_biomass_non_oil_fruit = st.final_potential_fruit_biomass - st.final_potential_biomass_oil_fruit
    st.final_potential_oil_biomass = st.final_potential_biomass_oil_fruit * st.potential_fruits_number
    st.final_potential_non_oil_biomass = st.final_potential_biomass_non_oil_fruit * st.potential_fruits_number
end
