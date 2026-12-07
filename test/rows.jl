using SOO_Regression, Test
const S = SOO_Regression

@testset "rows.jl" begin
    rl = S.loadrows()
    rows = rl.rows
    ids = [r.id for r in rows]
    byid = Dict(r.id => r for r in rows)
    @test allunique(ids)
    @test first(rows).id == "cal" # the drift row first
    for r in rows
        @test r.kind in (:opt, :singles, :fill, :cal)
        @test r.threads in (1, 8) && r.threads == r.settings.numthreads
        @test keys(r.settings) == rl.settingnames
        @test r.settings.precision in (Float64, Float32)
        if r.parent === nothing
            @test isempty(r.differs)
        else
            @test haskey(byid, r.parent) # every parent exists
            p = byid[r.parent]
            changed = [k for k in keys(r.settings) if r.settings[k] != p.settings[k]]
            @test Set(changed) == Set(r.differs) # exactly the differences declared
            @test 1 <= length(r.differs) <= 2
            @test r.kind == p.kind
        end
        if endswith(r.id, "@8")
            @test r.parent == chop(r.id; tail=2) && r.differs == [:numthreads] && r.threads == 8 && r.settings.numthreads == 8
        else
            @test r.threads == 1
        end
        if endswith(r.id, "/f32")
            @test r.parent == chop(r.id; tail=4) && r.differs == [:precision] && r.settings.precision === Float32
        end
        r.kind === :fill && @test r.settings.linsolver === nothing && r.settings.iterator === nothing
    end
    # Each feature's rows are contiguous: the site shows one group per feature
    features = [r.feature for r in rows]
    runs = [features[1]; [features[i] for i in 2:length(features) if features[i] != features[i - 1]]]
    @test allunique(runs)
    # Every problem a row uses has a size
    for r in rows
        p = r.settings.problem
        p === :cal || @test Symbol(first(split(string(p), '_'))) in keys(rl.sizes)
    end
    # every problem a row uses is described for the site, once, and nothing else is
    used = Set(r.settings.problem for r in rows if r.kind !== :cal)
    described = [p.id for p in rl.problems]
    @test allunique(described)
    @test Set(described) == used
    for p in rl.problems
        @test !isempty(p.name) && !isempty(p.size) && !isempty(p.description) && !isempty(p.source)
    end
    html = S.sitehtml(rl, S.Column[])
    @test occursin("<h2 id=\"problems\">", html)
    @test all(p -> occursin("id=\"problem-$(p.id)\"", html), rl.problems)
    @test occursin("href=\"#problem-B\"", html)
    @test findfirst("id=\"table\"", html).start < findfirst("id=\"problems\"", html).start # below the table
end
