# O: a 1D boundary-value problem (Bratu with a linear reaction term), N interior grid points a fixed spacing apart.
# Copied from SmoothOptimizerBenchmark `src/problems/ode_bvp.jl` at 1dd96bb; start u = 0.

const bratu_lambda_default = 1.0
const ODE_BVP_SPACING = 0.1
const ODE_BVP_REACTION = 4.0
const ODE_BVP_INV_H2 = 1.0 / ODE_BVP_SPACING^2

struct ODEBVPInternalResidual <: AbstractResidual
    inv_h2::Float64
    reaction::Float64
    lambda::Float64
    varind::SVector{3, Int}
end
Base.eltype(::ODEBVPInternalResidual) = Float64
CostInterface.ndeps(::ODEBVPInternalResidual) = static(3)
CostInterface.nres(::ODEBVPInternalResidual) = static(1)
CostInterface.varindices(r::ODEBVPInternalResidual) = r.varind
if HASVARTYPES
    CostInterface.vartypes(::Type{<:ODEBVPInternalResidual}) = Tuple{Float64, Float64, Float64}
else
    CostInterface.getvars(r::ODEBVPInternalResidual, vars::AbstractVector) = (vars[r.varind[1]]::Float64, vars[r.varind[2]]::Float64, vars[r.varind[3]]::Float64)
end
CostInterface.computeresidual(r::ODEBVPInternalResidual, u_prev, u_curr, u_next) =
    (-u_prev + 2.0 * u_curr - u_next) * r.inv_h2 + r.reaction * u_curr - r.lambda * exp(u_curr)

struct ODEBVPBoundaryResidual <: AbstractResidual
    inv_h2::Float64
    reaction::Float64
    lambda::Float64
    varind::SVector{2, Int}
    is_left::Bool
end
Base.eltype(::ODEBVPBoundaryResidual) = Float64
CostInterface.ndeps(::ODEBVPBoundaryResidual) = static(2)
CostInterface.nres(::ODEBVPBoundaryResidual) = static(1)
CostInterface.varindices(r::ODEBVPBoundaryResidual) = r.varind
if HASVARTYPES
    CostInterface.vartypes(::Type{<:ODEBVPBoundaryResidual}) = Tuple{Float64, Float64}
else
    CostInterface.getvars(r::ODEBVPBoundaryResidual, vars::AbstractVector) = (vars[r.varind[1]]::Float64, vars[r.varind[2]]::Float64)
end
function CostInterface.computeresidual(r::ODEBVPBoundaryResidual, u1, u2)
    if r.is_left
        return (2.0 * u1 - u2) * r.inv_h2 + r.reaction * u1 - r.lambda * exp(u1)
    else
        return (-u1 + 2.0 * u2) * r.inv_h2 + r.reaction * u2 - r.lambda * exp(u2)
    end
end

# As SOB's `build_sparse_ode_bvp_nlls` for n ≥ 3, with `addcost!` rather than NLLSModel's internal CostStruct; the costs
# of each type in the same order
function build_ode_bvp(n::Int, lambda::Float64=bratu_lambda_default)
    n >= 3 || throw(ArgumentError("build_ode_bvp: n ≥ 3"))
    inv_h2, c = ODE_BVP_INV_H2, ODE_BVP_REACTION
    model = newmodel(Float64, Union{ODEBVPBoundaryResidual, ODEBVPInternalResidual})
    for _ in 1:n
        addvariable!(model, 0.0)
    end
    addcost!(model, ODEBVPBoundaryResidual(inv_h2, c, lambda, SVector(1, 2), true))
    for i in 2:n-1
        addcost!(model, ODEBVPInternalResidual(inv_h2, c, lambda, SVector(i-1, i, i+1)))
    end
    addcost!(model, ODEBVPBoundaryResidual(inv_h2, c, lambda, SVector(n-1, n), false))
    return (; model, start = copy(model.variables))
end
