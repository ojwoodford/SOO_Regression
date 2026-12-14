# The adapter of the current packages' flavour (NLLSModel, SecondOrderOptimization, OptimizationVariableInterface):
# everything the problems and the rows need that differs between the flavours of the suite. The other flavour's adapter,
# `nllssolver.jl`, defines the same names. Only the user-level API is used here.
#
# The packages are loaded by the runner, before this file is included.

# Where the cost interface (ndeps, nres, varindices, vartypes or getvars, computeresidual, computeresjac, computecostgradhess,
# robustkernel) and the variable interface (nvars, update) come from
const CostInterface = NLLSModel
const VariableInterface = OptimizationVariableInterface

# How a cost declares the types of its variables: `vartypes` (NLLSModel 0.3 and later), or `getvars` (earlier checkouts
# and NLLSsolver). The problems define whichever the checkout has.
const HASVARTYPES = isdefined(CostInterface, :vartypes)

# The kernel variable of the adaptive curve fit (C/opt/adaptive)
const AdaptiveKernel = GaussianPlusUniform{Float64, 1}

# A model of variables of type VT and costs of type CT
newmodel(VT, CT) = Model(VT, CT)

# Variables of type T can be eliminated (BundleAdjustment's points)
function markeliminable(::Type{T}) where {T}
    @eval VariableInterface.iseliminable(::Type{<:$T}) = static(true)
    return nothing
end

# Every row has an equivalent here: the rows' settings are this flavour's own options, and a checkout without one
# raises an error while the row is set up (status n/a or failed, as before)
noequivalent(r) = nothing
noequivalent(r, p) = nothing

unfixedarg(s) = s.unfixed === :all ? nothing : s.unfixed === :points ? BALPoint{Float64} : throw(ArgumentError("unknown unfixed $(s.unfixed)"))
modelkeywords(s) = (; formulation=s.formulation, storage=s.storage, reduction=s.reduction, precision=s.precision,
                    numthreads=static(s.numthreads), unfixed=unfixedarg(s))

makeoptions(s) = OptimizationOptions(; iterator=s.iterator, linsolver=s.linsolver)

# One optimization of the optimizer alone (problem S): from p.x0, with p.obj
optimizeralone(p, options) = _ -> last(optimize(p.x0, p.obj, options))

# One optimize! of a model, its state being the model
function makeoptimize(options, s)
    kw = modelkeywords(s)
    return m -> optimize!(m, options; kw...)
end

# The workspace rows: a ModelWorkspace built for `model` (at its start), and one optimize! reusing it, its state being
# (model, workspace)
makeworkspace(model, options, s) = ModelWorkspace(model, options; modelkeywords(s)...)
function makeoptimizeworkspace(options, s)
    kw = modelkeywords(s)
    return st -> optimize!(st[1], options; workspace=st[2], kw...)
end

# One optimizesingles! of the model's variables of type T
makesingles(options, ::Type{T}) where {T} = m -> optimizesingles!(m, options, T)

# What the table records of an optimization's result, or nothing for anything else
resultfields(result::OptimizationResult) = (; iterations=result.niterations, final_cost=result.bestcost,
                                             converged=isconverged(result), termination=result.termination)
resultfields(result) = nothing

# The fill rows: one linearization of a model's linear system at its start, with no solve, called the same way on every
# checkout through the user-level API: `fdf!(g, H, x0)` from `optimvars` (Hessian formulation) or `resjac!(r, J, x0)`
# from `optimvars_nls` (Jacobian formulation), built with the row's reduction, storage, precision, numthreads and
# unfixed variables. The buffers are made here, once, outside the timed region:
#   - Hessian: `g` of the system's size; `H` the prototype `optimvars` returns (copied), or for a dense system (prototype
#     `nothing`) a dense matrix of the row's precision. For one static variable, `g` is an MVector and `H` the MMatrix
#     prototype: the static system's own types.
#   - Jacobian: `J` the prototype itself (built for this row; an eliminated Jacobian refuses a copy of another identity)
#     and `r` of its rows; under elimination `resjac!` writes into `J`'s own tables and leaves `r` alone, so `r` is empty.
# On the checkouts that hand a static model's linearization to the optimizer as values (main and value-passing, through
# ValueLinearization over an internal fold), the fill rows still time `fdf!`: the value form is reachable only through
# internal names and ValueLinearization, which the suite does not use (see the Status of the specification).
function makefill(model, s)
    kw = (; storage=s.storage, reduction=s.reduction, precision=s.precision, numthreads=static(s.numthreads), unfixed=unfixedarg(s))
    if s.formulation === :hessian
        _, fdf!, x0, H = optimvars(model; kw...)
        n = Int(dynamic(nvars(x0)))
        if x0 isa StaticVector
            g = zero(MVector{n, Float64})
            Hb = H === nothing ? zero(MMatrix{n, n, s.precision}) : deepcopy(H)
        else
            g = zeros(n)
            Hb = H === nothing ? zeros(s.precision, n, n) : deepcopy(H)
        end
        return () -> fdf!(g, Hb, x0)
    else
        _, _, resjac!, x0, J = optimvars_nls(model; kw...)
        Jb = J
        r = s.reduction === :eliminate ? Float64[] : zeros(size(Jb, 1))
        return () -> resjac!(r, Jb, x0)
    end
end
