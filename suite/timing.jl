# The sampling loop and the calibration kernel. Plain Julia: no package, so that nothing here constrains a column's
# resolution.

# Samples until `budget` seconds have been spent (preparation included) or `maxsamples` taken, at least `minsamples`.
# `prepare()` makes a sample's fresh state outside the timed region; `run(state)` is timed with `time_ns` and its value
# from the last sample is returned.
function sampletimes(run::R, prepare::P; budget::Float64=8.0, maxsamples::Int=200, minsamples::Int=3) where {R, P}
    times = UInt64[]
    start = time_ns()
    last = nothing
    while length(times) < minsamples || (length(times) < maxsamples && (time_ns() - start) < budget * 1e9)
        state = prepare()
        t0 = time_ns()
        last = run(state)
        t1 = time_ns()
        push!(times, t1 - t0)
    end
    return times, last
end

function median_of(x::AbstractVector)
    s = sort(x)
    n = length(s)
    return isodd(n) ? Float64(s[(n + 1) ÷ 2]) : (Float64(s[n ÷ 2]) + Float64(s[n ÷ 2 + 1])) / 2
end

# The calibration kernel (row `cal`): an in-place Cholesky factorization of a fixed 200 × 200 symmetric positive-definite
# matrix, written as loops: no package, no BLAS. It shows the machine's drift between columns.
const CAL_N = 200
function calibration_matrix(n::Int=CAL_N)
    B = [sin(i * j) + cos(i + 2j) for i in 1:n, j in 1:n]
    A = zeros(n, n)
    for j in 1:n, i in 1:n, k in 1:n # BᵀB, in loops so that the matrix does not depend on the BLAS
        A[i, j] += B[k, i] * B[k, j]
    end
    for i in 1:n
        A[i, i] += n
    end
    return A
end
function loop_cholesky!(A::Matrix{Float64})
    n = size(A, 1)
    @inbounds for j in 1:n
        s = A[j, j]
        for k in 1:j-1
            s -= A[j, k] * A[j, k]
        end
        s > 0 || throw(ArgumentError("calibration matrix is not positive definite"))
        d = sqrt(s)
        A[j, j] = d
        for i in j+1:n
            t = A[i, j]
            for k in 1:j-1
                t -= A[i, k] * A[j, k]
            end
            A[i, j] = t / d
        end
    end
    return A
end
