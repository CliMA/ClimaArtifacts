# RMSE for CMIP6 AMIP and nextGEMS models

This artifact, `cmip_model_rmse`, contains the root mean square error (RMSE) of the
seasonal climatologies of precipitation (`pr`), top-of-atmosphere (TOA) outgoing longwave
radiation (`rlut`), and TOA outgoing shortwave radiation (`rsut`) for CMIP6 AMIP models and
for the nextGEMS cycle 3 runs of ICON and IFS, compared with GPCP v2.3 and CERES EBAF Ed4.2
observations.

The RMSEs are computed with ClimaAnalysis by `create_artifact.jl` from the model output and
observations in the data repository of
[Wills and Schneider (2024)](https://data.caltech.edu/records/z24s9-nqc90), following its
MATLAB script `cmip_rmse_analysis.m`. Except for the row `CNRM-CM6-1` (see the notes below),
all RMSEs agree with those computed by the MATLAB script to a relative difference of 2e-15
or less.

## Files

For each variable `<var>` (`pr`, `rlut`, `rsut`), there are three CSV files. Each file
starts with the header `# Model,DJF,MAM,JJA,SON,ANN`, followed by one row per model with the
RMSE of each season and of the annual mean (`ANN`).
The units are mm/day for `pr` and W m^-2 for `rlut` and `rsut`.

| File | RMSE of |
|---|---|
| `<var>_rmse_amip_<var>_amip.csv` | The 20-year model climatology, Dec 1994 - Nov 2014 |
| `<var>_rmse_amip_<var>_amip_5yr.csv` | The 5-year model climatology, Dec 2009 - Nov 2014 |
| `<var>_rmse_amip_<var>_amip_1yr.csv` | Each 1-year model climatology of Dec 1994 - Nov 2014, averaged over the 20 years |

The years in the table are those of the AMIP models. See the notes for those of nextGEMS.

In all files, the model climatologies are compared against the Dec 2000 - Nov 2020
observational climatology, and the RMSE is area weighted.

The models are:
```
ACCESS-CM2, ACCESS-ESM1-5, BCC-CSM2-MR, BCC-ESM1, CAMS-CSM1-0, CIESM, CNRM-CM6-1,
CNRM-CM6-1-HR, CNRM-ESM2-1, FGOALS-f3-L, GISS-E2-2-G, HadGEM3-GC31-LL, HadGEM3-GC31-MM,
INM-CM4-8, INM-CM5-0, KACE-1-0-G, MIROC6, MIROC-ES2L, MPI-ESM1-2-HR, MRI-ESM2-0, NESM3,
NorESM2-LM, SAM0-UNICON, UKESM1-0-LL
```
The `5yr` and `1yr` files also have the rows `nextGEMS-ICON` and `nextGEMS-IFS`.

## Notes

- `nextGEMS-ICON` uses 2021 - 2024 (its first year is dropped because of a large drift, as
  in `cmip_rmse_analysis.m`) and `nextGEMS-IFS` uses 2020 - 2022 and 2024 (the data
  repository has no 2023 for IFS). The `5yr` files have the RMSE of the climatology over
  these four years and the `1yr` files the mean of the RMSE of each year. The nextGEMS years
  run from January to December, so DJF is January, February, and December of the same year.
- The nextGEMS runs started on 20 January 2020
  ([Segura et al., 2025](https://gmd.copernicus.org/articles/18/7735/2025/)), so the first
  month of `nextGEMS-IFS` is only a partial month. It has the same weight as the other
  months, as in `cmip_rmse_analysis.m`.
- For `nextGEMS-IFS`, `rsut` is the RMSE of the net TOA shortwave radiation against CERES
  solar minus reflected shortwave radiation, as in `cmip_rmse_analysis.m`.
- The row `CNRM-CM6-1` differs from `cmip_rmse_analysis.m` and from the previous version of
  this artifact: its RMSEs are 2 to 16% larger. `cmip_rmse_analysis.m` matches files by
  substring, so `CNRM-CM6-1` in its AMIP model list also matches the CNRM-CM6-1-HR files,
  and its row is the RMSE of the average of the two runs (its CMIP6 model list writes
  `CNRM-CM6-1_` to avoid this). Here, the row is the RMSE of the CNRM-CM6-1 run alone.
- As in `cmip_rmse_analysis.m`, the precipitation of CIESM is multiplied by 1000. Its
  global mean in the file is 0.003 mm/day, compared with about 3 mm/day in other models.
- The `1yr` files are the commented-out `rmse_1yr` of `cmip_rmse_analysis.m`, averaged over
  the years. `cmip_rmse_analysis.m` has no `1yr` calculation for nextGEMS.

## Usage

To recreate the artifact:
1. Create and activate a Python virtual environment with
   `python3 -m venv cmip_model_rmse` and `source cmip_model_rmse/bin/activate`
2. In the same terminal run `pip install -r requirements.txt`
3. Download the input files with `python download_data.py`
4. Install the Julia packages with `julia --project -e 'using Pkg; Pkg.instantiate()'`
5. Create the artifact with `julia --project create_artifact.jl`

`download_data.py` downloads only the input files from the 37 GB zip of the data repository
into `sim_and_obs_data/` in the current directory. To download them elsewhere, set
`CMIP_RMSE_DOWNLOAD_DIR` for both steps 3 and 5.

`create_artifact.jl` writes the CSV files to `cmip_model_rmse_v2_artifact/`.

## Requirements
- Julia 1.13
- Python >= 3.10
- 1.2 GB of free disk space for the input files

## Citation

Wills, R. C. J., & Schneider, T. (2024). Error analysis of climate models from CMIP3 through CMIP6, including AMIP and higher-resolution models [Dataset]. CaltechDATA. https://doi.org/10.22002/z24s9-nqc90

Schneider, T., Leung, L. R., and Wills, R. C. J.: Opinion: Optimizing climate models with process knowledge, resolution, and artificial intelligence, Atmos. Chem. Phys., 24, 7041–7062, https://doi.org/10.5194/acp-24-7041-2024, 2024.

## License

Creative Commons Attribution 4.0 International, as the data repository of Wills and
Schneider (2024).
