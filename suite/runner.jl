# Entry point of a measurement process, run in a column's environment:
#
#     julia --startup-file=no --project=<env> -t <n> suite/runner.jl <results.csv> <n> [<row id> ...]
#
# Runs, in the order of rows.jl, every row whose process is the n-thread one (or only the rows named), appending one
# line per row to <results.csv> as soon as it is done.
#
# The suite has two flavours, chosen by the environment's direct dependencies (suite/deps.toml or
# suite/deps-nllssolver.toml): the current packages, and NLLSsolver 5.3.4. The problems and the rows are written once;
# everything that differs between the flavours goes through the flavour's adapter, suite/adapters/<flavour>.jl. The
# current packages' adapter uses only the user-level API that their checkouts share: no recommender, no iterator
# interface, no ValueLinearization.
const FLAVOUR = Base.identify_package("NLLSsolver") === nothing ? :current : :nllssolver
if FLAVOUR === :current
    using NLLSModel, SecondOrderOptimization, OptimizationVariableInterface
    using Krylov # loads DampedLinearSolve's Krylov extension (:cg, :minres, :lsmr)
else
    using NLLSsolver
end
using StaticArrays, Static, LinearAlgebra, Random, SparseArrays

include("timing.jl")
include("rows.jl")
include(joinpath("adapters", string(FLAVOUR) * ".jl"))
for f in ("rosenbrock2", "multilateration", "rosenbrock_dense", "pose_chain", "bundle_adjustment", "landmarks",
          "curve_fitting", "curve_fitting_robust", "ode_bvp", "nonsquared", "runtimeblocks")
    include(joinpath("problems", f * ".jl"))
end

const BUDGET_SECONDS = 8.0
const MAX_SAMPLES = 200
const MIN_SAMPLES = 3

# The problem of each id, at its fixed size
function buildproblem(id::Symbol)
    z = PROBLEM_SIZES
    id === :S && return build_rosenbrock2()
    id === :M3 && return build_multilateration(Val(z.M3))
    id === :M16 && return build_multilateration(Val(z.M16))
    id === :D && return build_rosenbrock_dense(z.D)
    id === :P && return build_pose_chain(z.P)
    id === :B && return build_bundle_adjustment(z.B...)
    id === :C && return build_curve_fitting(z.C, ExpFitAnalytic)
    id === :C_autodiff && return build_curve_fitting(z.C, ExpFitResidual)
    id === :C_huber && return build_curve_fitting_huber(z.C)
    id === :C_adaptive && return build_curve_fitting_adaptive(z.C)
    id === :L && return build_landmarks(z.L)
    id === :O && return build_ode_bvp(z.O)
    id === :R && return build_nonsquared()
    id === :RT && return build_runtimeblocks(z.RT)
    throw(ArgumentError("unknown problem $id"))
end

# A fresh start for a sample: the model's variables set back to the start, outside the timed region
function restart!(p)
    copyto!(p.model.variables, deepcopy(p.start))
    return p.model
end

# The row has no equivalent in this flavour (the adapter says why): the row is n/a, with the reason as its message
struct NoEquivalent <: Exception
    reason::String
end
Base.showerror(io::IO, e::NoEquivalent) = print(io, e.reason)

# What a row runs: (run, prepare, fork), `run(prepare())` being one timed run, and `fork()` a new `prepare` that works on
# its own copy of the start (for a batch of runs, each from its own start: timing.jl)
function setuprow(r)
    s = r.settings
    if r.kind === :cal
        A0 = calibration_matrix()
        A = similar(A0)
        return (A -> loop_cholesky!(A)), (() -> copyto!(A, A0)), (() -> (B = similar(A0); () -> copyto!(B, A0)))
    end
    reason = noequivalent(r)
    reason === nothing || throw(NoEquivalent(reason))
    p = buildproblem(s.problem)
    reason = noequivalent(r, p)
    reason === nothing || throw(NoEquivalent(reason))
    if r.kind === :fill
        lin = makefill(p.model, s)
        # A fill does not change the start, so the runs of a batch share it
        return (_ -> lin()), (() -> nothing), (() -> (() -> nothing))
    end
    options = makeoptions(s)
    # A copy of the problem, with its own variables, for each run of a batch
    copyof(p) = (q = deepcopy(p); () -> restart!(q))
    if s.problem === :S
        # The start x0 is an immutable value: the runs of a batch share it
        return optimizeralone(p, options), (() -> nothing), (() -> (() -> nothing))
    elseif r.kind === :singles
        return makesingles(options, BALPoint{Float64}), (() -> restart!(p)), (() -> copyof(p))
    end
    if s.workspace
        restart!(p)
        ws = makeworkspace(p.model, options, s)
        # Each copy of the problem has its own workspace, built for it once, outside the timed region
        function forkws()
            q = deepcopy(p)
            restart!(q)
            wq = makeworkspace(q.model, options, s)
            return () -> (restart!(q), wq)
        end
        return makeoptimizeworkspace(options, s), (() -> (restart!(p), ws)), forkws
    end
    return makeoptimize(options, s), (() -> restart!(p)), (() -> copyof(p))
end

# n/a: the row has no equivalent in this flavour, or the checkout does not have what the row needs (an error of these
# types while the row is set up or warmed up)
isnotavailable(e) = e isa NoEquivalent || e isa ArgumentError || e isa MethodError || e isa UndefVarError

errormessage(e) = replace(first(sprint(showerror, e), 600), r"\s+" => " ")

# One row: build, warm up, sample. Returns the fields of its line in results.csv.
function measure(r)
    line = Dict{Symbol, Any}(:id => r.id, :status => "ok", :message => "")
    local run, prepare, fork
    try
        run, prepare, fork = setuprow(r)
        run(prepare()) # the untimed warm-up
    catch e
        line[:status] = isnotavailable(e) ? "n/a" : "failed"
        line[:message] = errormessage(e)
        @info "$(r.id): $(line[:status]) while setting up" exception = (e, catch_backtrace())
        return line
    end
    try
        GC.gc()
        times, result, k = sampletimes(run, prepare; fork, budget=BUDGET_SECONDS, maxsamples=MAX_SAMPLES, minsamples=MIN_SAMPLES)
        line[:min_ns] = minimum(times)
        line[:median_ns] = median_of(times)
        line[:nsamples] = length(times)
        line[:batch] = k
        line[:allocated_bytes] = allocatedby(run, prepare())
        f = resultfields(result)
        if f !== nothing
            line[:iterations] = f.iterations
            line[:final_cost] = f.final_cost
            line[:converged] = f.converged
            if !f.converged
                line[:status] = "failed"
                line[:message] = "did not converge: termination $(f.termination) after $(f.iterations) iterations"
            end
        end
    catch e
        line[:status] = "failed"
        line[:message] = errormessage(e)
        @info "$(r.id): failed while sampling" exception = (e, catch_backtrace())
    end
    return line
end
allocatedby(run::R, state) where {R} = @allocated run(state)

const CSV_FIELDS = (:id, :status, :min_ns, :median_ns, :nsamples, :batch, :allocated_bytes, :iterations, :final_cost, :converged, :message)
csvfield(x) = x === nothing ? "" : x isa AbstractString ? "\"" * replace(x, "\"" => "\"\"") * "\"" : string(x)
csvline(line) = join((csvfield(get(line, k, nothing)) for k in CSV_FIELDS), ",")

function main(args)
    out = args[1]
    nthreads = parse(Int, args[2])
    only_ids = args[3:end]
    Threads.nthreads() == nthreads || error("runner: started with $(Threads.nthreads()) threads, asked to run the $nthreads-thread rows")
    BLAS.set_num_threads(nthreads) # decision 7
    println("julia ", VERSION, ", ", Threads.nthreads(), " threads, BLAS ", BLAS.get_num_threads(), " threads, ", BLAS.get_config())
    isfile(out) || write(out, join(CSV_FIELDS, ",") * "\n")
    for r in ROWS
        r.threads == nthreads || continue
        isempty(only_ids) || r.id in only_ids || continue
        t = time()
        line = measure(r)
        open(io -> println(io, csvline(line)), out, "a")
        println(rpad(r.id, 24), " ", rpad(line[:status], 7), " min ", get(line, :min_ns, "-"), " ns, ", get(line, :nsamples, 0),
                " samples of ", get(line, :batch, 1), " runs, ", round(time() - t, digits=1), " s", isempty(line[:message]) ? "" : "  " * line[:message])
        flush(stdout)
    end
end

if abspath(PROGRAM_FILE) == @__FILE__
    main(ARGS)
end
