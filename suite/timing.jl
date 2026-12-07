# The sampling loop and the calibration kernel. Plain Julia: no package, so that nothing here constrains a column's
# resolution.

# Batched timing for short rows (SOO_Regression-fixes.md, default 5). The clock steps in about 42 ns, so a run shorter
# than about 1 µs is not resolved. When one run takes less than BATCH_BELOW_NS, each sample times a batch of k
# consecutive runs and records the batch's time divided by k, with k the smallest power of two that makes a batch at
# least BATCH_MIN_NS. Each run in a batch starts from its own fresh state, prepared before the batch is timed.
const BATCH_BELOW_NS = 10_000
const BATCH_MIN_NS = 100_000
const PROBE_RUNS = 5

# The smallest power of two k for which `timebatch(k)`, the time of a batch of k runs in ns, is at least `minimum_ns`
function batchsize(timebatch; minimum_ns::Real=BATCH_MIN_NS, maxk::Int=2^20)
    k = 1
    while timebatch(k) < minimum_ns && k < maxk
        k *= 2
    end
    return k
end

# Times one batch: the first k states of `pool` (each a `prepare` on its own copy) are made, then `run` on each is timed
# as one. Returns the batch's time and the last run's value.
function timebatch(run::R, pool::Vector{F}, k::Int, clock::C) where {R, F, C}
    states = [pool[i]() for i in 1:k]
    t0 = clock()
    last = run(states[1])
    for i in 2:k
        last = run(states[i])
    end
    t1 = clock()
    return t1 - t0, last
end

# Samples until `budget` seconds have been spent (preparation included) or `maxsamples` taken, at least `minsamples`.
# `prepare()` makes a sample's fresh state outside the timed region; `run(state)` is timed with `clock` (`time_ns`).
# First PROBE_RUNS runs are timed one by one (the row's warm-up, before this, includes compilation, and the first run
# after it can be slow): if the fastest took less than BATCH_BELOW_NS and `fork` is given, samples are batched. `fork()` returns a new `prepare` working on its own copy of the start, so
# that each run of a batch has its own. Returns the times per run (ns), the value of the last run, and the batch size k.
function sampletimes(run::R, prepare::P; fork=nothing, budget::Float64=8.0, maxsamples::Int=200, minsamples::Int=3,
                     clock::C=time_ns) where {R, P, C}
    single = typemax(UInt64)
    local last
    for _ in 1:PROBE_RUNS
        state = prepare()
        t0 = clock()
        last = run(state)
        single = min(single, clock() - t0)
    end
    k = 1
    pool = nothing
    if single < BATCH_BELOW_NS && fork !== nothing
        pool = [fork()]
        k = batchsize(function (n)
                          while length(pool) < n
                              push!(pool, fork())
                          end
                          return first(timebatch(run, pool, n, clock))
                      end)
    end
    times = Float64[]
    start = clock()
    while length(times) < minsamples || (length(times) < maxsamples && (clock() - start) < budget * 1e9)
        if k == 1
            state = prepare()
            t0 = clock()
            last = run(state)
            t1 = clock()
            push!(times, t1 - t0)
        else
            t, last = timebatch(run, pool, k, clock)
            push!(times, t / k)
        end
    end
    return times, last, k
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
