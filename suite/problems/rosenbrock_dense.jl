# D: dense multi-dimensional Rosenbrock. Copied from SmoothOptimizerBenchmark `src/problems/rosenbrock_dense.jl` at
# 1dd96bb: a residual on each variable and one on every pair, so the Hessian is dense; start 0.5 everywhere.

const rosen_diag_w_dense = 1.2
const rosen_offdiag_w_dense = 1.0

rosen_startpoint(n::Int) = fill(0.5, n)

struct RosenDiagDense <: AbstractResidual
    weight::Float64
    varind::Int
end
Base.eltype(::RosenDiagDense) = Float64
CostInterface.ndeps(::RosenDiagDense) = static(1)
CostInterface.nres(::RosenDiagDense) = static(1)
CostInterface.varindices(res::RosenDiagDense) = res.varind
if HASVARTYPES
    CostInterface.vartypes(::Type{<:RosenDiagDense}) = Tuple{Float64}
else
    CostInterface.getvars(res::RosenDiagDense, vars::AbstractVector) = (vars[res.varind]::Float64,)
end
CostInterface.computeresidual(res::RosenDiagDense, x) = res.weight * (x - 1.0)

struct RosenOffDiagDense <: AbstractResidual
    weight::Float64
    varind::SVector{2, Int}
end
Base.eltype(::RosenOffDiagDense) = Float64
CostInterface.ndeps(::RosenOffDiagDense) = static(2)
CostInterface.nres(::RosenOffDiagDense) = static(1)
CostInterface.varindices(res::RosenOffDiagDense) = res.varind
if HASVARTYPES
    CostInterface.vartypes(::Type{<:RosenOffDiagDense}) = Tuple{Float64, Float64}
else
    CostInterface.getvars(res::RosenOffDiagDense, vars::AbstractVector) = (vars[res.varind[1]]::Float64, vars[res.varind[2]]::Float64)
end
CostInterface.computeresidual(res::RosenOffDiagDense, x, y) = res.weight * (y - x^2)

# As SOB's `build_nlls_dense`, but with `addcost!` rather than NLLSModel's internal CostStruct (rules.md 12); the costs
# are added in the same order
function build_rosenbrock_dense(n::Int)
    model = newmodel(Float64, Union{RosenDiagDense, RosenOffDiagDense})
    for x in rosen_startpoint(n)
        addvariable!(model, x)
    end
    for k in 1:n
        addcost!(model, RosenDiagDense(rosen_diag_w_dense, k))
    end
    for j in 1:n-1, k in j+1:n
        addcost!(model, RosenOffDiagDense(rosen_offdiag_w_dense, SVector(j, k)))
    end
    return (; model, start = copy(model.variables))
end
