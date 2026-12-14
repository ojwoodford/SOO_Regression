# C: exponential curve fit a·exp(−b·t) + c − y in one SVector{3} variable. The residual and the data generator (seed 42)
# are copied from SmoothOptimizerBenchmark `src/problems/curve_fitting.jl` at 1dd96bb, at its largest size (65536
# points), start (1, 1, 1). SOB's residual is differentiated by NLLSModel's autodiff: that is the C/opt/autodiff row
# (`ExpFitResidual`). The parent rows use `ExpFitAnalytic`, the same residual with a hand-written Jacobian (written for
# this suite, as the spec asks for analytic derivatives).

struct ExpFitResidual <: AbstractResidual
    t::Float64
    y::Float64
end
CostInterface.ndeps(::ExpFitResidual) = static(1)
CostInterface.nres(::ExpFitResidual) = static(1)
CostInterface.varindices(::ExpFitResidual) = SVector(1)
if HASVARTYPES
    CostInterface.vartypes(::Type{<:ExpFitResidual}) = Tuple{SVector{3, Float64}}
else
    CostInterface.getvars(::ExpFitResidual, vars::AbstractVector) = (vars[1]::SVector{3, Float64},)
end
CostInterface.computeresidual(res::ExpFitResidual, p) = SVector(p[1] * exp(-p[2] * res.t) + p[3] - res.y)
Base.eltype(::ExpFitResidual) = Float64

# The residual and its Jacobian [e, −a·t·e, 1], e = exp(−b·t)
@inline function expfit_resjac(t::Float64, y::Float64, p::SVector{3, Float64})
    e = exp(-p[2] * t)
    return SVector(p[1] * e + p[3] - y), SMatrix{1, 3, Float64, 3}(e, -p[1] * t * e, 1.0)
end

struct ExpFitAnalytic <: AbstractResidual
    t::Float64
    y::Float64
end
CostInterface.ndeps(::ExpFitAnalytic) = static(1)
CostInterface.nres(::ExpFitAnalytic) = static(1)
CostInterface.varindices(::ExpFitAnalytic) = SVector(1)
if HASVARTYPES
    CostInterface.vartypes(::Type{<:ExpFitAnalytic}) = Tuple{SVector{3, Float64}}
else
    CostInterface.getvars(::ExpFitAnalytic, vars::AbstractVector) = (vars[1]::SVector{3, Float64},)
end
CostInterface.computeresidual(res::ExpFitAnalytic, p) = SVector(p[1] * exp(-p[2] * res.t) + p[3] - res.y)
CostInterface.computeresjac(::StaticInt{1}, res::ExpFitAnalytic, p::SVector{3, Float64}) = expfit_resjac(res.t, res.y, p)
Base.eltype(::ExpFitAnalytic) = Float64

function generate_exp_data(n_points::Int)
    rng = MersenneTwister(42)
    t_pts = range(0.0, 2.0, length=n_points)
    a_true, b_true, c_true = 2.0, 1.5, 0.5
    y_data = [a_true * exp(-b_true * t) + c_true + 0.02 * randn(rng) for t in t_pts]
    return collect(t_pts), y_data
end

function build_curve_fitting(n_points::Int, ::Type{R}) where {R}
    t_pts, y_data = generate_exp_data(n_points)
    model = newmodel(SVector{3, Float64}, R)
    addvariable!(model, SVector(1.0, 1.0, 1.0))
    for i in 1:n_points
        addcost!(model, R(t_pts[i], y_data[i]))
    end
    return (; model, start = copy(model.variables))
end
