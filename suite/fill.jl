# The fill rows' adapter: one linearization of a model's linear system at its start, with no solve, called the same way
# on every checkout through the user-level API: `fdf!(g, H, x0)` from `optimvars` (Hessian formulation) or
# `resjac!(r, J, x0)` from `optimvars_nls` (Jacobian formulation), built with the row's reduction, storage, precision,
# numthreads and unfixed variables. The buffers are made here, once, outside the timed region:
#   - Hessian: `g` of the system's size; `H` the prototype `optimvars` returns (copied), or for a dense system (prototype
#     `nothing`) a dense matrix of the row's precision. For one static variable, `g` is an MVector and `H` the MMatrix
#     prototype: the static system's own types.
#   - Jacobian: `J` the prototype itself (built for this row; an eliminated Jacobian refuses a copy of another identity)
#     and `r` of its rows; under elimination `resjac!` writes into `J`'s own tables and leaves `r` alone, so `r` is empty.
# On the checkouts that hand a static model's linearization to the optimizer as values (main and value-passing, through
# ValueLinearization over an internal fold), the fill rows still time `fdf!`: the value form is reachable only through
# internal names and ValueLinearization, which the suite does not use (see the Status of the specification).

function makefill(model, s)
    kw = (; storage=s.storage, reduction=s.reduction, precision=s.precision, numthreads=static(s.numthreads), unfixed=unfixedarg(s))
    if s.formulation === :hessian
        _, fdf!, x0, H = optimvars(model; kw...)
        n = Int(dynamic(nvars(x0)))
        if x0 isa StaticVector
            g = zero(MVector{n, Float64})
            Hb = H === nothing ? zero(MMatrix{n, n, s.precision}) : deepcopy(H)
        else
            g = zeros(n)
            Hb = H === nothing ? zeros(s.precision, n, n) : deepcopy(H)
        end
        return () -> fdf!(g, Hb, x0)
    else
        _, _, resjac!, x0, J = optimvars_nls(model; kw...)
        Jb = J
        r = s.reduction === :eliminate ? Float64[] : zeros(size(Jb, 1))
        return () -> resjac!(r, Jb, x0)
    end
end
