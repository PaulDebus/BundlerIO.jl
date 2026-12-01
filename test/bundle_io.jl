using FileIO
using Test
using BundlerIO
using ImageProjectiveGeometry
using ColorTypes

# An in-memory bundle covering everything the Bundler format stores: cameras,
# 3D points, views (projections + keypoint ids) and per-point colours.
function make_bundle(; n_cams::Int=2, n_points::Int=6, colors::Bool=true,
                     keypoints::Bool=true)
    cams = Camera[]
    for i in 1:n_cams
        θ = 0.1 * i
        R = [cos(θ) -sin(θ) 0.0
             sin(θ)  cos(θ) 0.0
             0.0     0.0    1.0]
        push!(cams, Camera(fx=100.0 + i, fy=100.0 + i,
                           k1=0.01 * i, k2=0.001 * i,
                           P=[i + 0.5, -2.0, 3.25],
                           Rc_w=R))
    end

    points = zeros(Float64, 3, n_points)
    for j in 1:n_points
        points[:, j] = [j + 0.5, 2j + 0.25, 3j + 0.125]
    end

    views = Dict{Tuple{Int,Int},Vector{Float64}}()
    kps = keypoints ? Dict{Tuple{Int,Int},Int}() : nothing
    for j in 1:n_points, i in 1:n_cams
        views[(i, j)] = [10.5i + j + 0.25, 20.5i + j + 0.75]
        kps === nothing || (kps[(i, j)] = 1000i + j)
    end

    cols = colors ? Color[RGB(j / 255, (2j) / 255, (3j) / 255)
                        for j in 1:n_points] : nothing

    return Bundle(cams, points, views, cols, kps)
end

# A small, hand-written Bundler file so the reader is tested independently of
# the writer.
const SAMPLE_OUT = """
# Bundle file v0.3
1 2
100.0 0.0 0.0
1.0 0.0 0.0
0.0 1.0 0.0
0.0 0.0 -1.0
0.0 0.0 0.0
1.0 2.0 3.0
255 0 0
1 0 42 10.0 11.0
4.0 5.0 6.0
0 128 255
1 0 43 20.0 21.0
"""

@testset "Bundler file I/O" begin
    @testset "read a Bundler file" begin
        mktempdir() do dir
            path = joinpath(dir, "bundle.out")
            write(path, SAMPLE_OUT)

            bundle = load(path)

            @test bundle isa Bundle
            @test length(bundle.cameras) == 1
            @test size(bundle.points) == (3, 2)
            @test bundle.points == [1.0 4.0; 2.0 5.0; 3.0 6.0]
            @test bundle.views == Dict((1, 1) => [10.0, 11.0],
                                       (1, 2) => [20.0, 21.0])
            @test bundle.keypoints == Dict((1, 1) => 42, (1, 2) => 43)

            @test bundle.colors[1] == RGB(1.0, 0.0, 0.0)
            @test bundle.colors[2] == RGB(0.0, 128 / 255, 1.0)

            cam = bundle.cameras[1]
            @test cam.fx == 100.0
            @test cam.fy == 100.0
            @test cam.k1 == 0.0
            @test cam.k2 == 0.0
            @test cam.P ≈ [0.0, 0.0, 0.0]
            @test cam.Rc_w ≈ [1.0 0.0 0.0; 0.0 1.0 0.0; 0.0 0.0 1.0]
        end
    end

    @testset "save and load round trip" begin
        expected = make_bundle(n_cams=2, n_points=6)
        original = make_bundle(n_cams=2, n_points=6)
        R_before = [copy(c.Rc_w) for c in original.cameras]
        P_before = [copy(c.P) for c in original.cameras]

        mktempdir() do dir
            path = joinpath(dir, "bundle.out")
            save(path, original)

            # Writing must not corrupt the bundle that is still in memory.
            for (c, R0, P0) in zip(original.cameras, R_before, P_before)
                @test c.Rc_w == R0
                @test c.P == P0
            end
            @test original.points == make_bundle(n_cams=2, n_points=6).points

            loaded = load(path)

            @test length(loaded.cameras) == length(expected.cameras)
            @test size(loaded.points) == size(expected.points)
            @test loaded.points ≈ expected.points
            @test keys(loaded.views) == keys(expected.views)
            @test loaded.keypoints == expected.keypoints

            for (got, want) in zip(loaded.cameras, expected.cameras)
                @test got.fx ≈ want.fx
                @test got.fy ≈ want.fy
                @test got.k1 ≈ want.k1
                @test got.k2 ≈ want.k2
                @test got.P ≈ want.P
                @test got.Rc_w ≈ want.Rc_w
            end

            @test all(loaded.views[k] ≈ expected.views[k] for k in keys(expected.views))

            for (got, want) in zip(loaded.colors, expected.colors)
                @test red(got)   ≈ red(want)
                @test green(got) ≈ green(want)
                @test blue(got)  ≈ blue(want)
            end
        end
    end

    @testset "optional colours and keypoints" begin
        bundle = make_bundle(n_cams=2, n_points=4, colors=false, keypoints=false)

        mktempdir() do dir
            path = joinpath(dir, "bundle.out")

            # Saving a bundle without optional data succeeds ...
            @test save(path, bundle) isa Nothing

            # ... and the reader can skip the parts it is not interested in.
            no_extras = load(path; colors=false, keypoints=false)
            @test no_extras isa Bundle
            @test no_extras.colors === nothing
            @test no_extras.keypoints === nothing
            @test size(no_extras.points) == size(bundle.points)
            @test keys(no_extras.views) == keys(bundle.views)
        end
    end
end
