# SOO_Regression

A speed-regression table for [SecondOrderOptimization.jl](https://github.com/ojwoodford/SecondOrderOptimization.jl) and
its sibling packages (BlockLinearSystems, DampedLinearSolve, FastNorm, NLLSModel, OptimizationVariableInterface,
SIRBSDispatch): one row per test (one timed quantity), one column per checkout of the packages. It compares the packages
only against their own earlier checkouts; for comparisons with other optimizers see SmoothOptimizerBenchmark.jl.

**The table: <https://ojwoodford.github.io/SOO_Regression/>**

It was built for the author's own packages and is not registered.

## The columns

The table has four columns, each taken by the harness on one machine:

1. **NLLSsolver 5.3.4**, the last release of the single package before it was split into NLLSModel,
   SecondOrderOptimization and their siblings;
2. **NLLSModel 0.1.0, SecondOrderOptimization 0.2.0**, the first releases of the split packages;
3. **NLLSModel 0.2.2, SecondOrderOptimization 0.3.0**;
4. **main, 2026-12-14**: the `main` heads of all seven packages on that day (NLLSModel 0.3.1,
   SecondOrderOptimization 0.3.1, DampedLinearSolve 0.2.1, BlockLinearSystems 0.3.9).

The NLLSsolver 5.3.4 column runs the same problems and rows through the suite's NLLSsolver flavour
(`suite/adapters/nllssolver.jl`). NLLSsolver 5.3.4 chooses its linear system itself: a static system for one variable
of up to 16 dimensions, otherwise a dense block system solved by Cholesky or a sparse one solved by sparse LDLᵀ. It has
no Jacobian formulation, no elimination, no `Float32` systems, no Krylov solvers and no optimizer usable without a
model. A row is run there only when the system 5.3.4 builds for its problem has exactly the row's pinned formulation,
storage, linear solver, reduction and precision; every other row is `n/a` in that column, with the reason on hover. No
row is run with different settings. The rows `B/opt/ldl`, `B/opt/ldl@8` and `P/opt/ldl@8` were added so that the large
problems, which 5.3.4 solves by sparse LDLᵀ, have a comparison. NLLSsolver 5.3.4's stopping defaults differ from the
current packages', so trajectory flags against its column are expected.

## Adding a column

```julia
using SOO_Regression
addcolumn("main, 2026-12-03";
          packages = ("NLLSModel" => "main", "SecondOrderOptimization" => "main"))
```

`packages` pairs a package name with a `VersionNumber` (that version: from the registry if registered, otherwise the tag
`v<version>` of the local checkout in `~/.julia/dev/<Name>.jl`) or a `String` (a branch, tag or SHA of the local checkout
of one of our packages, added with `Pkg.add(path, rev)`, which leaves the checkout alone; a version that neither the
registry nor a tag has is the local `main` if its Project.toml has that version, marked "untagged"). Naming
`"NLLSsolver" => v"5.3.4"` (up to 5.x) runs the NLLSsolver flavour of the suite. Every package not named
takes the highest version that resolves (`highver = true`) or the lowest its compat entry in the flavour's deps file (`suite/deps.toml` or `suite/deps-nllssolver.toml`) allows
(`highver = false`). `addcolumn` resolves and precompiles the environment, runs the 1-thread rows in one Julia process
and the 8-thread rows in another, stores the column under `results/columns/`, regenerates `results/timings.csv` and
`docs/index.html`, and commits; `push = true` also pushes.

## How the rows are designed

Each row (`suite/rows.jl`) times one thing: an `optimize!` from a fixed start to termination, one linearization of a
model's linear system (a "fill"), one `optimizesingles!`, or a fixed calibration kernel that shows the machine's drift.
Every setting a row depends on is pinned, never recommended, and every other option is the checkout's default, so a
changed default shows as a changed time and a changed trajectory.

Rows come in families: a parent row (a problem end to end) and rows that each differ from their parent in **one**
setting (iterator, formulation, linear solver, elimination, precision, threads, ...), so that a change in a row's time
against its parent's points at that one feature. Where a second difference cannot be avoided (a sparse Jacobian takes no
Cholesky, so the Jacobian rows also change the solver), the row's description names both. A row's problem, size and
settings never change once a column holds it: a changed test is a new row.

Each row runs once untimed, then is sampled for 8 s (3 to 200 samples), each sample from a fresh copy of the start;
the table shows the minimum. A row whose run takes less than 10 µs is timed in batches: each sample times k
consecutive runs, each from its own copy of the start, with k the smallest power of two that makes a batch at least
100 µs, and records the time per run. Times are comparable only between columns taken on one machine; each column records its
machine, Julia version and package versions and SHAs.

## Layout

- `src/`: the harness (standard libraries only; it never loads the packages under test)
- `suite/`: what runs inside a column's environment: the rows, the timing loop, the problems
- `results/columns/<nnn>-<label>/`: each column's metadata, `Manifest.toml`, results and log
- `results/timings.csv`: the table; `docs/index.html`: the site
- `test/`: tests of the harness (no timing)
