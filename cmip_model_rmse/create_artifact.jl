# Create the cmip_model_rmse artifact from the files downloaded by
# download_data.py. See README.md for its content and how to run this script.

import ClimaArtifactsHelper

include("load_data.jl")
include("rmse.jl")

output_dir = "cmip_model_rmse_v2_artifact"

isdir(DATA_DIR) || error("$DATA_DIR not found. Run download_data.py first.")
rm(PREPROCESSED_DIR; recursive = true, force = true)
foreach(preprocess, input_files())

if isdir(output_dir)
    @warn "$output_dir already exists. Content will end up in the artifact and may be overwritten."
    @warn "Abort this calculation, unless you know what you are doing."
else
    mkdir(output_dir)
end

for varname in ("pr", "rlut", "rsut")
    @info "Computing the RMSEs of $varname"
    for (period, rows) in rmse_rows(varname)
        # File names expected by ClimaCoupler
        path = joinpath(output_dir, "$(varname)_rmse_amip_$(varname)_$(period).csv")
        write_csv(path, rows)
    end
end

@info "Data files generated!"
ClimaArtifactsHelper.create_artifact_guided(output_dir; artifact_name = "cmip_model_rmse")
