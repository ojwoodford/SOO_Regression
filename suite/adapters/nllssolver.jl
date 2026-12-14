# The adapter of the NLLSsolver flavour: NLLSsolver 5.3.4, the last release of the single package before it was split
# into NLLSModel, SecondOrderOptimization and their siblings. It defines the names the current packages' adapter,
# `current.jl`, defines, and the rule that classes each row as runnable here or `n/a` with its reason.
#
# 5.3.4 exports no function that builds the linear system without solving it, and does not export `optimizesingles!`:
# the fill rows, the classification and L/singles call 5.3.4's own internal functions, the ones its `optimize!` calls
# (`costgradhess!`, `optimizesingles!`, and the system types). This is allowed here and only here (SOO_Regression-fixes.md,
# default 3): a released tag cannot change, so the reason for not depending on another package's internal names does
# not apply. Every other call is to 5.3.4's exported API.
#
# The package is loaded by the runner, before this file is included.

# Where the cost interface and the variable interface (nvars, update: 5.3.4's own) come from
const CostInterface = NLLSsolver
const VariableInterface = NLLSsolver

# How a cost declares the types of its variables: `vartypes` (NLLSModel 0.3 and later), or `getvars` (earlier checkouts
# and NLLSsolver). The problems define whichever the checkout has.
const HASVARTYPES = isdefined(CostInterface, :vartypes)

# The adaptive residual's supertype: internal in 5.3.4 (not exported). It is needed only to declare the adaptive curve
# fit's residual type; that problem's kernel (GaussianPlusUniform) does not exist in 5.3.4, so its row is n/a here and
# the problem is never built. `AdaptiveKernel` is therefore not defined in this flavour.
const AbstractAdaptiveResidual = NLLSsolver.AbstractAdaptiveResidual

# A problem of variables of type VT and costs of type CT
newmodel(VT, CT) = NLLSProblem(VT, CT)

# 5.3.4 has no elimination, so nothing marks a variable eliminable
markeliminable(::Type) = nothing

# ---------------------------------------------------------------------------------------------------------------------
# Equivalence (SOO_Regression-fixes.md, default 1): a row is equivalent here when 5.3.4 can do what the row guards, and
# the linear system 5.3.4 builds for the row's problem has the row's pinned formulation, storage, linear solver,
# reduction and precision. 5.3.4 chooses the system itself (it has no option for any of these), so what it builds is
# read from the type of the system it constructs (`systemkind`), and compared with the row's settings. A setting of
# `nothing` (not applicable) or `:auto` (the checkout's choice) pins nothing. The rule is computed from the row's
# settings, never from its id. A row that is not equivalent is `n/a`, with the reason as its message.

# What 5.3.4 offers, read from the package: its iterators and whether it has the adaptive kernel the suite uses
available() = (; iterators = Symbol.(instances(NLLSsolver.NLLSIterator)),
                 gaussianplusuniform = isdefined(NLLSsolver, :GaussianPlusUniform))

# The reasons that depend on the row's settings and feature alone (no problem built): `nothing` if there is none
function featurereason(r, have)
    s = r.settings
    r.kind === :cal && return nothing
    s.problem === :S && return "5.3.4 has no optimizer usable without a problem (an NLLSProblem); the row times the optimizer alone"
    s.formulation === :jacobian && return "5.3.4 has no Jacobian formulation; the row pins `:jacobian`"
    s.reduction in (nothing, :none) || return "5.3.4 has no reduction; the row pins `:$(s.reduction)`"
    s.precision === Float64 || return "5.3.4 builds Float64 systems only; the row pins `$(s.precision)`"
    s.problem === :C_adaptive && !have.gaussianplusuniform &&
        return "5.3.4 has no GaussianPlusUniform kernel (its adaptive kernel is ContaminatedGaussian); the row's problem optimizes one"
    s.iterator === nothing || s.iterator in have.iterators || return "5.3.4 has no iterator `:$(s.iterator)`"
    return nothing
end

# The linear system 5.3.4 builds, as (; storage, solver) from the type of its system: one static variable of up to 16
# dimensions gives a static system, solved by a static Cholesky (falling back to a QR-based solve if it fails); one
# variable of dynamic size, a dense matrix; several variables, a dense block matrix solved by Cholesky (falling back to
# QR), or a block sparse matrix solved by LDLFactorizations' sparse LDLᵀ, whichever its sparsity rule chooses.
function systemkind(ls)
    ls isa NLLSsolver.UniVariateLSstatic && return (; storage = :static, solver = :cholesky)
    ls isa NLLSsolver.UniVariateLSdynamic && return (; storage = :dense, solver = :cholesky)
    ls isa NLLSsolver.MultiVariateLSdense && return (; storage = :dense, solver = :cholesky)
    ls isa NLLSsolver.MultiVariateLSsparse && return (; storage = :sparse, solver = :ldl)
    error("systemkind: a linear system of type $(typeof(ls)) is not one of 5.3.4's four")
end
describesystem(k) = k.storage === :sparse ? "sparse LDLᵀ" : "$(k.storage) Cholesky"

# The reasons that depend on the system 5.3.4 builds: `nothing` if there is none
function systemreason(s, k)
    s.storage in (nothing, :auto) || s.storage === k.storage ||
        return "5.3.4 builds a $(k.storage) system for this problem; the row pins storage `:$(s.storage)`"
    s.linsolver in (nothing, :auto) || s.linsolver === k.solver ||
        return "5.3.4 solves this system by $(describesystem(k)); the row pins `:$(s.linsolver)`"
    return nothing
end
pinssystem(s) = !(s.storage in (nothing, :auto) && s.linsolver in (nothing, :auto))

# The system 5.3.4's optimize! builds for the row's problem, options and unfixed variables (through OptimizeCache's
# constructor, which builds the internal data as optimize! does, and optimizes nothing)
builtsystem(model, s) = first(something(NLLSsolver.OptimizeCache(model, makeoptions(s), unfixedarg(s)).data)).linsystem

# The runner's two calls: before the problem is built, and after
noequivalent(r) = featurereason(r, available())
noequivalent(r, p) = (r.kind === :cal || !pinssystem(r.settings)) ? nothing : systemreason(r.settings, systemkind(builtsystem(p.model, r.settings)))

# ---------------------------------------------------------------------------------------------------------------------
# Running a row

unfixedarg(s) = s.unfixed === :all ? nothing : s.unfixed === :points ? BALPoint{Float64} : throw(ArgumentError("unknown unfixed $(s.unfixed)"))

# The thread count is an option in 5.3.4; every option the row does not pin stays at 5.3.4's default
makeoptions(s) = s.iterator === nothing ? NLLSOptions(; numthreads=s.numthreads) : NLLSOptions(; iterator=s.iterator, numthreads=s.numthreads)

# (No optimizer without a problem: the S rows are n/a here, see featurereason.)

# One optimize! of a problem, its state being the problem
function makeoptimize(options, s)
    unfixed = unfixedarg(s)
    return m -> optimize!(m, options, unfixed)
end

# The workspace rows: an OptimizeCache built for the problem, and one optimize! reusing it, its state being
# (problem, cache)
makeworkspace(model, options, s) = OptimizeCache(model, options, unfixedarg(s))
function makeoptimizeworkspace(options, s)
    unfixed = unfixedarg(s)
    return st -> optimize!(st[1], options, unfixed, nullcallback, st[2])
end

# One optimizesingles! (internal in 5.3.4) of the problem's variables of type T
makesingles(options, ::Type{T}) where {T} = m -> NLLSsolver.optimizesingles!(m, options, T)

# 5.3.4's termination bits (NLLSResult.termination), classed as SecondOrderOptimization's isconverged classes its own:
# converged when a convergence criterion is met (bit 2, relative decrease in cost; bit 3, absolute decrease; bit 6,
# step size) and no failure is (bits 0, 1: cost infinite or NaN; 4, 5: step infinite or NaN; 10: cost computations
# disagree; 11: not finite at the start; 12: gradient not finite after a step). Bits 7 (too many consecutive cost
# increases), 8 (iterations) and 9 (time) are limits, not convergence.
const CONVERGED_BITS = (1 << 2) | (1 << 3) | (1 << 6)
const FAILED_BITS = (1 << 0) | (1 << 1) | (1 << 4) | (1 << 5) | (1 << 10) | (1 << 11) | (1 << 12)
isconverged534(t::Integer) = (t & CONVERGED_BITS) != 0 && (t & FAILED_BITS) == 0

# What the table records of an optimization's result, or nothing for anything else
resultfields(result) = result isa NLLSsolver.NLLSResult ?
    (; iterations=result.niterations, final_cost=result.bestcost, converged=isconverged534(result.termination), termination=result.termination) :
    nothing

# The fill rows: one linearization at the start, with no solve: 5.3.4's `costgradhess!` (internal), which its
# optimize! calls to linearize, on the system its optimize! builds for the row's problem, numthreads and unfixed
# variables (built once, outside the timed region). For a system shared between threads (numthreads > 1 and at least
# 10000 costs), it is the threaded fill and reduction 5.3.4's optimize! runs.
function makefill(model, s)
    ls = builtsystem(model, s)
    return () -> NLLSsolver.costgradhess!(ls, model.variables, model.costs)
end
