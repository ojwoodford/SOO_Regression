# B: synthetic bundle adjustment, 9-DOF BAL cameras and eliminable points. The cost type and `bal_project` are copied
# from SmoothOptimizerBenchmark `src/problems/bundle_adjustment.jl` at 1dd96bb; the scene is that file's
# `make_synthetic_bam`, rewritten so that the observations come from `bal_project` itself (BundleAdjustmentModels is not
# needed) and the model is built directly. The draws are those of `make_synthetic_bam`, in its order, from its seed
# (MersenneTwister(42 + ncams)): the points, the cameras, the start's noise. Variables: the cameras first, then the
# points (as SOB's `build_nlls_from_bam`).

struct BALPoint{T}
    p::SVector{3, T}
end
VariableInterface.nvars(::BALPoint) = static(3)
VariableInterface.update(p::BALPoint, step, offset=1) = BALPoint(p.p + SVector(step[offset], step[offset+1], step[offset+2]))
markeliminable(BALPoint) # the points can be eliminated, where the flavour has elimination (the adapter)

struct BALResidual <: AbstractResidual
    obs::SVector{2, Float64}
    varind::SVector{2, Int} # (camera, point)
end
Base.eltype(::BALResidual) = Float64
CostInterface.ndeps(::BALResidual) = static(2)
CostInterface.nres(::BALResidual) = static(2)
CostInterface.varindices(r::BALResidual) = r.varind
if HASVARTYPES
    CostInterface.vartypes(::Type{<:BALResidual}) = Tuple{SVector{9, Float64}, BALPoint{Float64}}
else
    CostInterface.getvars(r::BALResidual, vars::AbstractVector) = (@inbounds(vars[r.varind[1]])::SVector{9, Float64}, @inbounds(vars[r.varind[2]]))
end

@inline function bal_project(cam::SVector{9, TC}, X::SVector{3, TX}) where {TC, TX}
    T = promote_type(TC, TX)
    rx, ry, rz = T(cam[1]), T(cam[2]), T(cam[3])
    tx, ty, tz = T(cam[4]), T(cam[5]), T(cam[6])
    k1, k2, f  = T(cam[7]), T(cam[8]), T(cam[9])
    px, py, pz = T(X[1]), T(X[2]), T(X[3])
    theta2 = rx * rx + ry * ry + rz * rz
    if theta2 > 1e-24
        theta = sqrt(theta2)
        inv_theta = inv(theta)
        kx, ky, kz = rx * inv_theta, ry * inv_theta, rz * inv_theta
        st, ct = sin(theta), cos(theta)
        one_m_ct_kdp = (one(T) - ct) * (kx * px + ky * py + kz * pz)
        cx = ky * pz - kz * py
        cy = kz * px - kx * pz
        cz = kx * py - ky * px
        P1x = ct * px + st * cx + one_m_ct_kdp * kx + tx
        P1y = ct * py + st * cy + one_m_ct_kdp * ky + ty
        P1z = ct * pz + st * cz + one_m_ct_kdp * kz + tz
    else
        cx = ry * pz - rz * py
        cy = rz * px - rx * pz
        cz = rx * py - ry * px
        c2x = ry * cz - rz * cy
        c2y = rz * cx - rx * cz
        c2z = rx * cy - ry * cx
        P1x = px + cx + T(0.5) * c2x + tx
        P1y = py + cy + T(0.5) * c2y + ty
        P1z = pz + cz + T(0.5) * c2z + tz
    end
    inv_z = -inv(P1z)
    u = P1x * inv_z
    v = P1y * inv_z
    r2 = u * u + v * v
    fs = f * (one(T) + r2 * (k1 + k2 * r2))
    return SVector{2, T}(fs * u, fs * v)
end

@inline CostInterface.computeresidual(res::BALResidual, cam, X::BALPoint) = bal_project(cam, X.p) - res.obs
@inline CostInterface.computeresidual(res::BALResidual, cam, X::SVector{3}) = bal_project(cam, X) - res.obs
@inline CostInterface.computeresidual(res::BALResidual, cam, X) = bal_project(cam, X) - res.obs

const BA_RING_RADIUS = 3.0
const BA_SCENE_RADIUS = 1.5
const BA_FOCAL_LENGTH = 1.0
const BA_TRACK_FRACTION = 0.5
const BA_MIN_TRACK = 8

function bal_rotation(w::AbstractVector)
    θ = norm(w)
    θ < 1e-12 && return Matrix{Float64}(I, 3, 3)
    k = w / θ
    K = [0 -k[3] k[2]; k[3] 0 -k[1]; -k[2] k[1] 0]
    return I + sin(θ) * K + (1 - cos(θ)) * K * K
end

ba_camera_angle(c::Int, ncams::Int) = -pi + 2pi * (c - 1) / ncams

function ba_visible_cameras(p::Int, ncams::Int)
    φ = -pi + 2pi * mod((p - 1) * 0.6180339887498949, 1.0)
    k = min(ncams, max(BA_MIN_TRACK, round(Int, BA_TRACK_FRACTION * ncams)))
    dist(c) = abs(mod(ba_camera_angle(c, ncams) - φ + pi, 2pi) - pi)
    return sort(sort(1:ncams; by=c -> (dist(c), c))[1:k])
end

# The scene of `make_synthetic_bam(ncams, npnts)`: the true variables in its layout (points, then cameras), the
# observations (camera, point, projection), and the start
function synthetic_ba_scene(ncams::Int, npnts::Int; rng=MersenneTwister(42 + ncams))
    x_true = zeros(Float64, 3 * npnts + 9 * ncams)
    for p in 1:npnts
        dir = randn(rng, 3)
        x_true[3*(p-1)+1:3*p] .= (BA_SCENE_RADIUS * rand(rng)^(1 / 3) / norm(dir)) .* dir
    end
    for c in 1:ncams
        θ = ba_camera_angle(c, ncams)
        C = -BA_RING_RADIUS * [sin(θ), 0.0, cos(θ)]
        w = [0.0, -θ, 0.0] .+ 0.02 .* randn(rng, 3)
        t = -bal_rotation(w) * C
        offset = 3 * npnts + 9 * (c - 1)
        x_true[offset+1:offset+3] .= w
        x_true[offset+4:offset+6] .= t
        x_true[offset+9] = BA_FOCAL_LENGTH
    end
    camera(x, c) = SVector{9, Float64}(ntuple(i -> x[3 * npnts + 9 * (c - 1) + i], Val(9)))
    point(x, p) = SVector{3, Float64}(x[3p - 2], x[3p - 1], x[3p])
    observations = Tuple{Int, Int, SVector{2, Float64}}[]
    for p in 1:npnts, c in ba_visible_cameras(p, ncams)
        push!(observations, (c, p, bal_project(camera(x_true, c), point(x_true, p))))
    end
    x0 = copy(x_true)
    for i in 1:length(x0)
        if i <= 3 * npnts || (i - 3 * npnts - 1) % 9 < 6
            x0[i] += randn(rng) * 0.01
        end
    end
    return (; cameras = [camera(x0, c) for c in 1:ncams], points = [BALPoint(point(x0, p)) for p in 1:npnts], observations)
end

function build_bundle_adjustment(ncams::Int, npnts::Int)
    scene = synthetic_ba_scene(ncams, npnts)
    model = newmodel(Union{SVector{9, Float64}, BALPoint{Float64}}, BALResidual)
    foreach(c -> addvariable!(model, c), scene.cameras)
    foreach(p -> addvariable!(model, p), scene.points)
    for (c, p, obs) in scene.observations
        addcost!(model, BALResidual(obs, SVector(c, ncams + p)))
    end
    return (; model, start = copy(model.variables))
end
