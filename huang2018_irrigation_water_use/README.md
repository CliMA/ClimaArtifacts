# Irrigation water use from Huang et al. (2018)

## Overview

Monthly climatology over 2001–2010 of the irrigation water withdrawal and consumption of
Huang et al. (2018), on a global 0.5° grid. ClimaLand applies the withdrawal to the land
surface as irrigation, repeated every year.

Huang et al. (2018) reconstructed the monthly water use of six sectors for 1971–2010 by
downscaling the country-scale withdrawals of FAO AQUASTAT (state-scale USGS estimates in
the United States). For irrigation, they distributed the withdrawals in space and time
with the simulations of four global hydrological models (H08, LPJmL, PCR-GLOBWB and
WaterGAP), which gives one dataset for each model. The irrigation consumption, the part
of the withdrawal that evaporates, is from the estimates of the same four models.

The `create_artifact.jl` script downloads `irrigation water use v2.7z` (296 MB) from
Zenodo and checks its SHA-256. It then creates the artifact:

| File | Content | Size |
|---|---|---|
| `huang2018_irrigation_2001_2010.nc` | `withdrawal(lon, lat, time)` and `consumption(lon, lat, time)`, mm day⁻¹ | 2.5 MB |

## Method

- The source gives the monthly water use in mm per month on 64,028 land cells of a 0.5°
  grid (centers at ±0.25° and ±0.75°, 55.75°S to 83.25°N). We take the depth to be per
  unit area of the whole 0.5° cell, which the paper does not state: summed with the whole
  cell areas, the withdrawal of each model over 2001–2010 is 2,604–2,619 km³ yr⁻¹, in line
  with the paper's 68 % share of irrigation in a global withdrawal that grew from 2,500 to
  4,000 km³ yr⁻¹ over 1971–2010.
- For each model and each cell, each calendar month is converted to mm day⁻¹ with the
  length of the month and averaged over 2001–2010. The four models are then averaged.
  Where a model has no data in a cell (686 cells for the PCR-GLOBWB withdrawal, 878 for
  its consumption, 1 for H08), the mean is over the other models. Three cells of the
  PCR-GLOBWB withdrawal miss some months; the climatology of those cells averages the
  years with data.
- The result is written on the full 720 × 360 grid. Cells outside the 64,028 source
  cells, such as the ocean and Antarctica, are NaN.
- The 12 time steps are dated at the middle of each month of the year 2000, so that
  ClimaLand repeats them every year with
  `LinearInterpolation(PeriodicCalendar(Year(1), DateTime(2000)))`.

Global totals of the climatology: withdrawal 2,610 km³ yr⁻¹, consumption 1,129 km³ yr⁻¹.

## License

The source data is distributed under the Creative Commons Attribution 4.0 International
license (CC BY 4.0), and so is this artifact.

## References

Huang, Z., et al. (2018). Reconstruction of global gridded monthly sectoral water
withdrawals for 1971–2010 and analysis of their spatiotemporal
patterns. Hydrology and Earth System Sciences, 22, 2117–2133.
https://doi.org/10.5194/hess-22-2117-2018

Data: Huang, Z., et al. (2018). Global gridded monthly sectoral water use dataset for
1971–2010: v2. Zenodo. https://doi.org/10.5281/zenodo.1209296
