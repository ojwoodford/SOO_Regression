using SOO_Regression, Test, TOML
const S = SOO_Regression

# A results.csv line, as the suite writes it
resultline(id, status; min_ns="", median_ns="", n="", batch="", alloc="", it="", cost="", conv="", msg="") =
    join([S.csvquote(id), status, min_ns, median_ns, n, batch, alloc, it, cost, conv, S.csvquote(msg)], ",")

# A fake column folder under root
function fakecolumn(root, n, label, lines; machine=Dict("cpu" => "Test CPU", "physical_cores" => 4, "logical_cores" => 8, "os" => "TestOS"))
    dir = joinpath(root, "results", "columns", S.columnfolder(n, label))
    mkpath(dir)
    meta = Dict{String, Any}("label" => label, "date" => "2026-12-03 10:00", "highver" => true, "julia" => "1.13.4",
                             "machine" => machine, "other_processes" => "none", "suite_commit" => "0123456789abcdef",
                             "packages" => Dict("NLLSModel" => Dict("version" => "0.2.0", "source" => "local revision", "sha" => "abcdef0123456789", "on_origin" => false),
                                                "FastNorm" => Dict("version" => "0.3.2", "source" => "registry", "tree_hash" => "fedcba9876543210")))
    open(io -> TOML.print(io, meta), joinpath(dir, "column.toml"), "w")
    write(joinpath(dir, "results.csv"), join([join(S.RESULT_FIELDS, ","); lines], "\n") * "\n")
    return dir
end

@testset "table.jl and site.jl" begin
    @test S.csvsplit("a,\"b, c\",\"say \"\"hi\"\"\",") == ["a", "b, c", "say \"hi\"", ""]
    @test S.csvsplit(S.csvquote("x, \"y\"")) == ["x, \"y\""]
    @test S.columnfolder(1, "NLLSModel 0.1.0, SOO 0.2.0") == "001-nllsmodel-0-1-0-soo-0-2-0"
    @test S.columnfolder(12, "main, 2026-12-03 (repeat)") == "012-main-2026-12-03-repeat"

    root = mktempdir()
    fakecolumn(root, 1, "first, with a comma", [
        resultline("cal", "ok"; min_ns="1000", median_ns="1100", n="10", alloc="0"),
        resultline("S/opt", "ok"; min_ns="2000", median_ns="2100", n="10", batch="64", alloc="0", it="7", cost="1.0e-20", conv="true"),
        resultline("D/opt", "n/a"; msg="ArgumentError: no such option"),
        resultline("P/opt", "failed"; msg="did not converge"),
        resultline("old/row", "ok"; min_ns="5", median_ns="5", n="3", alloc="0")])
    # The second column has no D/opt (a row missing from one column) and runs S/opt slower, on another trajectory
    fakecolumn(root, 2, "second", [
        resultline("cal", "ok"; min_ns="1010", median_ns="1100", n="10", alloc="0"),
        resultline("S/opt", "ok"; min_ns="3000", median_ns="3100", n="10", alloc="16", it="8", cost="2.0e-20", conv="true"),
        resultline("P/opt", "ok"; min_ns="900", median_ns="950", n="10", alloc="0", it="5", cost="0.5", conv="true")];
        machine=Dict("cpu" => "Other CPU", "physical_cores" => 4, "logical_cores" => 8, "os" => "TestOS"))
    cols = S.readcolumns(root)
    @test [S.label(c) for c in cols] == ["first, with a comma", "second"]
    @test cols[1].results["D/opt"]["message"] == "ArgumentError: no such option"

    rowids = ["cal", "S/opt", "D/opt", "P/opt"]
    path = S.writetimings(joinpath(root, "timings.csv"), rowids, cols)
    lines = readlines(path)
    @test S.csvsplit(lines[1]) == ["id", "first, with a comma", "second"]
    @test lines[2:end] == ["cal,1000,1010", "S/opt,2000,3000", "D/opt,n/a,", "P/opt,failed,900", "old/row,5,"]

    @test S.trajectorydiffers(cols[2].results["S/opt"], cols[1].results["S/opt"])
    @test !S.trajectorydiffers(cols[1].results["S/opt"], cols[1].results["S/opt"])
    @test S.ratiomark(cols[2].results["S/opt"], cols[1].results["S/opt"]) == ("×1.50 ▲", "slower")
    @test S.ratiomark(cols[2].results["cal"], cols[1].results["cal"]) == ("×1.01", "same")
    @test S.formattime(512) == "512 ns" && S.formattime(1.5e6) == "1.5 ms" && S.formattime(2.25e9) == "2.25 s"

    rl = S.loadrows()
    html = S.sitehtml(rl, cols)
    for r in rl.rows
        @test occursin(">" * S.htmlescape(r.id) * "</td>", html) # every row
    end
    @test occursin(">old/row</td>", html) # and the row the row list no longer has
    for c in cols
        @test occursin(S.htmlescape(S.label(c)), html) # every column
    end
    @test occursin(">n/a</td>", html) && occursin(">failed</td>", html) && occursin("2 µs", html) # each status
    @test occursin("title=\"ArgumentError: no such option\">n/a</td>", html) # an n/a cell's message, on hover
    @test occursin("10 samples of 64 runs each", html) # a batched row's batch size, on hover
    @test occursin("current packages", html) # each column's flavour (a column without the field: current)
    nll = fakecolumn(root, 3, "nllssolver", [resultline("cal", "ok"; min_ns="1000", median_ns="1100", n="10", alloc="0")])
    meta = TOML.parsefile(joinpath(nll, "column.toml"))
    meta["flavour"] = "nllssolver"
    meta["packages"] = Dict("NLLSsolver" => Dict("version" => "5.3.4", "source" => "registry", "tree_hash" => "0123456789"))
    open(io -> TOML.print(io, meta), joinpath(nll, "column.toml"), "w")
    @test occursin("NLLSsolver 5.3.4 (before the split)", S.sitehtml(rl, S.readcolumns(root)))
    @test occursin("local only", html)
    @test occursin("a different machine", html)
    @test occursin("×1.50 ▲", html) && occursin("⚑", html)
    @test !occursin(r"<script[^>]+src"i, html) && !occursin(r"<link"i, html) && !occursin("@import", html) # self-contained
    @test findfirst("data-id=\"cal\"", html).start < findfirst("data-id=\"S/opt\"", html).start
end

@testset "no local path in a committed Manifest or log" begin
    env = mktempdir()
    dev = mktempdir()
    text = """
        repo-url = "$dev/NLLSModel.jl"
          [b7e28c5a] + NLLSModel v0.2.0 `$(realpath(dev))/NLLSModel.jl#9221fac`
            Updating `$(realpath(env))/Manifest.toml`
            Updating `$env/Project.toml`
        depot $(homedir())/.julia/compiled
        other /private/var/folders/ab/cd/T/jl_x1Y2z3/file and /tmp/jl_abc/file
        """
    s = S.scrubpaths(text; devdir=dev, tmpnames=("<environment>" => env,))
    @test occursin("repo-url = \"<devdir>/NLLSModel.jl\"", s)
    @test occursin("`<devdir>/NLLSModel.jl#9221fac`", s)
    @test occursin("`<environment>/Manifest.toml`", s) && occursin("`<environment>/Project.toml`", s)
    @test occursin("depot ~/.julia/compiled", s)
    @test occursin("other <tmp>/file and <tmp>/file", s)
    @test !occursin(homedir(), s) && !occursin("/var/folders", s) && !occursin("/tmp/", s)
    # the committed columns hold none either
    root = dirname(dirname(pathof(SOO_Regression)))
    for d in readdir(joinpath(root, "results", "columns"); join=true), f in ("Manifest.toml", "log.txt")
        isfile(joinpath(d, f)) || continue
        t = read(joinpath(d, f), String)
        @test !occursin(homedir(), t) && !occursin("/var/folders", t)
    end
end
