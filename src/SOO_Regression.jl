"""
    SOO_Regression

A speed-regression table for SecondOrderOptimization and its sibling packages: one row per test, one column per
checkout of the packages. The harness never loads those packages; the measurement processes do, each in the column's
own environment.
"""
module SOO_Regression

using Dates: Dates, now, format
using Pkg: Pkg
using Printf: @sprintf
using TOML: TOML

export addcolumn

include("checkout.jl")
include("table.jl")
include("site.jl")
include("run.jl")

end
