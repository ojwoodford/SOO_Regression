# The row list: one row per test, in the order the measurement processes run them and the site shows them.
#
# Plain data (no package is loaded here), read by the measurement processes and by the harness. A row:
#   id           unique, never reused for a different test
#   parent       the row this one differs from, or nothing
#   differs      the settings in which it differs from its parent: one, unless a second cannot be avoided (the
#                description then names both)
#   feature      the group the site shows it in
#   description  one line
#   kind         :opt (one optimize! from the start to termination), :singles (one optimizesingles!), :fill (one
#                linearization at the start, no solve) or :cal (the calibration kernel)
#   threads      the process it runs in: 1 or 8 threads
#   settings     every setting, pinned (`nothing` where it does not apply); every option not here is the checkout's
#                default
#
# A row's problem, size and settings never change once a column holds it: a changed test is a new row with a new id.

# The problem sizes, fixed before the first column (R4's size check; see the Status of the specification)
const PROBLEM_SIZES = (
    S = 2,              # variables
    M3 = 3,             # dimension d (m = 4d anchors)
    M16 = 16,
    D = 256,            # variables
    P = 32768,          # poses
    B = (64, 256),      # cameras, points (8192 points specified; halved five times, R4)
    C = 65536,          # data points
    L = 1024,           # landmarks
    O = 4096,           # grid points
    R = 2,              # variables
    RT = 2048,          # 2-vectors of run-time size (about 1 ms per fill on main, R4)
)

const SETTING_NAMES = (:problem, :formulation, :storage, :linsolver, :iterator, :reduction, :precision, :numthreads, :workspace, :unfixed)

# Every setting, with `kw` replacing the defaults given
setting(; problem, formulation=:hessian, storage=nothing, linsolver=nothing, iterator=nothing, reduction=nothing,
        precision=Float64, numthreads=1, workspace=false, unfixed=:all) =
    (; problem, formulation, storage, linsolver, iterator, reduction, precision, numthreads, workspace, unfixed)

row(id, parent, differs, feature, description, kind, settings; threads=settings.numthreads) =
    (; id, parent, differs, feature, description, kind, threads, settings)

const LM = :levenbergmarquardt

# The parents' settings
const S_OPT = setting(; problem=:S, linsolver=:auto, iterator=:newton)
const M3_OPT = setting(; problem=:M3, storage=:auto, linsolver=:auto, iterator=LM, reduction=:none)
const M16_OPT = setting(; problem=:M16, storage=:auto, linsolver=:auto, iterator=LM, reduction=:none)
const D_OPT = setting(; problem=:D, storage=:dense, linsolver=:cholesky, iterator=LM, reduction=:none)
const P_OPT = setting(; problem=:P, storage=:sparse, linsolver=:cholesky, iterator=LM, reduction=:none)
const B_OPT = setting(; problem=:B, storage=:sparse, linsolver=:cholesky, iterator=LM, reduction=:none)
const C_OPT = setting(; problem=:C, storage=:auto, linsolver=:auto, iterator=LM, reduction=:none)
# A fill solves nothing: no linear solver, no iterator
fill_of(s) = merge(s, (; linsolver=nothing, iterator=nothing))
jac(s, linsolver) = merge(s, (; formulation=:jacobian, linsolver))
with(s; kw...) = merge(s, NamedTuple(kw))

const DJ_OPT = jac(D_OPT, :qr)
const PJ_OPT = jac(P_OPT, :qr)
const BJ_OPT = jac(B_OPT, :qr)
const CJ_OPT = jac(C_OPT, :qr)
const B_ELIM_DENSE = with(B_OPT; reduction=:eliminate, storage=:dense)
const BJ_ELIM = with(BJ_OPT; reduction=:eliminate)
const B_FILL_ELIM = with(fill_of(B_OPT); reduction=:eliminate, storage=:dense)
const BJ_FILL_ELIM = with(fill_of(BJ_OPT); reduction=:eliminate)
const C_HUBER = with(C_OPT; problem=:C_huber)

at8(s) = with(s; numthreads=8)
f32(s) = with(s; precision=Float32)

const ROWS = [
    row("cal", nothing, Symbol[], "Machine drift", "the machine's drift, not a test: a loop Cholesky of a fixed 200×200 matrix, plain Julia, no BLAS", :cal,
        setting(; problem=:cal, formulation=nothing)),

    row("S/opt", nothing, Symbol[], "Static system, optimizer alone", "Rosenbrock, 2 variables, static start, HessianObjective with an in-place fdf!, Newton", :opt, S_OPT),
    row("S/opt/lm", "S/opt", [:iterator], "Static system, optimizer alone", "as S/opt, Levenberg–Marquardt", :opt, with(S_OPT; iterator=LM)),
    row("S/opt/lm_dtd", "S/opt", [:iterator], "Static system, optimizer alone", "as S/opt, Levenberg–Marquardt with DᵀD damping", :opt, with(S_OPT; iterator=:levenbergmarquardt_dtd)),
    row("S/opt/dogleg", "S/opt", [:iterator], "Static system, optimizer alone", "as S/opt, dogleg", :opt, with(S_OPT; iterator=:dogleg)),

    row("M3/opt", nothing, Symbol[], "End to end", "multilateration, d = 3: one static variable, static 3×3 system", :opt, M3_OPT),
    row("M16/opt", nothing, Symbol[], "End to end", "multilateration, d = 16: one static variable, static 16×16 system", :opt, M16_OPT),
    row("D/opt", nothing, Symbol[], "End to end", "dense Rosenbrock, n = 256: dense Hessian, Cholesky", :opt, D_OPT),
    row("P/opt", nothing, Symbol[], "End to end", "pose chain with loop closures: sparse Hessian, Cholesky", :opt, P_OPT),
    row("B/opt", nothing, Symbol[], "End to end", "bundle adjustment, 64 cameras, 256 points, no elimination: sparse Hessian, Cholesky", :opt, B_OPT),
    row("C/opt", nothing, Symbol[], "End to end", "exponential curve fit, 65536 points, analytic Jacobian: one static variable", :opt, C_OPT),

    row("M3/fill", nothing, Symbol[], "Linear-system fill", "one fdf! of M3 at the start (static system)", :fill, fill_of(M3_OPT)),
    row("M16/fill", nothing, Symbol[], "Linear-system fill", "one fdf! of M16 at the start (static system)", :fill, fill_of(M16_OPT)),
    row("D/fill", nothing, Symbol[], "Linear-system fill", "one fdf! of D at the start (dense Hessian)", :fill, fill_of(D_OPT)),
    row("P/fill", nothing, Symbol[], "Linear-system fill", "one fdf! of P at the start (sparse Hessian)", :fill, fill_of(P_OPT)),
    row("B/fill", nothing, Symbol[], "Linear-system fill", "one fdf! of B at the start (sparse Hessian, no elimination)", :fill, fill_of(B_OPT)),

    row("D/opt/lm_dtd", "D/opt", [:iterator], "Iterators", "as D/opt, Levenberg–Marquardt with DᵀD damping", :opt, with(D_OPT; iterator=:levenbergmarquardt_dtd)),
    row("D/opt/dogleg", "D/opt", [:iterator], "Iterators", "as D/opt, dogleg", :opt, with(D_OPT; iterator=:dogleg)),
    row("D/opt/newton", "D/opt", [:iterator], "Iterators", "as D/opt, Newton", :opt, with(D_OPT; iterator=:newton)),

    row("DJ/opt", "D/opt", [:formulation, :linsolver], "Jacobian formulation", "as D/opt, Jacobian formulation, and so QR (Cholesky is the parent's solver)", :opt, DJ_OPT),
    row("PJ/opt", "P/opt", [:formulation, :linsolver], "Jacobian formulation", "as P/opt, Jacobian formulation, and so QR (a sparse Jacobian takes no Cholesky)", :opt, PJ_OPT),
    row("BJ/opt", "B/opt", [:formulation, :linsolver], "Jacobian formulation", "as B/opt, Jacobian formulation, and so QR (a sparse Jacobian takes no Cholesky)", :opt, BJ_OPT),
    row("CJ/opt", "C/opt", [:formulation, :linsolver], "Jacobian formulation", "as C/opt, Jacobian formulation, and QR (the parent's solver is :auto)", :opt, CJ_OPT),

    row("DJ/fill", "D/fill", [:formulation], "Jacobian formulation", "one resjac! of D at the start (dense Jacobian)", :fill, fill_of(DJ_OPT)),
    row("PJ/fill", "P/fill", [:formulation], "Jacobian formulation", "one resjac! of P at the start (sparse Jacobian)", :fill, fill_of(PJ_OPT)),
    row("BJ/fill", "B/fill", [:formulation], "Jacobian formulation", "one resjac! of B at the start (sparse Jacobian, no elimination)", :fill, fill_of(BJ_OPT)),

    row("D/opt/ldl", "D/opt", [:linsolver], "Linear solvers", "as D/opt, LDLᵀ", :opt, with(D_OPT; linsolver=:ldl)),
    row("P/opt/ldl", "P/opt", [:linsolver], "Linear solvers", "as P/opt, LDLᵀ", :opt, with(P_OPT; linsolver=:ldl)),
    row("P/opt/cg", "P/opt", [:linsolver], "Linear solvers", "as P/opt, conjugate gradients (Krylov.jl, its default tolerance)", :opt, with(P_OPT; linsolver=:cg)),
    row("P/opt/minres", "P/opt", [:linsolver], "Linear solvers", "as P/opt, MINRES (Krylov.jl, its default tolerance)", :opt, with(P_OPT; linsolver=:minres)),
    row("DJ/opt/cholesky", "DJ/opt", [:linsolver], "Linear solvers", "as DJ/opt, Cholesky of the normal equations", :opt, with(DJ_OPT; linsolver=:cholesky)),
    row("DJ/opt/ldl", "DJ/opt", [:linsolver], "Linear solvers", "as DJ/opt, LDLᵀ of the normal equations", :opt, with(DJ_OPT; linsolver=:ldl)),
    row("DJ/opt/lsmr", "DJ/opt", [:linsolver], "Linear solvers", "as DJ/opt, LSMR (Krylov.jl, its default tolerance)", :opt, with(DJ_OPT; linsolver=:lsmr)),
    row("PJ/opt/lsmr", "PJ/opt", [:linsolver], "Linear solvers", "as PJ/opt, LSMR (Krylov.jl, its default tolerance)", :opt, with(PJ_OPT; linsolver=:lsmr)),
    row("B/opt/ldl", "B/opt", [:linsolver], "Linear solvers", "as B/opt, LDLᵀ (the solver NLLSsolver 5.3.4 chooses for B, so that B has a 5.3.4 comparison)", :opt, with(B_OPT; linsolver=:ldl)),

    row("B/opt/elim_dense", "B/opt", [:reduction, :storage], "Elimination", "as B/opt, points eliminated, and so a dense reduced system (the parent's storage, sparse, is of the full Hessian)", :opt, B_ELIM_DENSE),
    row("B/opt/elim_sparse", "B/opt/elim_dense", [:storage], "Elimination", "as B/opt/elim_dense, sparse reduced system", :opt, with(B_ELIM_DENSE; storage=:sparse)),
    row("BJ/opt/elim", "BJ/opt", [:reduction], "Elimination", "as BJ/opt, points eliminated (by QR)", :opt, BJ_ELIM),
    row("B/fill/elim", "B/fill", [:reduction, :storage], "Elimination", "as B/fill, points eliminated, and so a dense reduced system (the parent's storage, sparse, is of the full Hessian)", :fill, B_FILL_ELIM),
    row("BJ/fill/elim", "BJ/fill", [:reduction], "Elimination", "as BJ/fill, points eliminated", :fill, BJ_FILL_ELIM),

    row("C/opt/huber", "C/opt", [:problem], "Robust costs", "as C/opt, with SOB's robust data (30 % outliers) and a Huber kernel (Huber2oKernel, width 0.05): data and kernel both differ", :opt, C_HUBER),
    row("C/opt/adaptive", "C/opt/huber", [:problem], "Robust costs", "as C/opt/huber, an adaptive kernel (GaussianPlusUniform, no adaptive Huber exists) whose parameters are optimized with the curve: two variables, so no static system", :opt, with(C_HUBER; problem=:C_adaptive)),
    row("C/opt/autodiff", "C/opt", [:problem], "Derivatives", "as C/opt, derivatives by autodiff (SOB's residual, no computeresjac)", :opt, with(C_OPT; problem=:C_autodiff)),
    row("R/opt", nothing, Symbol[], "Costs", "Rosenbrock as a non-residual cost (AbstractCost, computecostgradhess), one static variable", :opt,
        setting(; problem=:R, storage=:auto, linsolver=:auto, iterator=LM, reduction=:none)),
    row("RT/fill", nothing, Symbol[], "Costs", "one fdf! of a chain of run-time-sized 2-vectors (sparse Hessian)", :fill,
        setting(; problem=:RT, storage=:sparse, reduction=:none)),
    row("B/fill/fixedcams", "B/fill", [:unfixed], "Costs", "as B/fill, cameras fixed (unfixed = the points)", :fill, with(fill_of(B_OPT); unfixed=:points)),
    row("L/singles", nothing, Symbol[], "Single variables", "optimizesingles!: 1024 landmarks, each with its own 4 fixed cameras, each optimized alone", :singles,
        setting(; problem=:L, linsolver=:auto, iterator=LM)),
    row("M3/opt/workspace", "M3/opt", [:workspace], "Workspace reuse", "as M3/opt, with a ModelWorkspace built once, outside the timed region, and reused", :opt, with(M3_OPT; workspace=true)),
    row("O/opt", nothing, Symbol[], "Conditioning", "ODE boundary-value problem, n = 4096: sparse Hessian, Cholesky", :opt,
        setting(; problem=:O, storage=:sparse, linsolver=:cholesky, iterator=LM, reduction=:none)),

    row("P/opt@8", "P/opt", [:numthreads], "8 threads", "as P/opt, 8 threads", :opt, at8(P_OPT)),
    row("P/fill@8", "P/fill", [:numthreads], "8 threads", "as P/fill, 8 threads", :fill, at8(fill_of(P_OPT))),
    row("PJ/opt@8", "PJ/opt", [:numthreads], "8 threads", "as PJ/opt, 8 threads", :opt, at8(PJ_OPT)),
    row("PJ/fill@8", "PJ/fill", [:numthreads], "8 threads", "as PJ/fill, 8 threads", :fill, at8(fill_of(PJ_OPT))),
    row("B/opt@8", "B/opt", [:numthreads], "8 threads", "as B/opt, 8 threads", :opt, at8(B_OPT)),
    row("B/fill@8", "B/fill", [:numthreads], "8 threads", "as B/fill, 8 threads", :fill, at8(fill_of(B_OPT))),
    row("B/opt/elim_dense@8", "B/opt/elim_dense", [:numthreads], "8 threads", "as B/opt/elim_dense, 8 threads", :opt, at8(B_ELIM_DENSE)),
    row("B/fill/elim@8", "B/fill/elim", [:numthreads], "8 threads", "as B/fill/elim, 8 threads", :fill, at8(B_FILL_ELIM)),
    row("BJ/opt/elim@8", "BJ/opt/elim", [:numthreads], "8 threads", "as BJ/opt/elim, 8 threads", :opt, at8(BJ_ELIM)),
    row("BJ/fill/elim@8", "BJ/fill/elim", [:numthreads], "8 threads", "as BJ/fill/elim, 8 threads", :fill, at8(BJ_FILL_ELIM)),
    row("P/opt/ldl@8", "P/opt/ldl", [:numthreads], "8 threads", "as P/opt/ldl, 8 threads", :opt, at8(with(P_OPT; linsolver=:ldl))),
    row("B/opt/ldl@8", "B/opt/ldl", [:numthreads], "8 threads", "as B/opt/ldl, 8 threads", :opt, at8(with(B_OPT; linsolver=:ldl))),

    row("D/opt/f32", "D/opt", [:precision], "Single precision", "as D/opt, Float32 linear system", :opt, f32(D_OPT)),
    row("P/opt/f32", "P/opt", [:precision], "Single precision", "as P/opt, Float32 linear system", :opt, f32(P_OPT)),
    row("B/opt/elim_dense/f32", "B/opt/elim_dense", [:precision], "Single precision", "as B/opt/elim_dense, Float32 linear system", :opt, f32(B_ELIM_DENSE)),
    row("DJ/opt/f32", "DJ/opt", [:precision], "Single precision", "as DJ/opt, Float32 linear system", :opt, f32(DJ_OPT)),
]
