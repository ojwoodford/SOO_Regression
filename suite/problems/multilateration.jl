# M3, M16: multilateration in R^d. Copied from SmoothOptimizerBenchmark `src/problems/multilateration.jl` at 1dd96bb
# (the spec names it `problems/multilateration.jl`): the residual with its hand-written Jacobian, and the data generator
# with its seed (42 + d). One static SVector{d} variable, m = 4d anchors, start x = 0.

struct MultilaterationResidual{D} <: AbstractResidual
    anchor::SVector{D, Float64}
    range::Float64
end
CostInterface.ndeps(::MultilaterationResidual) = static(1)
CostInterface.nres(::MultilaterationResidual) = static(1)
CostInterface.varindices(::MultilaterationResidual) = SVector(1)
if HASVARTYPES
    CostInterface.vartypes(::Type{<:MultilaterationResidual{D}}) where {D} = Tuple{SVector{D, Float64}}
else
    CostInterface.getvars(::MultilaterationResidual{D}, vars::AbstractVector) where {D} = (vars[1]::SVector{D, Float64},)
end
CostInterface.computeresidual(res::MultilaterationResidual, x) = SVector(norm(x - res.anchor) - res.range)
Base.eltype(::MultilaterationResidual) = Float64
function CostInterface.computeresjac(::StaticInt{1}, res::MultilaterationResidual{D}, x::SVector{D, Float64}) where {D}
    δ = x - res.anchor
    ρ = norm(δ)
    return SVector(ρ - res.range), SMatrix{1, D, Float64, D}(Tuple(δ / ρ))
end

random_unit_vector(rng, d) = normalize(randn(rng, d))

function multilateration_data(d::Int)
    rng = MersenneTwister(42 + d)
    m = 4d
    xtrue = random_unit_vector(rng, d)
    anchors = reduce(hcat, [4 .* random_unit_vector(rng, d) for _ in 1:m])
    ranges = [norm(xtrue - anchors[:, i]) + 0.01 * randn(rng) for i in 1:m]
    return (; anchors, ranges, xtrue, x0 = zeros(d))
end

function build_multilateration(::Val{D}) where {D}
    data = multilateration_data(D)
    model = newmodel(SVector{D, Float64}, MultilaterationResidual{D})
    addvariable!(model, SVector{D, Float64}(data.x0))
    for i in eachindex(data.ranges)
        addcost!(model, MultilaterationResidual{D}(SVector{D, Float64}(view(data.anchors, :, i)), data.ranges[i]))
    end
    return (; model, start = copy(model.variables))
end
