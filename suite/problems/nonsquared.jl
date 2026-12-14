# R: Rosenbrock in one SVector{2} variable as a non-residual cost (`AbstractCost` with `computecost` and a hand-written
# `computecostgradhess`), following the pattern of NLLSModel `test/nonsquaredcost.jl`. Start (−1.2, 1).

struct RosenbrockCost <: AbstractCost end
CostInterface.ndeps(::RosenbrockCost) = static(1)
CostInterface.varindices(::RosenbrockCost) = 1
if HASVARTYPES
    CostInterface.vartypes(::Type{<:RosenbrockCost}) = Tuple{SVector{2, Float64}}
else
    CostInterface.getvars(::RosenbrockCost, vars::AbstractVector) = (vars[1]::SVector{2, Float64},)
end
CostInterface.computecost(::RosenbrockCost, x) = (1 - x[1])^2 + 100 * (x[2] - x[1]^2)^2
function CostInterface.computecostgradhess(varflags, ::RosenbrockCost, x::SVector{2, Float64})
    a, b = x[1], x[2]
    d = b - a^2
    g = SVector(-2 * (1 - a) - 400 * a * d, 200 * d)
    H = SMatrix{2, 2, Float64, 4}(2 - 400 * d + 800 * a^2, -400 * a, -400 * a, 200.0)
    return (1 - a)^2 + 100 * d^2, g, H
end
Base.eltype(::RosenbrockCost) = Float64

function build_nonsquared()
    model = newmodel(SVector{2, Float64}, RosenbrockCost)
    addvariable!(model, SVector(-1.2, 1.0))
    addcost!(model, RosenbrockCost())
    return (; model, start = copy(model.variables))
end
