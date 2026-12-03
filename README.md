# SOO_Regression

A speed-regression table for [SecondOrderOptimization.jl](https://github.com/ojwoodford/SecondOrderOptimization.jl) and
its sibling packages (BlockLinearSystems, DampedLinearSolve, FastNorm, NLLSModel, OptimizationVariableInterface,
SIRBSDispatch): one row per test (one timed quantity), one column per checkout of the packages. It compares the packages
only against their own earlier checkouts; for comparisons with other optimizers see SmoothOptimizerBenchmark.jl.

**The table: <https://ojwoodford.github.io/SOO_Regression/>**

It was built for the author's own packages and is not registered.

## Adding a column

```julia
using SOO_Regression
addcolumn("main, 2026-12-03";
          packages = ("NLLSModel" => "main", "SecondOrderOptimization" => "main"))
```

`packages` pairs a package name with a `VersionNumber` (that version: from the registry if registered, otherwise the tag
`v<version>` of the local checkout in `~/.julia/dev/<Name>.jl`) or a `String` (a branch, tag or SHA of the local checkout
of one of the seven packages, added with `Pkg.add(path, rev)`, which leaves the checkout alone). Every package not named
takes the highest version that resolves (`highver = true`) or the lowest its compat entry in `suite/deps.toml` allows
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
the table shows the minimum. Times are comparable only between columns taken on one machine; each column records its
machine, Julia version and package versions and SHAs.

## Layout

- `src/`: the harness (standard libraries only; it never loads the packages under test)
- `suite/`: what runs inside a column's environment: the rows, the timing loop, the problems
- `results/columns/<nnn>-<label>/`: each column's metadata, `Manifest.toml`, results and log
- `results/timings.csv`: the table; `docs/index.html`: the site
- `test/`: tests of the harness (no timing)
