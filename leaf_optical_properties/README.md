This directory can be used to obtain the input features and other training data for an environmentally-informed Beer-Lambert model.
Note that you need to download the albedo data and fapar data (what we are trying to predict) first. You also will need access to 
ERA5 data (as used by ClimaLand `prescribed_forcing_era` function) and the output of a ClimaLand simulation covering 2009 with diagnostics
of Vcmax25 (vcmax25) and effective soil water content (rswc). For those at Caltech, this means being on the clima computer.

1. You need to download the MODIS data. Navigate to ./MODIS and install the necessary python packages, then run the script as indicated at the top of the file.
   This file will download MODIS data for black sky and white sky albedo in the visual and near-infrared bands along with snow cover fraction, and it filters
   the data for pixels with high quality albedo data and low snow coverage. It also regrids the data to a 1deg by 1deg resolution.
2. You need to download the HiQ-FAPAR dataset. First, navigate to here: https://zenodo.org/records/18435572 and download the year of data you need (2009 if you 
   change nothing else). Move that file to ./HiQ_fapar and unzip it. Move the tiff files into the directory ./HiQ_fapar/tiff_data. Then run preprocess_fapar.jl.
   You will need gdal installed.
3. Move swc_8d_data.nc and vcmax25_8d_data.nc files to this directory after running the model with 8d diagnostics, including VCmax25.
4. Run preprocess_data.jl
5. Run train.jl # uses models.jl, data.jl
6. Explore the predicted global maps using create_albedo_map.jl # uses models.jl
7. Add the leaf_optical_properties.nc file to ClimaArtifacts to use in ClimaLand.

1. Credit to Stella Wu for writing the downloading sript for MODIS data; MODIS data: Schaaf,  Crystal, &amp; Wang,  Zhuosen. (2021). MODIS/Terra+Aqua BRDF/Albedo Albedo Daily L3 Global 0.05Deg CMG V061 [Data set]. NASA Land Processes Distributed Active Archive Center. https://doi.org/10.5067/MODIS/MCD43C3.061
 Date Accessed: 2026-12-11
2. Kai Yan, Xinpei Yu, Jinxiu Liu, Jingrui Wang, Xiuzhi Chen, Jiabin Pu, Marie Weiss, & Ranga B. Myneni. (2026). HiQ-FPAR: a High-Quality and Value-added MODIS Global FPAR Product from 2000 to 2023 [Dataset]. Zenodo. https://doi.org/10.5281/zenodo.18435572
