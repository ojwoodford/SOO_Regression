# Launching the measurement processes and collecting a column: the machine, other work on it, the two processes, the
# column's folder, and `addcolumn`, which does all of it.

# Decision 8: the machine, without its host name (the repository is public)
function machineinfo()
    cpu = Sys.cpu_info()
    physical = Sys.isapple() ? tryparse(Int, strip(read(`sysctl -n hw.physicalcpu`, String))) : nothing
    os = Sys.isapple() ? "macOS " * strip(read(`sw_vers -productVersion`, String)) : string(Sys.KERNEL)
    return Dict{String, Any}("cpu" => isempty(cpu) ? "unknown" : strip(cpu[1].model), "logical_cores" => Sys.CPU_THREADS,
                             "physical_cores" => something(physical, Sys.CPU_THREADS), "os" => os, "arch" => string(Sys.ARCH),
                             "memory_gib" => round(Sys.total_memory() / 2^30; digits=1))
end
machinekey(m::AbstractDict) = (get(m, "cpu", ""), get(m, "logical_cores", 0), get(m, "physical_cores", 0), get(m, "os", ""))

# The pids of this process and of everything it started
function ownpids()
    lines = split(read(`ps -Ao pid=,ppid=`, String), '\n'; keepempty=false)
    parent = Dict{Int, Int}()
    for l in lines
        f = split(strip(l))
        length(f) == 2 && (parent[parse(Int, f[1])] = parse(Int, f[2]))
    end
    own = Set([getpid()])
    changed = true
    while changed
        changed = false
        for (p, pp) in parent
            if pp in own && !(p in own)
                push!(own, p)
                changed = true
            end
        end
    end
    return own
end

# Other Julia processes using CPU (more than `threshold` percent): (pid, %cpu, command) each
function otherjulia(; threshold=5.0)
    own = ownpids()
    busy = Tuple{Int, Float64, String}[]
    for l in split(read(`ps -Ao pid=,pcpu=,comm=`, String), '\n'; keepempty=false)
        f = split(strip(l); limit=3)
        length(f) == 3 || continue
        pid, cpu, comm = parse(Int, f[1]), parse(Float64, f[2]), f[3]
        pid in own && continue
        occursin(r"julia"i, basename(comm)) || continue
        cpu > threshold && push!(busy, (pid, cpu, basename(comm)))
    end
    return busy
end

# Before a measurement process: wait up to `maxwait` seconds for other Julia processes to stop using CPU, then run anyway.
# Returns a description of what else was running, for the column's metadata ("" if nothing).
function waitforquiet(; maxwait=30 * 60, poll=30)
    t0 = time()
    busy = otherjulia()
    while !isempty(busy) && time() - t0 < maxwait
        @info "Other Julia processes are using CPU; waiting" busy
        sleep(poll)
        busy = otherjulia()
    end
    waited = round(Int, time() - t0)
    isempty(busy) && return waited > 0 ? "other Julia processes were using CPU; waited $waited s for them to finish" : ""
    return "after waiting $waited s, still running: " * join(("julia pid $p at $(c) % CPU" for (p, c, _) in busy), "; ")
end

const RUNNER = joinpath(SUITEDIR, "runner.jl")

# One measurement process: `nthreads` Julia threads (and BLAS threads, set by the runner), appending to `out` and
# logging to `log`. Returns (exit code, wall seconds).
function runmeasurement(env::AbstractString, nthreads::Integer, out::AbstractString, log::IO)
    cmd = `$(Base.julia_cmd()) --startup-file=no --project=$env -t $nthreads $RUNNER $out $nthreads`
    t = time()
    p = run(pipeline(ignorestatus(cmd); stdout=log, stderr=log))
    return p.exitcode, time() - t
end

# Rows of an n-thread process that its results do not hold (the process ended before them) are recorded as failed
function completeresults!(path::AbstractString, rows, nthreads::Integer, exitcode::Integer)
    have = isfile(path) ? keys(readresults(path)) : String[]
    isfile(path) || write(path, join(RESULT_FIELDS, ",") * "\n")
    open(path, "a") do io
        for r in rows
            r.threads == nthreads && !(r.id in have) || continue
            msg = "the $nthreads-thread measurement process ended (exit code $exitcode) before this row"
            println(io, join([csvquote(r.id), "failed", "", "", "", "", "", "", "", "", csvquote(msg)], ","))
        end
    end
end

# The folder name of a column: its number and its label in lower case, runs of other characters as one hyphen
function columnfolder(n::Integer, label::AbstractString)
    slug = strip(replace(lowercase(label), r"[^a-z0-9]+" => "-"), '-')
    return string(lpad(n, 3, '0'), "-", slug)
end

gitrepo(root, args...) = readchomp(`git -C $root $args`)

# The repository is public: the committed Manifest and log name no local path. `tmpnames` maps a placeholder to a
# temporary directory (both its given and its resolved form are replaced); the dev directory becomes `<devdir>`, the
# home directory `~`, and any other system temporary path `<tmp>`.
function scrubpaths(text::AbstractString; devdir::AbstractString=joinpath(homedir(), ".julia", "dev"), tmpnames=())
    pairs = Pair{String, String}[]
    for (name, path) in tmpnames, p in unique((path, realpath(path)))
        push!(pairs, rstrip(p, '/') => name)
    end
    for p in unique((devdir, ispath(devdir) ? realpath(devdir) : devdir))
        push!(pairs, rstrip(p, '/') => "<devdir>")
    end
    for p in unique((homedir(), realpath(homedir())))
        push!(pairs, rstrip(p, '/') => "~")
    end
    sort!(pairs; by=p -> -length(first(p))) # the longest first, so a directory inside another is named for itself
    for p in pairs
        text = replace(text, p)
    end
    return replace(text, r"(/private)?/var/folders/[^\s`\"']*?/T/[^\s/`\"']+" => "<tmp>", r"/tmp/[^\s/`\"']+" => "<tmp>")
end
scrubcopy(from, to; kw...) = write(to, scrubpaths(read(from, String); kw...))

# Regenerates results/timings.csv and docs/index.html from the stored columns
function regenerate(root::AbstractString)
    rl = loadrows()
    columns = readcolumns(root)
    writetimings(joinpath(root, "results", "timings.csv"), String[r.id for r in rl.rows], columns)
    mkpath(joinpath(root, "docs"))
    write(joinpath(root, "docs", "index.html"), sitehtml(rl, columns))
    return nothing
end

"""
    addcolumn(label; packages = (), highver = true, devdir = joinpath(homedir(), ".julia", "dev"), push = false)

Builds a checkout of the packages, runs every row of the suite on it and adds it to the table as a new column.

`packages` holds pairs `name => version or revision`: a `VersionNumber` is that version (from the registry if it is
registered there, otherwise from the tag `v<version>` of the local checkout `devdir/<name>.jl`); a `String` is a git
revision (branch, tag or SHA) of the local checkout of one of our packages, resolved to a full SHA at once and
added with `Pkg.add(path, rev)`, which leaves the checkout's working tree alone. A version that neither the registry nor
a tag has is taken from the local `main` commit if its Project.toml has that version ("untagged"). Every package not
named takes the highest version that resolves if `highver`, and otherwise the lowest that its compat entry in the
flavour's deps file allows.

Naming NLLSsolver (up to 5.x, the single package before the split: `"NLLSsolver" => v"5.3.4"`) selects the suite's
NLLSsolver flavour, whose direct dependencies are `suite/deps-nllssolver.toml` and whose adapter is
`suite/adapters/nllssolver.jl`; otherwise the column uses the current packages' flavour (`suite/deps.toml`,
`suite/adapters/current.jl`). NLLSsolver at 6.0 or above (the wrapper), or named with NLLSModel,
SecondOrderOptimization, DampedLinearSolve or BlockLinearSystems, is an `ArgumentError`, raised before any work.

The column's environment is resolved, instantiated and precompiled in a temporary directory; then every 1-thread row
runs in one process and every 8-thread row in another. The column's folder (`results/columns/<nnn>-<label>/`) receives
its metadata (`column.toml`), the `Manifest.toml`, the results and the log; `results/timings.csv` and `docs/index.html`
are regenerated, and everything is committed ("Column: <label>"), and pushed if `push`. A checkout that does not
resolve adds nothing and throws with the resolver's message. A column is added whatever its rows' statuses.
"""
function addcolumn(label::AbstractString; packages=(), highver::Bool=true,
                   devdir::AbstractString=joinpath(homedir(), ".julia", "dev"), push::Bool=false)
    root = dirname(SUITEDIR)
    columns = readcolumns(root)
    any(c -> SOO_Regression.label(c) == label, columns) && throw(ArgumentError("a column labelled \"$label\" exists already"))
    isempty(strip(label)) && throw(ArgumentError("the label is empty"))
    specs = parsepackages(packages)
    fl = flavour(specs)
    started = now()
    times = Dict{String, Any}()

    # The checkout: revisions resolved to SHAs at once, then the environment
    choices = choosepackages(specs, devdir)
    deps = suitedeps(fl)
    env = mktempdir()
    built = buildenvironment(env, envspecs(choices, deps; highver))
    times["resolve_seconds"] = round(built.resolve_seconds; digits=1)
    times["precompile_seconds"] = round(built.precompile_seconds; digits=1)

    # The measurement processes, into a staging folder; the column's folder is written only once they are done
    stage = mktempdir()
    out = joinpath(stage, "results.csv")
    rl = loadrows()
    other = String[]
    open(joinpath(stage, "log.txt"), "w") do log
        print(log, built.log)
        for n in (1, 8)
            o = waitforquiet()
            isempty(o) || push!(other, "before the $n-thread process: " * o)
            println(log, "\n==== $n-thread measurement process ====")
            flush(log)
            code, secs = runmeasurement(env, n, out, log)
            times["process$(n)_seconds"] = round(secs; digits=1)
            code == 0 || println(log, "the $n-thread process exited with code $code")
            completeresults!(out, rl.rows, n, code)
        end
    end

    # The column's folder
    n = isempty(columns) ? 1 : parse(Int, first(basename(columns[end].dir), 3)) + 1
    dir = joinpath(root, "results", "columns", columnfolder(n, label))
    mkpath(dir)
    tmpnames = ("<environment>" => env, "<staging>" => stage)
    scrubcopy(joinpath(env, "Manifest.toml"), joinpath(dir, "Manifest.toml"); devdir, tmpnames)
    cp(out, joinpath(dir, "results.csv"))
    scrubcopy(joinpath(stage, "log.txt"), joinpath(dir, "log.txt"); devdir, tmpnames)
    suitecommit = gitrepo(root, "rev-parse", "HEAD")
    suitedirty = !isempty(gitrepo(root, "status", "--porcelain", "--", "suite"))
    meta = Dict{String, Any}(
        "label" => label,
        "date" => format(started, "yyyy-mm-dd HH:MM"),
        "highver" => highver,
        "flavour" => string(fl),
        "highver_false_method" => highver ? "" : "each direct dependency not named pinned at the lowest registered version its compat entry in suite/$(FLAVOURS[fl]) allows (Resolver.jl not used)",
        "specifications" => [Dict("name" => k, "value" => string(v), "kind" => v isa VersionNumber ? "version" : "revision") for (k, v) in specs],
        "packages" => packagerecord(joinpath(dir, "Manifest.toml"), choices),
        "julia" => string(VERSION),
        "machine" => machineinfo(),
        "threads" => Dict("processes" => [1, 8], "blas" => [1, 8]),
        "other_processes" => isempty(other) ? "none" : join(other, " | "),
        "suite_commit" => suitecommit * (suitedirty ? " (suite/ modified)" : ""),
        "wall_seconds" => times,
    )
    open(io -> TOML.print(io, meta; sorted=true), joinpath(dir, "column.toml"), "w")

    regenerate(root)
    gitrepo(root, "add", "--", relpath(dir, root), "results/timings.csv", "docs/index.html")
    gitrepo(root, "commit", "-q", "-m", "Column: $label")
    push && gitrepo(root, "push", "origin", "main")
    return dir
end
