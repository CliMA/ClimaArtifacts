using ClimaArtifactsHelper

outdir = "leaf_optical_properties"
create_artifact_guided(outdir; artifact_name = basename(@__DIR__))
