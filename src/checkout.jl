# Package specifications -> a resolved environment: which checkout of each package a column uses, and the environment
# built from them in which the measurement processes run.

# Our packages: the only names that may be given a git revision. NLLSsolver is the single package from before the split
# (up to 5.x), which selects the suite's NLLSsolver flavour (see `flavour`).
const OUR_PACKAGES = (
    BlockLinearSystems = "a7d4e89f-9c3b-4d0e-8f5a-5b8c7d1e4f28",
    DampedLinearSolve = "d0bc3897-303a-4c2a-8def-9d5e444f89b8",
    FastNorm = "9ae3a7d3-f420-46c0-9803-30469fdd2dd1",
    NLLSModel = "b7e28c5a-4e6f-4d8b-9a1c-5d3e2f1a0b9c",
    OptimizationVariableInterface = "f1c3d78e-8b2a-4c9d-9e4f-4a7b6c0d3e17",
    SIRBSDispatch = "c8e4d12a-5f3b-4a9c-8d2e-1f6b3a7c9e04",
    SecondOrderOptimization = "a3f5c71e-3b2d-4d9a-9e20-7f8e3c4b1a50",
    NLLSsolver = "50b5cf9e-bf7a-4e29-8981-4280cbba70cb",
)
isours(name::AbstractString) = Symbol(name) in keys(OUR_PACKAGES)
ouruuid(name::AbstractString) = OUR_PACKAGES[Symbol(name)]

const SUITEDIR = joinpath(dirname(@__DIR__), "suite")

# The suite's two flavours and their direct dependencies: the current packages (NLLSModel, SecondOrderOptimization and
# their siblings), and NLLSsolver up to 5.x, the single package before the split
const FLAVOURS = (current = "deps.toml", nllssolver = "deps-nllssolver.toml")
suitedeps(flavour::Symbol) = TOML.parsefile(joinpath(SUITEDIR, FLAVOURS[flavour]))

# The packages that are part of the current packages' flavour only: naming one with NLLSsolver is an error
const SPLIT_PACKAGES = ("NLLSModel", "SecondOrderOptimization", "DampedLinearSolve", "BlockLinearSystems")

"""
    parsepackages(packages) -> Vector{Pair{String, Union{VersionNumber, String}}}

Checks the `packages` argument of `addcolumn`: pairs of a package name and a `VersionNumber` (that version) or a
`String` (a git revision of one of our packages). Throws an `ArgumentError` for anything else, for a name given twice,
for NLLSsolver at 6.0 or above, and for NLLSsolver named with a package of the split (see `flavour`).
"""
function parsepackages(packages)
    parsed = Pair{String, Union{VersionNumber, String}}[]
    for p in packages
        p isa Pair || throw(ArgumentError("packages: expected pairs name => version or revision, got $(repr(p))"))
        name, value = p
        name isa AbstractString || throw(ArgumentError("packages: a package name is a String, got $(repr(name))"))
        any(q -> first(q) == name, parsed) && throw(ArgumentError("packages: $name is given twice"))
        if value isa AbstractString
            isours(name) || throw(ArgumentError("packages: $name => \"$value\": a git revision may be given only for one of " *
                                                join(keys(OUR_PACKAGES), ", ") * "; give a VersionNumber for any other package"))
            isempty(value) && throw(ArgumentError("packages: $name has an empty revision"))
            push!(parsed, String(name) => String(value))
        elseif value isa VersionNumber
            name == "NLLSsolver" && value >= v"6" && throw(ArgumentError(nllssolver6message(value)))
            push!(parsed, String(name) => value)
        else
            throw(ArgumentError("packages: $name => $(repr(value)): expected a VersionNumber or a String (a git revision)"))
        end
    end
    flavour(parsed) # rejects NLLSsolver named with a package of the split
    return parsed
end

nllssolver6message(v) = "packages: NLLSsolver $v: NLLSsolver 6.0 and later is a wrapper of the split packages; name the " *
    "packages it wraps instead (" * join(SPLIT_PACKAGES, ", ") * "). NLLSsolver is supported up to 5.x, the single package"

"""
    flavour(specs) -> Symbol

The suite's flavour that a column's package specifications select: `:nllssolver` when they name NLLSsolver (up to 5.x,
the single package before the split), otherwise `:current`. NLLSsolver named together with one of the split packages
(NLLSModel, SecondOrderOptimization, DampedLinearSolve, BlockLinearSystems) is an `ArgumentError`.
"""
function flavour(specs)
    names = [first(p) for p in specs]
    "NLLSsolver" in names || return :current
    both = filter(in(SPLIT_PACKAGES), names)
    isempty(both) || throw(ArgumentError("packages: NLLSsolver cannot be named with " * join(both, ", ") * ": NLLSsolver " *
        "(up to 5.x) is the single package from before the split, and a column measures either it or the split packages " *
        "(" * join(SPLIT_PACKAGES, ", ") * ")"))
    return :nllssolver
end

# The version in the Project.toml of a commit of a local repository, or nothing
function projectversion(repo::AbstractString, sha::AbstractString)
    out = IOBuffer()
    success(pipeline(`git --no-optional-locks -C $repo show $sha:Project.toml`; stdout=out, stderr=devnull)) || return nothing
    v = get(TOML.parse(String(take!(out))), "version", nothing)
    return v === nothing ? nothing : VersionNumber(v)
end

# Git, read-only, in another repository: never takes the optional index lock
gitread(repo, args...) = readchomp(`git --no-optional-locks -C $repo $args`)

"""
    resolverevision(repo, rev) -> String

The full SHA of the commit `rev` (a branch, tag or SHA) names in the git repository `repo`.
"""
function resolverevision(repo::AbstractString, rev::AbstractString)
    isdir(repo) || throw(ArgumentError("no repository at $repo"))
    out = IOBuffer()
    ok = success(pipeline(`git --no-optional-locks -C $repo rev-parse --verify --quiet $(rev * "^{commit}")`; stdout=out, stderr=devnull))
    ok || throw(ArgumentError("revision \"$rev\" does not name a commit in $repo"))
    return strip(String(take!(out)))
end

# Whether a commit is on a remote-tracking branch of `origin` (as last fetched): one that is not is "local only"
function isonorigin(repo::AbstractString, sha::AbstractString)
    out = try
        gitread(repo, "branch", "-r", "--contains", sha)
    catch
        return false
    end
    return any(l -> startswith(strip(l), "origin/"), split(out, '\n'))
end

# The registered versions of a package (by name and UUID) in the reachable registries, yanked versions left out
function registeredversions(name::AbstractString, uuid::Union{AbstractString, Nothing}=nothing)
    versions = VersionNumber[]
    for reg in Pkg.Registry.reachable_registries()
        for u in Pkg.Registry.uuids_from_name(reg, name)
            uuid === nothing || string(u) == uuid || continue
            entry = reg[u]
            # Julia 1.10's registry_info takes the entry alone; later versions take the registry too
            info = applicable(Pkg.Registry.registry_info, reg, entry) ? Pkg.Registry.registry_info(reg, entry) : Pkg.Registry.registry_info(entry)
            append!(versions, (v for (v, vi) in info.version_info if !vi.yanked))
        end
    end
    return sort!(unique!(versions))
end

"""
    PackageChoice

Where a column takes one package from: `source` is `:registry` (a registered version, or for a package not named,
whatever the resolver picks there), `:localtag` (the tag `v<version>` of the local checkout, for a version the registry
does not have), `:untagged` (the local `main` commit, whose Project.toml has a version neither the registry nor a tag has)
or `:localrevision` (a git revision of the local checkout). `sha` is the full SHA of a local commit.
"""
struct PackageChoice
    name::String
    uuid::Union{String, Nothing}
    given::Union{VersionNumber, String, Nothing} # as the caller gave it; nothing for a package not named
    source::Symbol
    version::Union{VersionNumber, Nothing}
    path::Union{String, Nothing}
    sha::Union{String, Nothing}
end

"""
    choosepackages(specs, devdir) -> Vector{PackageChoice}

Decision 4: a package given as a version is taken from the registry if registered there, otherwise from the tag
`v<version>` of its local checkout `devdir/<Name>.jl`, otherwise (SOO_Regression-fixes.md, default 7) from the local
`main` commit if its Project.toml has that version (`:untagged`); a package given as a revision is that revision of
the local checkout, resolved to a full SHA at once. A revision of NLLSsolver whose Project.toml has a version of 6.0 or
above is an `ArgumentError`.
"""
function choosepackages(specs, devdir::AbstractString)
    choices = PackageChoice[]
    for (name, value) in specs
        uuid = isours(name) ? ouruuid(name) : nothing
        repo = joinpath(devdir, name * ".jl")
        if value isa String
            sha = resolverevision(repo, value)
            if name == "NLLSsolver"
                v = projectversion(repo, sha)
                v !== nothing && v >= v"6" && throw(ArgumentError(nllssolver6message("$v (revision \"$value\")")))
            end
            push!(choices, PackageChoice(name, uuid, value, :localrevision, nothing, repo, sha))
        elseif value in registeredversions(name, uuid)
            push!(choices, PackageChoice(name, uuid, value, :registry, value, nothing, nothing))
        elseif isours(name) && isdir(repo)
            tag = try
                resolverevision(repo, "v$value")
            catch
                nothing
            end
            if tag !== nothing
                push!(choices, PackageChoice(name, uuid, value, :localtag, value, repo, tag))
            else
                main = try
                    resolverevision(repo, "main")
                catch
                    nothing
                end
                (main !== nothing && projectversion(repo, main) == value) ||
                    throw(ArgumentError("$name $value is not in the registry, $repo has no tag v$value, and its main is not at version $value"))
                push!(choices, PackageChoice(name, uuid, value, :untagged, value, repo, main))
            end
        else
            throw(ArgumentError("$name $value is not in the registry" * (isours(name) ? " and there is no checkout at $repo" : "")))
        end
    end
    return choices
end

# The ranges an entry of a [compat] section allows, each `(lower, upper)` with `upper` excluded: its comma-separated
# caret specifiers. Only plain and caret specifiers are read (the suite's deps.toml uses no others).
function compatranges(spec::AbstractString)
    ranges = Tuple{VersionNumber, VersionNumber}[]
    for part in split(spec, ',')
        s = strip(part)
        startswith(s, '^') && (s = s[2:end])
        occursin(r"^\d+(\.\d+){0,2}$", s) || throw(ArgumentError("compat entry \"$spec\": only plain or caret specifiers are read, not \"$(strip(part))\""))
        n = length(split(s, '.'))
        lo = VersionNumber(s)
        # The first non-zero component given is the breaking one; a specifier of zeros only fixes what it gives
        hi = if lo.major > 0 || n == 1
            VersionNumber(lo.major + 1)
        elseif lo.minor > 0 || n == 2
            VersionNumber(0, lo.minor + 1)
        else
            VersionNumber(0, 0, lo.patch + 1)
        end
        push!(ranges, (lo, hi))
    end
    isempty(ranges) && throw(ArgumentError("empty compat entry"))
    return ranges
end
compatlowerbound(spec::AbstractString) = minimum(first, compatranges(spec))

# Decision 5's fallback: the lowest registered (not yanked) version that a compat entry allows
function lowestcompatible(name::AbstractString, uuid::AbstractString, spec::AbstractString)
    ranges = compatranges(spec)
    allowed = filter(v -> any(r -> r[1] <= v < r[2], ranges), registeredversions(name, uuid))
    isempty(allowed) && throw(ArgumentError("highver = false: no registered version of $name satisfies its compat entry \"$spec\""))
    return first(allowed)
end

const STDLIB_NAMES = ("LinearAlgebra", "Random", "SparseArrays")

"""
    envspecs(choices, deps; highver) -> Vector{NamedTuple}

The packages added to a column's environment: every direct dependency in `deps` (a parsed deps.toml) and every package
named, each as `(; name, uuid, version, path, rev)`. A named package is pinned as chosen; a dependency not named is taken
from the registry, unconstrained if `highver`, otherwise pinned at the lowest registered, not yanked, version its compat
entry in `deps` allows (decision 5's fallback: Resolver.jl was not used, see the Status). Pkg resolves everything else.
"""
function envspecs(choices::Vector{PackageChoice}, deps::AbstractDict; highver::Bool)
    specs = NamedTuple[]
    named = Set(c.name for c in choices)
    for c in choices
        if c.source === :registry
            push!(specs, (; name=c.name, uuid=c.uuid, version=c.version, path=nothing, rev=nothing))
        else
            push!(specs, (; name=c.name, uuid=c.uuid, version=nothing, path=c.path, rev=c.sha))
        end
    end
    compat = get(deps, "compat", Dict{String, Any}())
    for (name, uuid) in sort!(collect(deps["deps"]); by=first)
        name in named && continue
        version = if highver || name in STDLIB_NAMES
            nothing
        else
            haskey(compat, name) || throw(ArgumentError("highver = false: deps.toml has no compat entry for $name"))
            lowestcompatible(name, uuid, compat[name])
        end
        push!(specs, (; name, uuid, version, path=nothing, rev=nothing))
    end
    return specs
end

# The Julia code that builds the environment, run in a separate process so that the harness never loads our packages
# and keeps its own active project. Pkg's automatic precompilation is off here; it is a separate, timed step.
function addscript(specs)
    io = IOBuffer()
    println(io, "using Pkg")
    println(io, "specs = Pkg.PackageSpec[]")
    for s in specs
        args = ["name = $(repr(s.name))"]
        s.uuid === nothing || push!(args, "uuid = $(repr(s.uuid))")
        s.version === nothing || push!(args, "version = $(repr(string(s.version)))")
        s.path === nothing || push!(args, "path = $(repr(s.path))")
        s.rev === nothing || push!(args, "rev = $(repr(s.rev))")
        println(io, "push!(specs, Pkg.PackageSpec(; ", join(args, ", "), "))")
    end
    println(io, "Pkg.add(specs)")
    println(io, "Pkg.instantiate()")
    return String(take!(io))
end

# Runs `code` in a fresh Julia process with project `env`; returns (succeeded, combined output, seconds)
function runjulia(code::AbstractString, env::AbstractString; threads::Integer=1, extraenv=Pair{String, String}[])
    cmd = `$(Base.julia_cmd()) --startup-file=no --project=$env -t $threads -e $code`
    cmd = addenv(cmd, "JULIA_PKG_PRECOMPILE_AUTO" => "0", extraenv...)
    out = IOBuffer()
    t = time()
    ok = success(pipeline(ignorestatus(cmd); stdout=out, stderr=out))
    return ok, String(take!(out)), time() - t
end

"""
    buildenvironment(dir, specs; precompile = true) -> (; resolve_seconds, precompile_seconds, log)

Builds the environment in `dir` (an empty directory) from `specs` (`envspecs`): resolves, instantiates and, if
`precompile`, precompiles it. An unresolvable set throws an `ErrorException` holding the resolver's message.
"""
function buildenvironment(dir::AbstractString, specs; precompile::Bool=true)
    ok, log, resolve_seconds = runjulia(addscript(specs), dir)
    ok || error("The environment does not resolve:\n" * log)
    precompile_seconds = 0.0
    if precompile
        ok, plog, precompile_seconds = runjulia("using Pkg; Pkg.precompile(; strict=true)", dir)
        log *= plog
        ok || error("The environment does not precompile:\n" * plog)
    end
    return (; resolve_seconds, precompile_seconds, log)
end

"""
    manifestpackages(manifest_path) -> Dict{String, Dict{String, Any}}

What a resolved Manifest.toml holds for each of our packages: version, git-tree-sha1, and for a local checkout the
repository and revision it was added from.
"""
function manifestpackages(manifest_path::AbstractString)
    manifest = TOML.parsefile(manifest_path)
    deps = get(manifest, "deps", manifest) # format 2 has a "deps" table
    found = Dict{String, Dict{String, Any}}()
    for name in string.(keys(OUR_PACKAGES))
        haskey(deps, name) || continue
        found[name] = only(deps[name])
    end
    return found
end

# The record of our packages for column.toml: version, SHA or registry tree hash, where each came from, and whether
# a local commit is on origin
function packagerecord(manifest_path::AbstractString, choices::Vector{PackageChoice})
    entries = manifestpackages(manifest_path)
    record = Dict{String, Any}()
    for (name, entry) in sort!(collect(entries); by=first)
        c = findfirst(x -> x.name == name, choices)
        r = Dict{String, Any}("version" => get(entry, "version", ""))
        if c !== nothing && choices[c].source !== :registry
            ch = choices[c]
            r["source"] = ch.source === :localtag ? "local tag" : ch.source === :untagged ? "local main, untagged" : "local revision"
            r["sha"] = ch.sha
            r["given"] = string(ch.given)
            r["on_origin"] = isonorigin(ch.path, ch.sha)
        else
            r["source"] = "registry"
            r["tree_hash"] = get(entry, "git-tree-sha1", "")
            c === nothing || (r["given"] = string(choices[c].given))
        end
        record[name] = r
    end
    return record
end
