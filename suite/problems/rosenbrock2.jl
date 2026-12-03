# S: Rosenbrock in two variables, through SecondOrderOptimization alone: a `HessianObjective` with an in-place `fdf!`
# and a static start point. Written for this suite (no source); the standard start (−1.2, 1) and the exact Hessian.

rosenbrock2_cost(x) = (1 - x[1])^2 + 100 * (x[2] - x[1]^2)^2

# The in-place linearization: writes the gradient and the Hessian, returns the cost
function rosenbrock2_fdf!(g, H, x)
    a, b = x[1], x[2]
    d = b - a^2
    g[1] = -2 * (1 - a) - 400 * a * d
    g[2] = 200 * d
    H[1, 1] = 2 - 400 * d + 800 * a^2
    H[2, 1] = -400 * a
    H[1, 2] = -400 * a
    H[2, 2] = 200.0
    return (1 - a)^2 + 100 * d^2
end

build_rosenbrock2() = (; x0 = SVector(-1.2, 1.0), obj = HessianObjective(rosenbrock2_cost, rosenbrock2_fdf!))
