# L: single landmarks, each optimized on its own with its cameras fixed (`optimizesingles!`), with B's cost (BALResidual,
# bal_project). The scene is that of SecondOrderOptimization `scripts/value-passing/problem.jl` (`makebatch`, seed
# 20261128, 1024 landmarks): each landmark has its OWN 4 cameras looking at it from 4 to 8 units away, observations
# with noise σ = 1e-3, a start perturbed by σ = 0.3 per axis. The draws are the script's, in its order. Each camera
# (R, t) is written as a BAL camera: the Rodrigues vector of R, t, no distortion, and focal length −1, so that
# bal_project's −P/P₃ convention gives the script's P/P₃; the observation is bal_project of the true point plus the
# script's noise.

# The Rodrigues vector w of a rotation matrix R (bal_rotation(w) ≈ R)
function rotation_log(R::AbstractMatrix)
    c = clamp((tr(R) - 1) / 2, -1.0, 1.0)
    θ = acos(c)
    θ < 1e-12 && return SVector(0.0, 0.0, 0.0)
    if π - θ > 1e-6
        v = SVector(R[3, 2] - R[2, 3], R[1, 3] - R[3, 1], R[2, 1] - R[1, 2])
        return (θ / (2 * sin(θ))) * v
    end
    # θ ≈ π: the axis is the column of (R + I)/2 of largest norm
    B = (R + I) / 2
    j = argmax(SVector(B[1, 1], B[2, 2], B[3, 3]))
    k = normalize(SVector(B[1, j], B[2, j], B[3, j]))
    return θ * k
end

function landmarks_scene(; seed=20261128, n=1024, M=4)
    rng = Xoshiro(seed)
    cameras = SVector{9, Float64}[]
    points = BALPoint{Float64}[]
    observations = Tuple{Int, Int, SVector{2, Float64}}[] # (camera, landmark, observation)
    for i in 1:n
        X = 2 * randn(rng, SVector{3, Float64})
        x0 = X + 0.3 * randn(rng, SVector{3, Float64})
        for j in 1:M
            d = normalize(randn(rng, SVector{3, Float64}))
            C = X - (4 + 4 * rand(rng)) * d
            r3 = normalize(d + 0.1 * randn(rng, SVector{3, Float64}))
            r1 = normalize(cross(randn(rng, SVector{3, Float64}), r3))
            r2 = cross(r3, r1)
            R = SMatrix{3, 3, Float64, 9}(vcat(r1', r2', r3'))
            t = -(R * C)
            p = R * X + t
            (p[3] > 0 && (R * x0 + t)[3] > 0) || error("landmark $i camera $j: point behind the camera")
            cam = SVector{9, Float64}(rotation_log(R)..., t..., 0.0, 0.0, -1.0)
            push!(cameras, cam)
            push!(observations, (length(cameras), i, bal_project(cam, X) + 1e-3 * randn(rng, SVector{2, Float64})))
        end
        push!(points, BALPoint(x0))
    end
    return (; cameras, points, observations)
end

function build_landmarks(n::Int)
    scene = landmarks_scene(; n)
    ncams = length(scene.cameras)
    model = newmodel(Union{SVector{9, Float64}, BALPoint{Float64}}, BALResidual)
    foreach(c -> addvariable!(model, c), scene.cameras)
    foreach(p -> addvariable!(model, p), scene.points)
    for (c, i, obs) in scene.observations
        addcost!(model, BALResidual(obs, SVector(c, ncams + i)))
    end
    return (; model, start = copy(model.variables))
end
