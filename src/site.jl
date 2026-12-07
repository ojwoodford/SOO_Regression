# The table -> docs/index.html: one self-contained file (no external script, stylesheet or font), readable with scripts
# off. The table is in the HTML with each cell's ratio to the previous column; the script only adds the choice of the
# reference column, and recomputes the ratios and flags for it.

# Decision 6 (starting values, rules.md 26): a cell is coloured when its time differs from the reference's by more than
# this fraction; a trajectory flag is raised when the iterations differ or the final cost differs by more than this
# relative amount
const TIME_THRESHOLD = 0.05
const COST_THRESHOLD = 1e-8

htmlescape(s) = replace(string(s), "&" => "&amp;", "<" => "&lt;", ">" => "&gt;", "\"" => "&quot;")

function formattime(ns::Real)
    ns < 1e3 && return @sprintf("%.0f ns", ns)
    ns < 1e6 && return @sprintf("%.3g µs", ns / 1e3)
    ns < 1e9 && return @sprintf("%.3g ms", ns / 1e6)
    return @sprintf("%.3g s", ns / 1e9)
end

parsenum(s) = s === nothing || isempty(s) ? nothing : tryparse(Float64, s)

# Whether two runs followed different trajectories: their iteration counts differ, or their final costs differ by more
# than COST_THRESHOLD relative
function trajectorydiffers(a::AbstractDict, b::AbstractDict)
    ia, ib = parsenum(get(a, "iterations", "")), parsenum(get(b, "iterations", ""))
    ca, cb = parsenum(get(a, "final_cost", "")), parsenum(get(b, "final_cost", ""))
    ia !== nothing && ib !== nothing && ia != ib && return true
    ca !== nothing && cb !== nothing && abs(ca - cb) > COST_THRESHOLD * max(abs(ca), abs(cb), floatmin()) && return true
    return false
end
trajectorytext(r::AbstractDict) = "$(get(r, "iterations", "")) iterations, final cost $(get(r, "final_cost", ""))"

# The ratio of a cell to the reference cell, as text and class: "" when either is not an ok time
function ratiomark(r, ref)
    (r === nothing || ref === nothing || r["status"] != "ok" || ref["status"] != "ok") && return "", ""
    q = parse(Float64, r["min_ns"]) / parse(Float64, ref["min_ns"])
    abs(q - 1) <= TIME_THRESHOLD && return @sprintf("×%.2f", q), "same"
    return q > 1 ? (@sprintf("×%.2f ▲", q), "slower") : (@sprintf("×%.2f ▼", q), "faster")
end

function settingstext(s)
    parts = String[]
    s.formulation === nothing || push!(parts, string(s.formulation))
    s.storage === nothing || push!(parts, "storage " * string(s.storage))
    s.linsolver === nothing || push!(parts, string(s.linsolver))
    s.iterator === nothing || push!(parts, string(s.iterator))
    s.reduction === nothing || push!(parts, "reduction " * string(s.reduction))
    push!(parts, string(s.precision))
    push!(parts, "numthreads $(s.numthreads)")
    s.workspace && push!(parts, "ModelWorkspace")
    s.unfixed === :all || push!(parts, "unfixed $(s.unfixed)")
    return join(parts, ", ")
end

# The flavour of the suite a column ran (column.toml; a column without the field ran the current packages' flavour)
function flavourtext(m::AbstractDict)
    get(m, "flavour", "current") == "nllssolver" || return "current packages"
    v = get(get(get(m, "packages", Dict()), "NLLSsolver", Dict()), "version", "")
    return "NLLSsolver " * v * " (before the split)"
end

function columnheader(io, c::Column, i::Int, firstmachine)
    m = c.meta
    println(io, "<th class=\"col\" data-col=\"$i\"><details><summary><span class=\"label\">", htmlescape(label(c)),
            "</span><br><span class=\"flavour\">", htmlescape(flavourtext(m)), "</span><br><span class=\"date\">",
            htmlescape(get(m, "date", "")), "</span></summary><dl>")
    println(io, "<dt>Flavour</dt><dd>", htmlescape(flavourtext(m)), "</dd>")
    for (name, p) in sort!(collect(get(m, "packages", Dict())); by=first)
        id = haskey(p, "sha") ? "SHA " * first(p["sha"], 10) : "tree " * first(get(p, "tree_hash", ""), 10)
        localonly = get(p, "on_origin", true) == false ? " <strong class=\"local\">local only</strong>" : ""
        println(io, "<dt>", htmlescape(name), "</dt><dd>", htmlescape(get(p, "version", "")), ", ", htmlescape(id), ", ",
                htmlescape(get(p, "source", "")), haskey(p, "given") ? " (given " * htmlescape(p["given"]) * ")" : "", localonly, "</dd>")
    end
    mach = get(m, "machine", Dict())
    println(io, "<dt>Julia</dt><dd>", htmlescape(get(m, "julia", "")), "</dd>")
    println(io, "<dt>Machine</dt><dd>", htmlescape(get(mach, "cpu", "")), ", ", get(mach, "physical_cores", ""), " cores (",
            get(mach, "logical_cores", ""), " logical), ", htmlescape(get(mach, "os", "")), "</dd>")
    println(io, "<dt>highver</dt><dd>", get(m, "highver", ""), "</dd>")
    println(io, "<dt>Also running</dt><dd>", htmlescape(get(m, "other_processes", "")), "</dd>")
    println(io, "<dt>Suite</dt><dd>", htmlescape(first(get(m, "suite_commit", ""), 10)), "</dd>")
    println(io, "</dl></details>")
    firstmachine !== nothing && machinekey(mach) != firstmachine &&
        println(io, "<div class=\"warn\">⚠ a different machine from the first column's: times are not comparable</div>")
    println(io, "</th>")
end

function cell(io, c::Column, i::Int, id::AbstractString, ref::Union{Column, Nothing})
    r = get(c.results, id, nothing)
    if r === nothing
        println(io, "<td class=\"cell missing\" data-col=\"$i\"></td>")
        return
    end
    st = r["status"]
    attrs = " data-col=\"$i\" data-status=\"$(htmlescape(st))\""
    st == "ok" && (attrs *= " data-ns=\"$(r["min_ns"])\"")
    isempty(get(r, "iterations", "")) || (attrs *= " data-it=\"$(r["iterations"])\"")
    isempty(get(r, "final_cost", "")) || (attrs *= " data-cost=\"$(r["final_cost"])\"")
    if st != "ok"
        println(io, "<td class=\"cell $(st == "n/a" ? "na" : "failed")\"", attrs, " title=\"", htmlescape(get(r, "message", "")), "\">",
                htmlescape(st), "</td>")
        return
    end
    refr = ref === nothing ? nothing : get(ref.results, id, nothing)
    text, cls = ratiomark(r, refr)
    k = something(tryparse(Int, get(r, "batch", "")), 1)
    title = "median $(formattime(parse(Float64, r["median_ns"]))), $(r["nsamples"]) samples" *
            (k > 1 ? " of $k runs each (time per run)" : "") * ", $(r["allocated_bytes"]) bytes allocated"
    isempty(get(r, "iterations", "")) || (title *= ", " * trajectorytext(r))
    flag = ""
    if refr !== nothing && refr["status"] == "ok" && trajectorydiffers(r, refr)
        flag = " <span class=\"flag\" title=\"trajectory differs: this column $(htmlescape(trajectorytext(r))); reference $(htmlescape(trajectorytext(refr)))\">⚑</span>"
    end
    println(io, "<td class=\"cell ok $cls\"", attrs, " title=\"", htmlescape(title), "\"><span class=\"t\">",
            formattime(parse(Float64, r["min_ns"])), "</span><br><span class=\"ratio\">", text, "</span>", flag, "</td>")
end

"""
    sitehtml(rowlist, columns) -> String

The page: rows grouped by feature in the order of the row list (the calibration row first), then rows the row list no
longer has; one column per stored column, in the order added, each cell showing its ratio to the previous column.
"""
problemanchor(id) = "problem-" * htmlescape(string(id))
hasproblem(rl, id) = any(p -> p.id === id, get(rl, :problems, ()))

# A row's settings cell: its kind, its problem (linked to the problem's description below the table) and its settings
function problemsettings(r, rl)
    id = r.settings.problem
    name = hasproblem(rl, id) ? "<a href=\"#$(problemanchor(id))\">$(htmlescape(string(id)))</a>" : htmlescape(string(id))
    return htmlescape(string(r.kind)) * ", problem " * name * ": " * htmlescape(settingstext(r.settings))
end

# The problems the rows use, described below the table
function problemsection(io::IO, rl)
    problems = get(rl, :problems, ())
    isempty(problems) && return
    println(io, "<h2 id=\"problems\">The problems</h2>")
    println(io, "<p class=\"intro\">Every row optimizes or linearizes one of these problems, at the size given, from the ",
            "fixed start given. The code is in <code>suite/problems/</code> of the repository. Sizes never change once a column ",
            "holds a row: a changed problem is a new row.</p>")
    println(io, "<table class=\"problems\"><thead><tr><th>Problem</th><th>Name</th><th>Size</th><th>Description</th><th>Source</th></tr></thead><tbody>")
    for p in problems
        println(io, "<tr id=\"", problemanchor(p.id), "\"><td class=\"pid\">", htmlescape(string(p.id)), "</td><td>",
                htmlescape(p.name), "</td><td>", htmlescape(p.size), "</td><td class=\"pdesc\">", htmlescape(p.description),
                "</td><td class=\"psrc\">", htmlescape(p.source), "</td></tr>")
    end
    println(io, "</tbody></table>")
end

function sitehtml(rl, columns::Vector{Column})
    io = IOBuffer()
    rows = rl.rows
    firstmachine = isempty(columns) ? nothing : machinekey(get(columns[1].meta, "machine", Dict()))
    mach = isempty(columns) ? "" : (m = columns[1].meta["machine"]; "$(m["cpu"]), $(m["physical_cores"]) cores, $(m["os"])")
    print(io, """
    <!DOCTYPE html>
    <html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
    <title>SOO_Regression</title>
    <style>
    body{font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",Helvetica,Arial,sans-serif;margin:1.5em;color:#1b1b1b;background:#fff;font-size:14px}
    h1{font-size:1.4em;margin:0 0 .3em}
    p.intro{max-width:60em;line-height:1.45}
    table{border-collapse:collapse;margin-top:1em}
    th,td{border:1px solid #d6d6d6;padding:.3em .5em;vertical-align:top;text-align:left}
    thead th{background:#f3f3f3;position:sticky;top:0}
    tr.group th{background:#e9eef5;text-align:left;font-size:1.05em}
    td.id{font-family:ui-monospace,Menlo,monospace;white-space:nowrap}
    td.desc{max-width:28em}
    td.settings,td.parent{font-size:.85em;color:#444;max-width:18em}
    td.cell{text-align:right;white-space:nowrap;font-variant-numeric:tabular-nums;min-width:7em}
    td.cell .ratio{font-size:.85em;color:#555}
    td.slower{background:#fbe3e1}
    td.faster{background:#e1f3e3}
    td.na{color:#888;text-align:center}
    td.failed{color:#a40000;font-weight:bold;text-align:center}
    .flag{color:#b26b00}
    tr.cal td{background:#fafafa;font-style:italic}
    th.col{min-width:9em}
    th.col .flavour{font-weight:normal;font-size:.85em;color:#444}
    th.col dl{font-weight:normal;font-size:.8em;margin:.4em 0 0}
    th.col dt{font-weight:bold}
    th.col dd{margin:0 0 .2em .5em}
    .local{color:#a40000}
    .warn{color:#a40000;font-weight:normal;font-size:.85em}
    .controls{margin:.5em 0}
    h2{font-size:1.15em;margin:1.8em 0 .4em}
    table.problems td.pid{font-family:ui-monospace,Menlo,monospace;white-space:nowrap}
    table.problems td.pdesc{max-width:50em;line-height:1.4}
    table.problems td.psrc{font-size:.85em;color:#444;max-width:22em}
    table.problems tr:target td{background:#fff6d6}
    td.settings a{color:inherit}
    </style></head><body>
    <h1>SOO_Regression: speed regression table</h1>
    <p class="intro">The speed of SecondOrderOptimization.jl and its sibling packages (BlockLinearSystems, DampedLinearSolve,
    FastNorm, NLLSModel, OptimizationVariableInterface, SIRBSDispatch), compared only against their own earlier checkouts.
    One row per test, one column per checkout. A cell is the <strong>minimum</strong> time of the row's samples, with its
    ratio to the reference column: ▲ slower, ▼ faster, coloured beyond $(round(Int, 100TIME_THRESHOLD)) %; ⚑ marks a run whose
    iteration count or final cost (beyond $(COST_THRESHOLD) relative) differs from the reference's. Hover over a cell for
    details; open a column's header for its packages and machine. <a href="#problems">The problems</a> are described below the table. Each row differs from its parent in the setting its
    description names. A row whose run is shorter than the clock resolves (under 10 µs) is timed in batches of runs, the
    hover says how many, and its time is per run.</p>
    <p class="intro">A column's header names its <strong>flavour</strong>: the current packages, or NLLSsolver 5.3.4, the
    last release of the single package before it was split into these packages. NLLSsolver 5.3.4 chooses its own linear
    system (a static, dense Cholesky or sparse LDLᵀ system) and has no Jacobian formulation, no elimination, no Float32
    and no optimizer without a model, so a row whose pinned settings it cannot match exactly is <strong>n/a</strong> in
    its column, with the reason on hover. It is never run with other settings.</p>
    <p class="intro"><strong>Times are comparable only between columns taken on one machine.</strong>
    The first column's machine: $(htmlescape(mach)). A column taken on another is marked.</p>
    <p class="controls" id="controls" hidden>Reference column: <select id="ref"><option value="prev" selected>the previous column</option>
    """)
    for (i, c) in enumerate(columns)
        println(io, "<option value=\"$i\">", htmlescape(label(c)), "</option>")
    end
    println(io, "</select></p>")
    println(io, "<table id=\"table\"><thead><tr><th>Row</th><th>Description</th><th>Parent</th><th>Settings</th>")
    for (i, c) in enumerate(columns)
        columnheader(io, c, i, firstmachine)
    end
    println(io, "</tr></thead><tbody>")
    ncols = 4 + length(columns)
    feature = nothing
    known = Set(r.id for r in rows)
    for r in rows
        if r.feature != feature
            feature = r.feature
            println(io, "<tr class=\"group\"><th colspan=\"$ncols\">", htmlescape(feature), r.kind === :cal ? " (not a test)" : "", "</th></tr>")
        end
        println(io, "<tr", r.kind === :cal ? " class=\"cal\"" : "", " data-id=\"", htmlescape(r.id), "\"><td class=\"id\">", htmlescape(r.id),
                "</td><td class=\"desc\">", htmlescape(r.description), "</td><td class=\"parent\">",
                r.parent === nothing ? "–" : htmlescape(r.parent) * "<br>differs in: " * htmlescape(join(r.differs, ", ")),
                "</td><td class=\"settings\">", r.kind === :cal ? "–" : problemsettings(r, rl), "</td>")
        for (i, c) in enumerate(columns)
            cell(io, c, i, r.id, i > 1 ? columns[i - 1] : nothing)
        end
        println(io, "</tr>")
    end
    retired = filter(id -> !(id in known), tablerowids(String[], columns))
    if !isempty(retired)
        println(io, "<tr class=\"group\"><th colspan=\"$ncols\">Rows no longer in the row list</th></tr>")
        for id in retired
            println(io, "<tr data-id=\"", htmlescape(id), "\"><td class=\"id\">", htmlescape(id), "</td><td class=\"desc\"></td><td class=\"parent\"></td><td class=\"settings\"></td>")
            for (i, c) in enumerate(columns)
                cell(io, c, i, id, i > 1 ? columns[i - 1] : nothing)
            end
            println(io, "</tr>")
        end
    end
    println(io, "</tbody></table>")
    problemsection(io, rl)
    print(io, """
    <script>
    (function(){
      var T=$(TIME_THRESHOLD), C=$(COST_THRESHOLD);
      document.getElementById('controls').hidden=false;
      function f(x){return x==null?null:parseFloat(x);}
      function traj(a,b){
        var ia=f(a.dataset.it), ib=f(b.dataset.it), ca=f(a.dataset.cost), cb=f(b.dataset.cost);
        if(ia!=null&&ib!=null&&ia!=ib) return true;
        if(ca!=null&&cb!=null&&Math.abs(ca-cb)>C*Math.max(Math.abs(ca),Math.abs(cb),1e-300)) return true;
        return false;
      }
      function desc(c){return c.dataset.it+' iterations, final cost '+c.dataset.cost;}
      function update(){
        var v=document.getElementById('ref').value;
        document.querySelectorAll('#table tbody tr[data-id]').forEach(function(tr){
          var cells=tr.querySelectorAll('td.cell');
          cells.forEach(function(td){
            if(td.dataset.status!=='ok') return;
            var i=parseInt(td.dataset.col), j=(v==='prev')?i-1:parseInt(v);
            var ref=tr.querySelector('td.cell[data-col="'+j+'"]');
            var r=td.querySelector('.ratio'), old=td.querySelector('.flag');
            if(old) old.remove();
            td.classList.remove('slower','faster','same');
            r.textContent='';
            if(!ref||j===i||ref.dataset.status!=='ok') return;
            var q=parseFloat(td.dataset.ns)/parseFloat(ref.dataset.ns);
            var cls=Math.abs(q-1)<=T?'same':(q>1?'slower':'faster');
            td.classList.add(cls);
            r.textContent='×'+q.toFixed(2)+(cls==='slower'?' ▲':cls==='faster'?' ▼':'');
            if(traj(td,ref)){
              var s=document.createElement('span'); s.className='flag'; s.textContent='⚑';
              s.title='trajectory differs: this column '+desc(td)+'; reference '+desc(ref);
              td.appendChild(document.createTextNode(' ')); td.appendChild(s);
            }
          });
        });
      }
      document.getElementById('ref').addEventListener('change',update);
    })();
    </script>
    </body></html>
    """)
    return String(take!(io))
end
