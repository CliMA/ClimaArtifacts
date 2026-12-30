struct LandRTBL
    a_w1::Any
    a_b1::Any
    a_w2::Any
    a_b2::Any
    sum_fvh::Any
    fh::Any
    Kdiff::Any
end
Flux.@layer LandRTBL

function reflected(α_leaf, α_g, T)
    α_c = α_leaf * (1 - T)# As LAI -> ∞, T -> 0, canopy albedo approaches leaf albedo. As LAI -> 0, α_c -> 0
    gs_sum = T/(1-α_c*α_g)
    R = α_c + T*α_g*gs_sum
    S_abs = (1-α_g)*gs_sum
    C_abs = (1-α_c-T)*(α_g*gs_sum+1) # How to ensure that this is positive?
    return R
end

function compute_fapar(α_leaf, α_g, T)
    α_c = α_leaf * (1 - T)# As LAI -> ∞, T -> 0, canopy albedo approaches leaf albedo. As LAI -> 0, α_c -> 0
    gs_sum = T/(1-α_c*α_g)
    R = α_c + T*α_g*gs_sum
    S_abs = (1-α_g)*gs_sum
    C_abs = (1-α_c-T)*(α_g*gs_sum+1) # How to ensure that this is positive?
    return C_abs
end

function (mRT::LandRTBL)(x̂, c, α_g)
    α = sigmoid(mRT.a_w2 * leakyrelu.(mRT.a_w1 * x̂ .+ mRT.a_b1) .+ mRT.a_b2)
    μ = c[[2], :]
    LAI = c[[1], :]
    f_diff = c[[3], :]
    sum_fvh = sigmoid(mRT.sum_fvh)
    fh = sigmoid(mRT.fh) .* sum_fvh
    G = @. fh * μ + (1-sum_fvh) * 1/2 + (sum_fvh - fh) * 2/π * sin(acos(μ))
    K_dir = min.(G ./ μ, 100.0f0)
    K_diff = relu(mRT.Kdiff)
    transmitted_fraction =
        @. exp(-K_dir * LAI) * (1 - f_diff) + f_diff * exp(- K_diff * LAI)
    upwelling = @. reflected(α, α_g, transmitted_fraction)
    fapar = @. compute_fapar(α, α_g, transmitted_fraction)
    return vcat(upwelling, fapar[[1], :])
end

function get_α(m, x̂)
    return sigmoid(mRT.a_w2 * leakyrelu.(mRT.a_w1 * x̂ .+ mRT.a_b1) .+ mRT.a_b2)
end


## Metrics
function compute_r2(y, y_hat, dims)
    ss_res = sum((y .- y_hat) .^ 2, dims = dims)
    ss_tot = sum((y .- mean(y)) .^ 2, dims = dims)
    return @. 1.0 - (ss_res / ss_tot)
end
function compute_bias(y, y_hat, dims)
    return mean(y .- y_hat, dims = dims)
end

function compute_rmse(y, y_hat, dims)
    return sqrt.(mean((y .- y_hat) .^ 2, dims = dims))
end

function compute_fractional_bias(y, y_hat, dims)
    bias = compute_bias(y, y_hat, dims)
    return bias ./ mean(y, dims = dims)
end

function compute_fractional_rmse(y, y_hat, dims)
    rmse = compute_rmse(y, y_hat, dims)
    return rmse ./ mean(y, dims = dims)
end
