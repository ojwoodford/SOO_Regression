# RT: costs of run-time size. A chain of 2-vectors stored as `Vector{Float64}` (their size known only at run time),
# following the pattern of NLLSModel `test/runtimeblocks.jl` (`ChainRes`, `chainproblem`), at a length whose fill takes
# about 1 ms (the size check of R4).

struct RTChainRes <: AbstractResidual
    meas::SVector{2, Float64}
    i::Int
    j::Int
end
CostInterface.ndeps(::RTChainRes) = static(2)
CostInterface.nres(::RTChainRes) = static(2)
CostInterface.varindices(r::RTChainRes) = SVector(r.i, r.j)
if HASVARTYPES
    CostInterface.vartypes(::Type{<:RTChainRes}) = Tuple{Vector{Float64}, Vector{Float64}}
else
    CostInterface.getvars(r::RTChainRes, vars::AbstractVector) = (vars[r.i]::Vector{Float64}, vars[r.j]::Vector{Float64})
end
CostInterface.computeresidual(r::RTChainRes, a, b) = SVector(a[1] - b[1] + 0.1 * a[2] * b[2], a[2] - b[2]) - r.meas
Base.eltype(::RTChainRes) = Float64

function build_runtimeblocks(n::Int)
    model = newmodel(Vector{Float64}, RTChainRes)
    for i in 1:n
        addvariable!(model, [sin(i), cos(2i)])
    end
    for i in 1:n-1
        addcost!(model, RTChainRes(SVector(0.1i, -0.2), i, i + 1))
    end
    return (; model, start = deepcopy(model.variables))
end
