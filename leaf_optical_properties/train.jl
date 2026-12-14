using Flux
using CSV
using DataFrames
using Statistics
using StatsBase
using CairoMakie
using MLUtils
using PairPlots
using Random
using JLD2
Random.seed!(3)
include("models.jl")
FT = Float32
LR = FT(0.003)
N_epochs = 120
df = CSV.read("output.csv", DataFrame);
N = length(df.f0)
N_tr = Int(round(0.5*N))
N_val = Int(round(0.3*N))
features = ["f0", "ann_precip", "tree_share", "gs_vpd", "gs_length", "vcmax25"]
to_pred = ["blue_sky_vis", "blue_sky_nir", "fapar"] # the two albedos must come first
context = ["lai", "μ", "f_diff"]
suffix = ""
m_context = length(context)
m_features = length(features)
m_pred = length(to_pred)
m = m_features # first layer m-> m2
m2 = m*2 # number of elements in second layer m2 -> m_pred
include("data.jl")
w = FT.((1, 1, 1))
agg(Δ; weights = w) = mean(Δ .* weights)

mRT = LandRTBL(
    randn(FT, (m2, m)) .* FT(0.1),
    randn(FT, (m2, 1)) .* FT(0.1),
    randn(FT, (m_pred-1, m2)) .* FT(0.1),
    randn(FT, (m_pred-1, 1)) .* FT(0.1),
    randn(FT, (1, 1)) .* FT(0.1),
    randn(FT, (1, 1)) .* FT(0.1),
    randn(FT, (1, 1)) .* FT(0.1),
)

train_loss(model, x, obs; c = ĉ_train, a_g = â_g_train) =
    Flux.mse(model(x, c, a_g), obs; agg = agg)

val_loss(model, x, obs; c = ĉ_val, a_g = â_g_val) = train_loss(model, x, obs; c, a_g)
@show train_loss(mRT, x̂_train, ŷ_train)


opt = Flux.setup(Adam(FT(LR), FT.((0.9, 0.99)), FT(1e-8)), mRT)
train_loss_values = []
val_loss_values = []
for epoch = 1:N_epochs
    for chunk in train_loader
        chunk_train_loss(model, x, obs; c = chunk.context, a_g = chunk.ground) =
            Flux.mse(model(x, c, a_g), obs)
        Flux.train!(chunk_train_loss, mRT, [(chunk.data, chunk.label)], opt)
    end
    @show epoch
    push!(train_loss_values, train_loss(mRT, x̂_train, ŷ_train))
    push!(val_loss_values, val_loss(mRT, x̂_val, ŷ_val))
end


pred = mRT(x̂_train, ĉ_train, â_g_train)
fig = Figure()
ax = Axis(fig[1, 1], xlabel = "Training iteration mod 10", ylabel = "Log10(MSE)")
lines!(ax, log10.(train_loss_values))
lines!(ax, log10.(val_loss_values))
save("training_curves$(suffix).png", fig)

fig = Figure(size = (1000, 1500))
ax = Axis(fig[1, 1], xlabel = "Observed α", ylabel = "Predicted α", title = "Visual")
h = fit(Histogram, (ŷ_train[1, :], pred[1, :]), (0:0.01:0.2, 0:0.01:0.2))
hm = heatmap!(ax, h.edges[1], h.edges[2], h.weights; colormap = :viridis)
Colorbar(fig[1, 2], hm, label = "Count")
lines!(ax, ŷ_train[1, :], ŷ_train[1, :], color = :red, linestyle = :dash)
xlims!(ax, (0, 0.15))
ylims!(ax, (0, 0.15))

ax2 = Axis(fig[2, 1], xlabel = "Observed α", ylabel = "Predicted α", title = "NIR")
h = fit(Histogram, (ŷ_train[2, :], pred[2, :]), (0:0.01:0.4, 0:0.01:0.4))
hm = heatmap!(ax2, h.edges[1], h.edges[2], h.weights; colormap = :viridis)
Colorbar(fig[2, 2], hm, label = "Count")
lines!(ax2, ŷ_train[2, :], ŷ_train[2, :], color = :red, linestyle = :dash)
xlims!(ax2, (0.1, 0.3))
ylims!(ax2, (0.1, 0.3))

ax2 = Axis(fig[3, 1], xlabel = "Observed FPAR", ylabel = "Predicted FPAR", title = "")
h = fit(Histogram, (ŷ_train[3, :], pred[3, :]), (0:0.01:1, 0:0.01:1))
hm = heatmap!(ax2, h.edges[1], h.edges[2], h.weights; colormap = :viridis)
Colorbar(fig[3, 2], hm, label = "Count")
lines!(ax2, ŷ_train[3, :], ŷ_train[3, :], color = :red, linestyle = :dash)
xlims!(ax2, (0.0, 1.0))
ylims!(ax2, (0.0, 1.0))
save("obs_v_pred$(suffix).png", fig)

α = get_α(mRT, x̂_train)
fig = Figure(size = (1000, 1500))
ax = Axis(fig[1, 1], xlabel = "Leaf Albedo")
hist!(ax, α[1, :], bins = 100, label = "Vis/PAR")
hist!(ax, α[2, :], bins = 100, label = "NIR")
axislegend(ax, position = :rt)
ax = Axis(fig[2, 1], xlabel = "Ground Albedo")
hist!(ax, â_g_train[1, :], bins = 100, label = "Vis/PAR")
hist!(ax, â_g_train[2, :], bins = 100, label = "NIR")
axislegend(ax, position = :rt)
ax = Axis(fig[3, 1], xlabel = "Obs Land Albedo")
hist!(ax, ŷ_train[1, :], bins = 100, label = "Vis/PAR")
hist!(ax, ŷ_train[2, :], bins = 100, label = "NIR")
axislegend(ax, position = :rt)
save("albedo$(suffix).png", fig)

fig = Figure(size = (1000, 1500))
ax = Axis(fig[1, 1], xlabel = "Predicted", ylabel = "Residual")
h = fit(Histogram, (pred[1, :], pred[1, :] .- ŷ_train[1, :]), (0:0.01:0.3, -0.3:0.01:0.3))
hm = heatmap!(ax, h.edges[1], h.edges[2], h.weights; colormap = :viridis)
Colorbar(fig[1, 2], hm, label = "Count")
lines!(ax, pred[1, :], zeros(length(pred[1, :])), color = :red, linestyle = :dash)
xlims!(ax, (0, 0.15))
ylims!(ax, (-0.1, 0.1))
ax2 = Axis(fig[2, 1], xlabel = "Predicted", ylabel = "Residual")
h = fit(Histogram, (pred[2, :], pred[2, :] .- ŷ_train[2, :]), (0:0.01:0.3, -0.3:0.01:0.3))
hm = heatmap!(ax2, h.edges[1], h.edges[2], h.weights; colormap = :viridis)
Colorbar(fig[2, 2], hm, label = "Count")
lines!(ax2, pred[2, :], zeros(length(pred[2, :])), color = :red, linestyle = :dash)
xlims!(ax2, (0.1, 0.3))
ylims!(ax2, (-0.15, 0.15))

ax2 = Axis(fig[3, 1], xlabel = "Predicted", ylabel = "Residual")
h = fit(Histogram, (pred[3, :], pred[3, :] .- ŷ_train[3, :]), (0.0:0.01:1.0, -0.5:0.01:0.5))
hm = heatmap!(ax2, h.edges[1], h.edges[2], h.weights; colormap = :viridis)
Colorbar(fig[3, 2], hm, label = "Count")
lines!(ax2, pred[3, :], zeros(length(pred[3, :])), color = :red, linestyle = :dash)
xlims!(ax2, (0.0, 1.0))
ylims!(ax2, (-0.5, 0.5))
save("pred_v_res$(suffix).png", fig)


fig = pairplot(df[train_id, ["blue_sky_vis", "blue_sky_nir", "fapar", features...]])
save("pp$(suffix).png", fig)

tmp = df[
    train_id,
    ["blue_sky_vis", "blue_sky_nir", "fapar", features..., "lat", "lon", "lai"],
]
tmp[!, "vis_error"] = pred[1, :] .- ŷ_train[1, :]
tmp[!, "nir_error"] = pred[2, :] .- ŷ_train[2, :]
tmp[!, "fpar_error"] = pred[3, :] .- ŷ_train[3, :]
tmp[!, "vis_pred"] = pred[1, :]
tmp[!, "nir_pred"] = pred[2, :]
tmp[!, "fpar_pred"] = pred[3, :]

fig = pairplot(tmp[:, ["vis_pred", "nir_pred", "fpar_pred", features...]])
save("pp_pred$(suffix).png", fig)

fig = pairplot(
    tmp[
        :,
        ["vis_error", "nir_error", "fpar_error", "blue_sky_vis", "blue_sky_nir", "fapar"],
    ],
)
save("pp_error$(suffix).png", fig)



fig = Figure(size = (1000, 1500))
ax = Axis(fig[1, 1], xlabel = "LAI", ylabel = "vis error")
h = fit(Histogram, (tmp[!, "lai"], pred[1, :] .- ŷ_train[1, :]), (2:0.1:6, -0.3:0.01:0.3))
hm = heatmap!(ax, h.edges[1], h.edges[2], h.weights; colormap = :viridis)
Colorbar(fig[1, 2], hm, label = "Count")
xlims!(ax, (2, 6))
ylims!(ax, (-0.1, 0.1))
ax2 = Axis(fig[2, 1], xlabel = "LAI", ylabel = "nir error")
h = fit(Histogram, (tmp[!, "lai"], pred[2, :] .- ŷ_train[2, :]), (2:0.1:6, -0.3:0.01:0.3))
hm = heatmap!(ax2, h.edges[1], h.edges[2], h.weights; colormap = :viridis)
Colorbar(fig[2, 2], hm, label = "Count")
xlims!(ax2, (2, 6))
ylims!(ax2, (-0.15, 0.15))

ax2 = Axis(fig[3, 1], xlabel = "LAI", ylabel = "fpar error")
h = fit(Histogram, (tmp[!, "lai"], pred[3, :] .- ŷ_train[3, :]), (2:0.1:6, -0.5:0.01:0.5))
hm = heatmap!(ax2, h.edges[1], h.edges[2], h.weights; colormap = :viridis)
Colorbar(fig[3, 2], hm, label = "Count")
xlims!(ax2, (2, 6))
ylims!(ax2, (-0.5, 0.5))
save("error_vs_lai$(suffix).png", fig)

fig = Figure(size = (1000, 1500))
ax = Axis(fig[1, 1], xlabel = "lat", ylabel = "vis error")
h = fit(Histogram, (tmp[!, "lat"], pred[1, :] .- ŷ_train[1, :]), (-55:1:69, -0.3:0.01:0.3))
hm = heatmap!(ax, h.edges[1], h.edges[2], h.weights; colormap = :viridis)
Colorbar(fig[1, 2], hm, label = "Count")
xlims!(ax, (-55, 69))
ylims!(ax, (-0.1, 0.1))
ax2 = Axis(fig[2, 1], xlabel = "lat", ylabel = "nir error")
h = fit(Histogram, (tmp[!, "lat"], pred[2, :] .- ŷ_train[2, :]), (-55:1:69, -0.3:0.01:0.3))
hm = heatmap!(ax2, h.edges[1], h.edges[2], h.weights; colormap = :viridis)
Colorbar(fig[2, 2], hm, label = "Count")
xlims!(ax2, (-55, 69))
ylims!(ax2, (-0.15, 0.15))

ax2 = Axis(fig[3, 1], xlabel = "lat", ylabel = "fpar error")
h = fit(Histogram, (tmp[!, "lat"], pred[3, :] .- ŷ_train[3, :]), (-55:1:69, -0.5:0.01:0.5))
hm = heatmap!(ax2, h.edges[1], h.edges[2], h.weights; colormap = :viridis)
Colorbar(fig[3, 2], hm, label = "Count")
xlims!(ax2, (-55, 69))
ylims!(ax2, (-0.5, 0.5))
save("error_vs_lat$(suffix).png", fig)

fig = Figure(size = (1000, 1500))
ax = Axis(fig[1, 1], xlabel = "ag", ylabel = "vis error")
h = fit(
    Histogram,
    (â_g_train[1, :], pred[1, :] .- ŷ_train[1, :]),
    (0.04:0.01:0.25, -0.3:0.01:0.3),
)
hm = heatmap!(ax, h.edges[1], h.edges[2], h.weights; colormap = :viridis)
Colorbar(fig[1, 2], hm, label = "Count")
xlims!(ax, (0.04, 0.25))
ylims!(ax, (-0.1, 0.1))
ax2 = Axis(fig[2, 1], xlabel = "ag", ylabel = "nir error")
h = fit(
    Histogram,
    (â_g_train[1, :], pred[2, :] .- ŷ_train[2, :]),
    (0.04:0.01:0.25, -0.3:0.01:0.3),
)
hm = heatmap!(ax2, h.edges[1], h.edges[2], h.weights; colormap = :viridis)
Colorbar(fig[2, 2], hm, label = "Count")
xlims!(ax2, (0.04, 0.25))
ylims!(ax2, (-0.15, 0.15))

ax2 = Axis(fig[3, 1], xlabel = "ag", ylabel = "fpar error")
h = fit(
    Histogram,
    (â_g_train[1, :], pred[3, :] .- ŷ_train[3, :]),
    (0.04:0.01:0.25, -0.5:0.01:0.5),
)
hm = heatmap!(ax2, h.edges[1], h.edges[2], h.weights; colormap = :viridis)
Colorbar(fig[3, 2], hm, label = "Count")
xlims!(ax2, (0.04, 0.25))
ylims!(ax2, (-0.5, 0.5))
save("error_vs_ag$(suffix).png", fig)



# Training metrics
@show compute_r2(ŷ_train, pred, 2)
@show compute_bias(ŷ_train, pred, 2)
@show compute_rmse(ŷ_train, pred, 2)
@show compute_fractional_bias(ŷ_train, pred, 2)
@show compute_fractional_rmse(ŷ_train, pred, 2)

val_pred = mRT(x̂_val, ĉ_val, â_g_val);
@show compute_r2(ŷ_val, val_pred, 2)
@show compute_bias(ŷ_val, val_pred, 2)
@show compute_rmse(ŷ_val, val_pred, 2)
@show compute_fractional_bias(ŷ_val, val_pred, 2)
@show compute_fractional_rmse(ŷ_val, val_pred, 2)

@save "model.jld2" mRT x̄_train σ_train max_train min_train features
