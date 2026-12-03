using SOO_Regression, Test, TOML
const S = SOO_Regression

# A throwaway git repository with one commit on `main` and a tag
function throwawayrepo()
    dir = mktempdir()
    git(args...) = run(pipeline(`git -C $dir -c user.name=test -c user.email=test@example.com $args`; stdout=devnull, stderr=devnull))
    git("init", "-q", "-b", "main")
    write(joinpath(dir, "file.txt"), "one\n")
    git("add", "file.txt")
    git("commit", "-q", "-m", "first")
    git("tag", "v0.1.0")
    write(joinpath(dir, "file.txt"), "two\n")
    git("commit", "-q", "-am", "second")
    return dir
end

@testset "checkout.jl" begin
    @testset "parsing packages" begin
        p = S.parsepackages(("NLLSModel" => v"0.1.0", "SecondOrderOptimization" => "main", "StaticArrays" => v"1.9.0"))
        @test p == ["NLLSModel" => v"0.1.0", "SecondOrderOptimization" => "main", "StaticArrays" => v"1.9.0"]
        @test isempty(S.parsepackages(()))
        @test_throws ArgumentError S.parsepackages(("StaticArrays" => "master",))       # a revision of another package
        @test_throws ArgumentError S.parsepackages(("NLLSModel" => 1,))                  # neither version nor revision
        @test_throws ArgumentError S.parsepackages(("NLLSModel" => "",))                 # an empty revision
        @test_throws ArgumentError S.parsepackages(("NLLSModel" => "main", "NLLSModel" => v"0.1.0")) # twice
        @test_throws ArgumentError S.parsepackages(("NLLSModel",))                       # not a pair
        @test_throws ArgumentError S.parsepackages((:NLLSModel => "main",))              # name not a String
    end

    @testset "resolving a revision" begin
        dir = throwawayrepo()
        head = strip(read(`git -C $dir rev-parse HEAD`, String))
        first_ = strip(read(`git -C $dir rev-parse "HEAD~1"`, String))
        @test S.resolverevision(dir, "main") == head
        @test S.resolverevision(dir, "v0.1.0") == first_
        @test S.resolverevision(dir, head[1:7]) == head
        @test_throws ArgumentError S.resolverevision(dir, "nosuchbranch")
        @test_throws ArgumentError S.resolverevision(joinpath(dir, "absent"), "main")
        @test !S.isonorigin(dir, head) # no origin at all
        # A revision of one of our packages, in a devdir holding the throwaway repository under that package's name
        devdir = mktempdir()
        cp(dir, joinpath(devdir, "FastNorm.jl"))
        ch = only(S.choosepackages(S.parsepackages(("FastNorm" => "main",)), devdir))
        @test ch.source === :localrevision && ch.sha == head && ch.given == "main"
        # A version the registry does not have comes from the local tag v<version> (decision 4)
        ch = only(S.choosepackages(S.parsepackages(("FastNorm" => v"0.1.0",)), devdir))
        if v"0.1.0" in S.registeredversions("FastNorm", S.ouruuid("FastNorm"))
            @test ch.source === :registry
        else
            @test ch.source === :localtag && ch.sha == first_
        end
        @test_throws ArgumentError S.choosepackages(S.parsepackages(("FastNorm" => v"9.9.9",)), devdir)
        @test_throws ArgumentError S.choosepackages(S.parsepackages(("NoSuchPackageAnywhere" => v"1.0.0",)), devdir)
    end

    @testset "compat lower bounds" begin
        @test S.compatlowerbound("1") == v"1.0.0"
        @test S.compatlowerbound("0.8.7, 1") == v"0.8.7"
        @test S.compatlowerbound("^0.3") == v"0.3.0"
        @test_throws ArgumentError S.compatlowerbound("~0.3")
        @test_throws ArgumentError S.compatlowerbound(">= 1")
        @test S.compatranges("0.8.7, 1") == [(v"0.8.7", v"0.9.0"), (v"1.0.0", v"2.0.0")]
        @test S.compatranges("0.0.3") == [(v"0.0.3", v"0.0.4")]
        @test S.compatranges("0") == [(v"0.0.0", v"1.0.0")]
    end

    @testset "environment specifications" begin
        deps = Dict("deps" => Dict("StaticArrays" => "90137ffa-7385-5640-81b9-e52037218182", "Random" => "9a3f8284-a2c9-5f02-9a11-845980a1fd5c"),
                    "compat" => Dict("StaticArrays" => "1.5"))
        hi = S.envspecs(S.PackageChoice[], deps; highver=true)
        @test all(s -> s.version === nothing, hi)
        lo = S.envspecs(S.PackageChoice[], deps; highver=false)
        @test only(filter(s -> s.name == "StaticArrays", lo)).version == v"1.5.0" # registered, not yanked
        @test only(filter(s -> s.name == "Random", lo)).version === nothing # a standard library is not pinned
        @test_throws ArgumentError S.envspecs(S.PackageChoice[], Dict("deps" => Dict("Static" => "aedffcd0-7271-4cad-89d0-dc628f76c6d3")); highver=false)
        # The suite's own deps.toml: every direct dependency but the standard libraries has a compat entry
        suite = TOML.parsefile(joinpath(S.SUITEDIR, "deps.toml"))
        @test length(S.envspecs(S.PackageChoice[], suite; highver=false)) == length(suite["deps"])
    end

    @testset "a highver = false resolution of a small environment" begin
        deps = Dict("deps" => Dict("Static" => "aedffcd0-7271-4cad-89d0-dc628f76c6d3"), "compat" => Dict("Static" => "1.1"))
        env = mktempdir()
        r = S.buildenvironment(env, S.envspecs(S.PackageChoice[], deps; highver=false); precompile=false)
        @test r.resolve_seconds > 0
        # Static 1.1.0 is yanked: the lowest version the entry allows is 1.1.1
        @test only(TOML.parsefile(joinpath(env, "Manifest.toml"))["deps"]["Static"])["version"] == "1.1.1"
        # An unresolvable set throws with the resolver's message
        bad = [(; name="Static", uuid="aedffcd0-7271-4cad-89d0-dc628f76c6d3", version=v"99.0.0", path=nothing, rev=nothing)]
        err = try S.buildenvironment(mktempdir(), bad; precompile=false); nothing catch e e end
        @test err isa ErrorException && occursin("does not resolve", err.msg)
    end
end
