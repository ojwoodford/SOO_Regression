using SOO_Regression, Test

@testset "SOO_Regression" begin
    include("checkout.jl")
    include("rows.jl")
    include("table.jl")
    include("equivalence.jl")
    include("timing.jl")
end
