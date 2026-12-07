# The stored columns -> the table: reading each column's folder, and writing results/timings.csv

const RESULT_FIELDS = ("id", "status", "min_ns", "median_ns", "nsamples", "batch", "allocated_bytes", "iterations", "final_cost", "converged", "message")

# CSV, as the suite writes it: fields separated by commas, a field holding a comma or a quote is quoted, quotes doubled
function csvsplit(line::AbstractString)
    fields = String[]
    buf = IOBuffer()
    inquotes = false
    i = firstindex(line)
    while i <= lastindex(line)
        c = line[i]
        if inquotes
            if c == '"'
                j = nextind(line, i)
                if j <= lastindex(line) && line[j] == '"'
                    write(buf, '"')
                    i = j
                else
                    inquotes = false
                end
            else
                write(buf, c)
            end
        elseif c == '"'
            inquotes = true
        elseif c == ','
            push!(fields, String(take!(buf)))
        else
            write(buf, c)
        end
        i = nextind(line, i)
    end
    push!(fields, String(take!(buf)))
    return fields
end
csvquote(s::AbstractString) = any(c -> c in (',', '"', '\n'), s) ? "\"" * replace(s, "\"" => "\"\"") * "\"" : s

# A results.csv: id => Dict(field => value as text)
function readresults(path::AbstractString)
    lines = filter(!isempty, readlines(path))
    isempty(lines) && return Dict{String, Dict{String, String}}()
    header = csvsplit(lines[1])
    results = Dict{String, Dict{String, String}}()
    for l in lines[2:end]
        f = csvsplit(l)
        length(f) == length(header) || error("$path: a line with $(length(f)) fields, expected $(length(header)): $l")
        d = Dict(zip(header, f))
        results[d["id"]] = d
    end
    return results
end

"""
    Column

A stored column: its folder, its metadata (column.toml) and its results (id => fields).
"""
struct Column
    dir::String
    meta::Dict{String, Any}
    results::Dict{String, Dict{String, String}}
end
label(c::Column) = c.meta["label"]

# The stored columns, in the order they were added (their folders are numbered)
function readcolumns(root::AbstractString)
    dir = joinpath(root, "results", "columns")
    isdir(dir) || return Column[]
    cols = Column[]
    for d in sort!(filter(x -> isdir(joinpath(dir, x)) && occursin(r"^\d{3}-", x), readdir(dir)))
        path = joinpath(dir, d)
        push!(cols, Column(path, TOML.parsefile(joinpath(path, "column.toml")), readresults(joinpath(path, "results.csv"))))
    end
    return cols
end

# The ids of the table's rows: those of the row list, in its order, then any a stored column holds that the row list no
# longer has (a changed test is a new row; the old one stays for the columns that have it)
function tablerowids(rowids::Vector{String}, columns::Vector{Column})
    ids = copy(rowids)
    for c in columns, id in sort!(collect(keys(c.results)))
        id in ids || push!(ids, id)
    end
    return ids
end

# A cell of timings.csv: the minimum time in nanoseconds, or the status, or empty when the column has no such row
function tablecell(c::Column, id::AbstractString)
    r = get(c.results, id, nothing)
    r === nothing && return ""
    r["status"] == "ok" && return r["min_ns"]
    return r["status"]
end

"""
    writetimings(path, rowids, columns)

The table: one line per row, one field per column (the minimum time in ns, `n/a`, `failed`, or empty).
"""
function writetimings(path::AbstractString, rowids::Vector{String}, columns::Vector{Column})
    open(path, "w") do io
        println(io, join(["id"; [csvquote(label(c)) for c in columns]], ","))
        for id in tablerowids(rowids, columns)
            println(io, join([csvquote(id); [tablecell(c, id) for c in columns]], ","))
        end
    end
    return path
end

# The row list (suite/rows.jl, plain data), read into a module of its own
function loadrows(path::AbstractString=joinpath(SUITEDIR, "rows.jl"))
    m = Module(:SuiteRows)
    Base.include(m, path)
    get(name) = Base.invokelatest(getglobal, m, name) # defined by the include, in a later world
    problems = isdefined(m, :PROBLEMS) ? get(:PROBLEMS) : ()
    return (; rows = get(:ROWS), sizes = get(:PROBLEM_SIZES), settingnames = get(:SETTING_NAMES), problems)
end
