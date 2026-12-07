using SOO_Regression, Test
const S = SOO_Regression

# The NLLSsolver adapter's rule (suite/adapters/nllssolver.jl), without NLLSsolver: the adapter is included into a module
# holding a stub of the one name it reads at load time. Its run-time half (building a problem's system and reading its
# type) needs NLLSsolver and is not run here; `SYSTEMS_534` is what it read in each problem's system for 5.3.4, measured
# on 2026-12-07 (the Status of SOO_Regression-fixes.md).
const SYSTEMS_534 = Dict(
    :M3 => (; storage = :static, solver = :cholesky), :M16 => (; storage = :static, solver = :cholesky),
    :C => (; storage = :static, solver = :cholesky), :C_huber => (; storage = :static, solver = :cholesky),
    :C_autodiff => (; storage = :static, solver = :cholesky), :R => (; storage = :static, solver = :cholesky),
    :D => (; storage = :dense, solver = :cholesky),
    :P => (; storage = :sparse, solver = :ldl), :B => (; storage = :sparse, solver = :ldl), :RT => (; storage = :sparse, solver = :ldl),
    :L => (; storage = :sparse, solver = :ldl), :O => (; storage = :sparse, solver = :ldl))
const HAVE_534 = (; iterators = (:newton, :levenbergmarquardt, :dogleg, :gradientdescent, :levenbergmarquardt_dtd), gaussianplusuniform = false)

function loadadapter534()
    m = Module(:Adapter534)
    Core.eval(m, :(module NLLSsolver
                   abstract type AbstractAdaptiveResidual end
                   end))
    Base.include(m, joinpath(S.SUITEDIR, "adapters", "nllssolver.jl"))
    return m
end

# A row's class in the 5.3.4 column: nothing (runnable) or the reason it is n/a
function class534(a, r)
    reason = Base.invokelatest(a.featurereason, r, HAVE_534)
    reason === nothing || return reason
    (r.kind === :cal || !Base.invokelatest(a.pinssystem, r.settings)) && return nothing
    return Base.invokelatest(a.systemreason, r.settings, SYSTEMS_534[r.settings.problem])
end

@testset "equivalence in NLLSsolver 5.3.4" begin
    a = loadadapter534()
    rows = S.loadrows().rows
    classes = Dict(r.id => class534(a, r) for r in rows)
    # Every row is classed, and every n/a has a reason
    @test length(classes) == length(rows)
    for (id, c) in classes
        @test c === nothing || (c isa String && !isempty(c))
    end
    # The classes the fixes file expected, which the measured systems give
    runnable = sort!([id for (id, c) in classes if c === nothing])
    @test runnable == sort!(["cal", "M3/opt", "M16/opt", "D/opt", "C/opt", "M3/fill", "M16/fill", "D/fill", "P/fill", "B/fill",
                             "D/opt/lm_dtd", "D/opt/dogleg", "D/opt/newton", "P/opt/ldl", "B/opt/ldl", "C/opt/huber",
                             "C/opt/autodiff", "R/opt", "RT/fill", "B/fill/fixedcams", "L/singles", "M3/opt/workspace",
                             "P/fill@8", "B/fill@8", "P/opt/ldl@8", "B/opt/ldl@8"])
    @test classes["P/opt"] == "5.3.4 solves this system by sparse LDLᵀ; the row pins `:cholesky`"
    @test classes["D/opt/ldl"] == "5.3.4 solves this system by dense Cholesky; the row pins `:ldl`"
    @test occursin("Jacobian", classes["DJ/opt"]) && occursin("reduction", classes["B/opt/elim_dense"])
    @test occursin("Float64", classes["D/opt/f32"]) && occursin("GaussianPlusUniform", classes["C/opt/adaptive"])
    @test occursin("without a problem", classes["S/opt"])
    # A setting of :auto or nothing pins nothing; a pinned storage or solver must be the one 5.3.4 builds
    st = (; storage = :static, solver = :cholesky)
    @test Base.invokelatest(a.systemreason, (; storage = :auto, linsolver = :auto), st) === nothing
    @test Base.invokelatest(a.systemreason, (; storage = :sparse, linsolver = nothing), st) !== nothing
    @test Base.invokelatest(a.systemreason, (; storage = nothing, linsolver = :ldl), (; storage = :sparse, solver = :ldl)) === nothing
    # Convergence, as SecondOrderOptimization's isconverged classes its own bits
    conv = a.isconverged534
    @test conv(1 << 2) && conv(1 << 3) && conv(1 << 6) && conv((1 << 2) | (1 << 8))
    @test !conv(1 << 7) && !conv(1 << 8) && !conv(1 << 9) && !conv(0)
    @test !conv((1 << 2) | (1 << 1)) && !conv((1 << 6) | (1 << 10))
end
