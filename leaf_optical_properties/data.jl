x_train = zeros(FT, N_tr, m_features);
c_train = zeros(FT, N_tr, m_context);
y_train = zeros(FT, N_tr, m_pred);
a_g_train = zeros(FT, N_tr, 2);
x_val = zeros(FT, N_val, m_features);
c_val = zeros(FT, N_val, m_context);
y_val = zeros(FT, N_val, m_pred);
a_g_val = zeros(FT, N_val, 2);
train_id = 1:1:N_tr
val_id = (N_tr+1):1:(N_tr+N_val)

outlier = df[train_id, "blue_sky_vis"] .> 0.1
df[train_id[outlier], "blue_sky_vis"] .= 0.1

for (i, f) in enumerate(features)
    x_train[:, i] .= df[train_id, f];
    x_val[:, i] .= df[val_id, f];
end
for (i, f) in enumerate(to_pred)
    y_train[:, i] .= df[train_id, f];
    y_val[:, i] .= df[val_id, f];
end
for (i, f) in enumerate(context)
    c_train[:, i] .= df[train_id, f];
    c_val[:, i] .= df[val_id, f];
end
x̄_train = mean(x_train, dims = 1)
σ_train = std(x_train, dims = 1)
max_train = maximum(x_train, dims = 1)
min_train = minimum(x_train, dims = 1)
x̂_train = permutedims((x_train .- x̄_train) ./ σ_train, (2, 1));
a_g_train[:, 1] .= df[train_id, "a_par_g"];
a_g_train[:, 2] .= df[train_id, "a_nir_g"];
â_g_train = permutedims(a_g_train, (2, 1))
ĉ_train = permutedims(c_train, (2, 1))
ŷ_train = permutedims(y_train, (2, 1))


x̂_val = permutedims((x_val .- x̄_train) ./ σ_train, (2, 1));
a_g_val[:, 1] .= df[val_id, "a_par_g"];
a_g_val[:, 2] .= df[val_id, "a_nir_g"];
ĉ_val = permutedims(c_val, (2, 1))
ŷ_val = permutedims(y_val, (2, 1))
â_g_val = permutedims(a_g_val, (2, 1))

train_loader = DataLoader(
    (data = x̂_train, context = ĉ_train, ground = â_g_train, label = ŷ_train);
    batchsize = 10000,
)
