# C/opt/huber and C/opt/adaptive: the robust exponential curve fit. The data (curve fitting's, with 30 % of the points
# moved up by +1, chosen by seed 4245) and the kernel (SOB's `Huber2oKernel` of width 0.05) are copied from
# SmoothOptimizerBenchmark `src/problems/curve_fitting_robust.jl` at 1dd96bb. The residuals here carry the parent's
# hand-written Jacobian (`expfit_resjac`, curve_fitting.jl), so that the derivatives are not a second difference.
#
# The adaptive row: NLLSModel has no adaptive Huber kernel; its adaptive kernels are ContaminatedGaussian and
# GaussianPlusUniform. The row uses a GaussianPlusUniform, optimized jointly with the curve (the kernel is the model's
# first variable). Its starting parameters were chosen for this suite: σ = 0.05 (the Huber width), inlier weight 0.7
# (the data's inlier fraction) and a uniform density over a volume of 2 (residuals between about −0.5 and 1.5).

const EXP_OUTLIER_FRACTION = 0.3
const EXP_OUTLIER_OFFSET = 1.0
const EXP_HUBER_WIDTH = 0.05
const EXP_OUTLIER_SEED = 4245

function generate_exp_outlier_data(n_points::Int)
    t_pts, y_data = generate_exp_data(n_points)
    outliers = sort(randperm(MersenneTwister(EXP_OUTLIER_SEED), n_points)[1:round(Int, EXP_OUTLIER_FRACTION * n_points)])
    y_data[outliers] .+= EXP_OUTLIER_OFFSET
    return t_pts, y_data, outliers
end

const exp_huber_kernel = Huber2oKernel(EXP_HUBER_WIDTH)

struct HuberExpFit <: AbstractResidual
    t::Float64
    y::Float64
end
NLLSModel.ndeps(::HuberExpFit) = static(1)
NLLSModel.nres(::HuberExpFit) = static(1)
NLLSModel.varindices(::HuberExpFit) = SVector(1)
NLLSModel.getvars(::HuberExpFit, vars::AbstractVector) = (vars[1]::SVector{3, Float64},)
NLLSModel.computeresidual(res::HuberExpFit, p) = SVector(p[1] * exp(-p[2] * res.t) + p[3] - res.y)
NLLSModel.computeresjac(::StaticInt{1}, res::HuberExpFit, p::SVector{3, Float64}) = expfit_resjac(res.t, res.y, p)
NLLSModel.robustkernel(::HuberExpFit) = exp_huber_kernel
Base.eltype(::HuberExpFit) = Float64

function build_curve_fitting_huber(n_points::Int)
    t_pts, y_data, _ = generate_exp_outlier_data(n_points)
    model = Model(SVector{3, Float64}, HuberExpFit)
    addvariable!(model, SVector(1.0, 1.0, 1.0))
    for i in 1:n_points
        addcost!(model, HuberExpFit(t_pts[i], y_data[i]))
    end
    return (; model, start = copy(model.variables))
end

const AdaptiveKernel = GaussianPlusUniform{Float64, 1}

struct AdaptiveExpFit <: AbstractAdaptiveResidual
    t::Float64
    y::Float64
end
NLLSModel.ndeps(::AdaptiveExpFit) = static(2)
NLLSModel.nres(::AdaptiveExpFit) = static(1)
NLLSModel.varindices(::AdaptiveExpFit) = SVector(1, 2)
NLLSModel.getvars(::AdaptiveExpFit, vars::AbstractVector) = (vars[1]::AdaptiveKernel, vars[2]::SVector{3, Float64})
NLLSModel.computeresidual(res::AdaptiveExpFit, p) = SVector(p[1] * exp(-p[2] * res.t) + p[3] - res.y)
NLLSModel.computeresjac(varflags, res::AdaptiveExpFit, p::SVector{3, Float64}) = expfit_resjac(res.t, res.y, p)
Base.eltype(::AdaptiveExpFit) = Float64

function build_curve_fitting_adaptive(n_points::Int)
    t_pts, y_data, _ = generate_exp_outlier_data(n_points)
    model = Model(Union{AdaptiveKernel, SVector{3, Float64}}, AdaptiveExpFit)
    addvariable!(model, GaussianPlusUniform(EXP_HUBER_WIDTH, 1 - EXP_OUTLIER_FRACTION, static(1); volume=2.0))
    addvariable!(model, SVector(1.0, 1.0, 1.0))
    for i in 1:n_points
        addcost!(model, AdaptiveExpFit(t_pts[i], y_data[i]))
    end
    return (; model, start = copy(model.variables))
end
