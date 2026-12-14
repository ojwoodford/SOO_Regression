# P: a 3D pose chain with loop closures (sparse, block tridiagonal plus closures). Copied from SmoothOptimizerBenchmark
# `src/problems/pose_chain.jl` at 1dd96bb: the residuals, the measurements (a loop closure every K = 10 poses) and the
# deterministic start.

struct BenchChainLink <: AbstractResidual
    offset::SVector{3, Float64}
    varind::SVector{2, Int}
end
CostInterface.ndeps(::BenchChainLink) = static(2)
CostInterface.nres(::BenchChainLink) = static(3)
CostInterface.varindices(r::BenchChainLink) = r.varind
if HASVARTYPES
    CostInterface.vartypes(::Type{<:BenchChainLink}) = Tuple{SVector{3, Float64}, SVector{3, Float64}}
else
    CostInterface.getvars(r::BenchChainLink, vars::AbstractVector) = (vars[r.varind[1]]::SVector{3, Float64}, vars[r.varind[2]]::SVector{3, Float64})
end
CostInterface.computeresidual(r::BenchChainLink, a, b) = b - a - r.offset + 0.1 * (a + sin.(a))
Base.eltype(::BenchChainLink) = Float64

struct BenchChainAnchor <: AbstractResidual end
CostInterface.ndeps(::BenchChainAnchor) = static(1)
CostInterface.nres(::BenchChainAnchor) = static(3)
CostInterface.varindices(::BenchChainAnchor) = SVector(1)
if HASVARTYPES
    CostInterface.vartypes(::Type{<:BenchChainAnchor}) = Tuple{SVector{3, Float64}}
else
    CostInterface.getvars(::BenchChainAnchor, vars::AbstractVector) = (vars[1]::SVector{3, Float64},)
end
CostInterface.computeresidual(::BenchChainAnchor, a) = a
Base.eltype(::BenchChainAnchor) = Float64

generate_chain_ground_truth(n_poses::Int) = [SVector(1.0 * i, sin(i), 0.2 * i) for i in 1:n_poses]

function get_chain_measurements(n_poses::Int, K::Int=10)
    x_true = generate_chain_ground_truth(n_poses)
    link_offsets = [x_true[i+1] - x_true[i] + 0.1 * (x_true[i] + sin.(x_true[i])) for i in 1:n_poses-1]
    lcs = Tuple{Int, Int, SVector{3, Float64}}[]
    for i in (K + 1):n_poses
        if (i - 1) % K == 0
            u = i - K
            off = x_true[i] - x_true[u] + 0.1 * (x_true[u] + sin.(x_true[u]))
            push!(lcs, (u, i, off))
        end
    end
    return link_offsets, lcs
end

function generate_chain_start_vars(n_poses::Int)
    x_true = generate_chain_ground_truth(n_poses)
    x0 = Vector{SVector{3, Float64}}(undef, n_poses)
    x0[1] = SVector(0.0, 0.0, 0.0)
    for i in 1:n_poses-1
        noise = 0.02 * SVector(sin(2.3 * i), cos(1.7 * i), sin(3.1 * i))
        x0[i+1] = x0[i] + (x_true[i+1] - x_true[i]) + noise
    end
    return x0
end

function build_pose_chain(n_poses::Int)
    link_offsets, lcs = get_chain_measurements(n_poses)
    model = newmodel(SVector{3, Float64}, Union{BenchChainLink, BenchChainAnchor})
    for v in generate_chain_start_vars(n_poses)
        addvariable!(model, v)
    end
    addcost!(model, BenchChainAnchor())
    for i in 1:n_poses-1
        addcost!(model, BenchChainLink(link_offsets[i], SVector(i, i + 1)))
    end
    for (u, v, off) in lcs
        addcost!(model, BenchChainLink(off, SVector(u, v)))
    end
    return (; model, start = copy(model.variables))
end
