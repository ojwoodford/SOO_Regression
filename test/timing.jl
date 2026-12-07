using SOO_Regression, Test
const S = SOO_Regression

# The suite's sampling loop (suite/timing.jl, plain Julia), on a fake clock: a run advances the clock by a fixed time
@testset "timing.jl: batched timing of short rows" begin
    m = Module(:Timing)
    Base.include(m, joinpath(S.SUITEDIR, "timing.jl"))
    batchsize(f; kw...) = Base.invokelatest(m.batchsize, f; kw...)
    sampletimes(args...; kw...) = Base.invokelatest(m.sampletimes, args...; kw...)

    # The batch-size rule: the smallest power of two whose batch takes at least 100 µs
    @test batchsize(k -> 300k) == 512            # 256 runs take 76.8 µs, 512 take 153.6 µs
    @test batchsize(k -> 25_000k) == 4           # exactly 100 µs at k = 4
    @test batchsize(k -> 25_001k) == 4
    @test batchsize(k -> 24_999k) == 8
    @test batchsize(k -> 9_000k) == 16
    @test batchsize(k -> 200_000) == 1           # one run is long enough

    function fakerow(per_run_ns)
        now = Ref{UInt64}(0)
        clock = () -> now[]
        prepared = Ref(0)  # how many states were prepared
        runs = Ref(0)
        run = state -> (now[] += per_run_ns; runs[] += 1; state)
        prepare = () -> (prepared[] += 1; prepared[])
        forks = Ref(0)
        fork = () -> (forks[] += 1; prepare)
        return (; clock, run, prepare, fork, prepared, runs, forks)
    end

    # A short run (300 ns): batched, k = 512, each sample the batch's time over k, each run from its own prepared state
    f = fakerow(300)
    times, last, k = sampletimes(f.run, f.prepare; fork=f.fork, clock=f.clock, budget=1.0, maxsamples=10, minsamples=3)
    @test k == 512 && length(times) == 10 && all(==(300.0), times)
    @test f.forks[] == 512                       # one copy of the start per run of a batch
    @test f.prepared[] == f.runs[]               # every run had its own fresh state

    # A run of 9.9 µs is batched (k = 16); one of 10 µs or more is not
    f = fakerow(9_900)
    @test sampletimes(f.run, f.prepare; fork=f.fork, clock=f.clock, maxsamples=5)[3] == 16
    f = fakerow(10_000)
    times, _, k = sampletimes(f.run, f.prepare; fork=f.fork, clock=f.clock, maxsamples=5)
    @test k == 1 && all(==(10_000.0), times) && f.forks[] == 0

    # Without a fork, nothing is batched
    f = fakerow(300)
    @test sampletimes(f.run, f.prepare; clock=f.clock, maxsamples=5)[3] == 1

    # The budget: samples stop once it is spent (at least minsamples)
    f = fakerow(1_000_000_000)
    times, _, k = sampletimes(f.run, f.prepare; fork=f.fork, clock=f.clock, budget=2.5, maxsamples=200, minsamples=3)
    @test k == 1 && length(times) == 3
end
