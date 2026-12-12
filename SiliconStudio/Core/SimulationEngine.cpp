/*
 * SimulationEngine.cpp
 * Native C++ core: Manhattan router, ngspice/RC transient solver, STL exporter.
 * SiliconStudio (com.siliconstudio.mac)
 */
#include "SimulationEngine.hpp"
#include "SimulationEngineC.h"

#include <algorithm>
#include <array>
#include <cmath>
#include <map>
#include <tuple>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <unistd.h>
#include <fstream>
#include <string>
#include <vector>

namespace siliconstudio {
namespace {

inline double snapToGrid(double v, double grid) {
    return std::round(v / grid) * grid;
}

} // namespace

Polyline routePCBTrace(Point2D start, Point2D end, double gridMm) {
    Polyline result;
    if (gridMm <= 0.0) gridMm = 0.5;

    Point2D a{snapToGrid(start.x, gridMm), snapToGrid(start.y, gridMm)};
    Point2D b{snapToGrid(end.x, gridMm), snapToGrid(end.y, gridMm)};

    result.points.push_back(a);

    double dx = b.x - a.x;
    double dy = b.y - a.y;
    double manhattan = std::fabs(dx) + std::fabs(dy);

    // Degenerate cases: straight lines.
    if (std::fabs(dx) < 1e-9 || std::fabs(dy) < 1e-9 || manhattan < 1e-9) {
        // Direct orthogonal route; add midpoint if both axes differ slightly.
        if (std::fabs(dx) >= 1e-9 && std::fabs(dy) >= 1e-9) {
            result.points.push_back({b.x, a.y}); // L-bend
        }
        result.points.push_back(b);
        return result;
    }

    // 45-degree Manhattan: split the longer axis, insert a diagonal
    // chamfer where the route turns, then continue orthogonally.
    double sx = (dx > 0) ? 1.0 : -1.0;
    double sy = (dy > 0) ? 1.0 : -1.0;
    double ax = std::fabs(dx), ay = std::fabs(dy);

    if (ax >= ay) {
        // Horizontal-dominant: go horizontal, 45° diagonal to mid-Y, then vertical.
        double midX = a.x + sx * (ax - ay);          // point where diagonal starts
        double cornerX = a.x + sx * ax * 0.5;
        double cornerY = a.y + sy * ay * 0.5;
        double chamfer = std::min(gridMm * 2.0, ay * 0.25);

        result.points.push_back({cornerX - sx * chamfer, cornerY - sy * chamfer});
        result.points.push_back({cornerX + sx * chamfer, cornerY + sy * chamfer});
        result.points.push_back({b.x, cornerY + sy * chamfer});
        (void)midX;
    } else {
        // Vertical-dominant.
        double cornerX = a.x + sx * ax * 0.5;
        double cornerY = a.y + sy * ay * 0.5;
        double chamfer = std::min(gridMm * 2.0, ax * 0.25);

        result.points.push_back({cornerX - sx * chamfer, cornerY - sy * chamfer});
        result.points.push_back({cornerX + sx * chamfer, cornerY + sy * chamfer});
        result.points.push_back({cornerX + sx * chamfer, b.y});
    }

    // Deduplicate consecutive points.
    std::vector<Point2D> clean;
    for (const auto &p : result.points) {
        if (clean.empty() ||
            std::fabs(p.x - clean.back().x) > 1e-9 ||
            std::fabs(p.y - clean.back().y) > 1e-9) {
            clean.push_back(p);
        }
    }
    clean.push_back(b);
    if (clean.size() >= 2 &&
        (std::fabs(clean.back().x - b.x) > 1e-9 ||
         std::fabs(clean.back().y - b.y) > 1e-9)) {
        clean.push_back(b);
    }
    result.points = clean;
    return result;
}

std::vector<TransientSample> simulatePowerRail(double supplyVolts,
                                               double loadOhms,
                                               double decouplingCapUF,
                                               double simSeconds,
                                               int numPoints) {
    std::vector<TransientSample> out;
    if (numPoints < 2) numPoints = 2;
    if (simSeconds <= 0.0) simSeconds = 0.01;
    if (loadOhms <= 0.0) loadOhms = 100.0;
    double cF = std::max(0.0, decouplingCapUF) * 1e-6;

    out.reserve(numPoints);
    // Thevenin source: ideal supply behind a small source impedance Rs.
    // The rail cap charges through Rs; total source current = (Vs - v)/Rs,
    // which produces a decaying inrush spike settling to the load current.
    constexpr double kSourceResistanceOhm = 1.0;
    const double tau = kSourceResistanceOhm * cF; // s
    const double iLoadFinalMA = (supplyVolts / loadOhms) * 1000.0;
    for (int i = 0; i < numPoints; ++i) {
        double t = simSeconds * static_cast<double>(i) / (numPoints - 1);
        double v, iMA;
        if (cF <= 0.0 || tau <= 1e-12) {
            v = supplyVolts;
            iMA = iLoadFinalMA;
        } else {
            v = supplyVolts * (1.0 - std::exp(-t / tau));
            iMA = ((supplyVolts - v) / kSourceResistanceOhm) * 1000.0;
        }
        out.push_back({t, v, iMA});
    }
    return out;
}

std::vector<TransientSample> runNgspiceNetlist(const std::string &netlistPath,
                                               double supplyVolts,
                                               double loadOhms,
                                               double decouplingCapUF,
                                               double simSeconds,
                                               int numPoints) {
    // Attempt an ngspice batch run; fall back to the analytic RC solver.
    std::string rawPath = netlistPath + ".raw";
    std::string cmd = "ngspice -b \"" + netlistPath + "\" -o \"" + rawPath + "\" >/dev/null 2>&1";
    int rc = std::system(cmd.c_str());

    std::vector<TransientSample> out;
    if (rc == 0) {
        std::ifstream in(rawPath);
        if (in.good()) {
            // Parse ngspice rawfile: binary or ASCII. Try ASCII first.
            std::string line;
            std::vector<double> ts, vs, is;
            while (std::getline(in, line)) {
                // Rawfile data rows: "index time v(in) v1#branch" — four
                // whitespace-separated floats; everything else is skipped.
                double idx, t, v, cur, extra;
                if (std::sscanf(line.c_str(), "%lf %lf %lf %lf %lf",
                                &idx, &t, &v, &cur, &extra) >= 4 && t >= 0.0) {
                    ts.push_back(t); vs.push_back(v);
                    is.push_back(std::fabs(cur) * 1000.0);
                }
            }
            if (ts.size() >= 2) {
                // Resample onto a uniform [0, simSeconds] grid of numPoints
                // via linear interpolation — ngspice picks its own internal
                // step and may return fewer rows than requested.
                auto sample = [&](const std::vector<double> &ys, double t) {
                    if (t <= ts.front()) return ys.front();
                    if (t >= ts.back()) return ys.back();
                    auto it = std::upper_bound(ts.begin(), ts.end(), t);
                    size_t i = static_cast<size_t>(it - ts.begin());
                    if (i == 0) return ys[0];
                    double t0 = ts[i - 1], t1 = ts[i];
                    double f = (t1 > t0) ? (t - t0) / (t1 - t0) : 0.0;
                    return ys[i - 1] + (ys[i] - ys[i - 1]) * f;
                };
                for (int i = 0; i < numPoints; ++i) {
                    double t = simSeconds * static_cast<double>(i) / (numPoints - 1);
                    out.push_back({t, sample(vs, t), sample(is, t)});
                }
            }
        }
        std::remove(rawPath.c_str());
    }

    if (out.size() < 2) {
        out = simulatePowerRail(supplyVolts, loadOhms, decouplingCapUF,
                                simSeconds, numPoints);
    }
    return out;
}

// ---- STL mesh generation ---------------------------------------------
namespace {

struct Vec3 { double x, y, z; };
struct Tri { Vec3 a, b, c; };

Vec3 vsub(Vec3 a, Vec3 b) { return {a.x - b.x, a.y - b.y, a.z - b.z}; }
Vec3 vcross(Vec3 a, Vec3 b) {
    return {a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x};
}
double vdot(Vec3 a, Vec3 b) { return a.x * b.x + a.y * b.y + a.z * b.z; }
Vec3 vnewell(Vec3 a, Vec3 b, Vec3 c, Vec3 d) {
    Vec3 n{0, 0, 0};
    Vec3 p[4] = {a, b, c, d};
    for (int i = 0; i < 4; ++i) {
        Vec3 cur = p[i], nxt = p[(i + 1) % 4];
        n.x += (cur.y - nxt.y) * (cur.z + nxt.z);
        n.y += (cur.z - nxt.z) * (cur.x + nxt.x);
        n.z += (cur.x - nxt.x) * (cur.y + nxt.y);
    }
    return n;
}

// A quad with vertices already ordered so the Newell normal points along
// `outward`.
struct FQuad {
    Vec3 v[4];
    Vec3 outward;
};

void emitQuad(std::vector<FQuad> &qs, Vec3 a, Vec3 b, Vec3 c, Vec3 d,
              Vec3 outward) {
    if (vdot(vnewell(a, b, c, d), outward) < 0) std::swap(b, d);
    qs.push_back({{a, b, c, d}, outward});
}

void emitBox(std::vector<FQuad> &qs,
             double x0, double x1, double y0, double y1,
             double z0, double z1) {
    if (x1 - x0 < 1e-9 || y1 - y0 < 1e-9 || z1 - z0 < 1e-9) return;
    emitQuad(qs, {x0,y0,z1},{x1,y0,z1},{x1,y1,z1},{x0,y1,z1},{0,0,1});
    emitQuad(qs, {x0,y0,z0},{x0,y1,z0},{x1,y1,z0},{x1,y0,z0},{0,0,-1});
    emitQuad(qs, {x0,y0,z0},{x1,y0,z0},{x1,y0,z1},{x0,y0,z1},{0,-1,0});
    emitQuad(qs, {x1,y1,z0},{x0,y1,z0},{x0,y1,z1},{x1,y1,z1},{0,1,0});
    emitQuad(qs, {x0,y0,z0},{x0,y0,z1},{x0,y1,z1},{x0,y1,z0},{-1,0,0});
    emitQuad(qs, {x1,y0,z0},{x1,y1,z0},{x1,y1,z1},{x1,y0,z1},{1,0,0});
}

using VKey = std::tuple<long long, long long, long long>;
VKey vkey(const Vec3 &v) {
    return {llround(v.x * 1e6), llround(v.y * 1e6), llround(v.z * 1e6)};
}
using QKey = std::array<VKey, 4>;
QKey qkey(const FQuad &q) {
    QKey k{vkey(q.v[0]), vkey(q.v[1]), vkey(q.v[2]), vkey(q.v[3])};
    std::sort(k.begin(), k.end());
    return k;
}

} // namespace

bool exportEnclosureSTL(const std::string &path,
                        double widthMm, double heightMm, double depthMm,
                        double wallMm, double bezelMm,
                        double portWidthMm, double portHeightMm) {
    if (widthMm <= 0 || heightMm <= 0 || depthMm <= 0) return false;
    wallMm = std::max(0.4, wallMm);
    bezelMm = std::max(wallMm + 0.2, bezelMm);
    if (wallMm * 2 >= depthMm) wallMm = depthMm / 4.0;

    const double W = widthMm, H = heightMm, D = depthMm;
    const double t = wallMm;
    const double zTop = D - t;   // underside of top bezel plate

    const double hw = W / 2, hh = H / 2;
    const double xi = W / 2 - t;          // cavity half-extents
    const double yi = H / 2 - t;
    const double xo = W / 2 - bezelMm;    // screen opening half-extents
    const double yo = H / 2 - bezelMm;

    // USB-C port, kept strictly inside the bottom-slab/cavity region.
    double portW = std::min(std::max(1.0, portWidthMm), (2 * xi) * 0.8);
    double portH = std::min(std::max(0.5, portHeightMm), (2 * yi) * 0.8);
    const double px0 = -portW / 2, px1 = portW / 2;
    const double py0 = -(yi) + 0.6, py1 = py0 + portH;

    // Plan-view grid lines: every feature boundary.
    std::vector<double> xs = {-hw, -xi, -xo, px0, px1, xo, xi, hw};
    std::vector<double> ys = {-hh, -yi, -yo, py0, py1, yo, yi, hh};
    std::sort(xs.begin(), xs.end());
    std::sort(ys.begin(), ys.end());
    xs.erase(std::unique(xs.begin(), xs.end(),
                         [](double a, double b) { return std::fabs(a - b) < 1e-9; }), xs.end());
    ys.erase(std::unique(ys.begin(), ys.end(),
                         [](double a, double b) { return std::fabs(a - b) < 1e-9; }), ys.end());

    auto inside = [](double c, double lo, double hi) { return c > lo + 1e-9 && c < hi - 1e-9; };

    std::vector<FQuad> quads;
    for (size_t j = 0; j + 1 < ys.size(); ++j) {
        for (size_t i = 0; i + 1 < xs.size(); ++i) {
            double cx = (xs[i] + xs[i + 1]) / 2;
            double cy = (ys[j] + ys[j + 1]) / 2;
            double x0 = xs[i], x1 = xs[i + 1], y0 = ys[j], y1 = ys[j + 1];

            bool inInner = inside(cx, -xi, xi) && inside(cy, -yi, yi);
            bool inOpen  = inside(cx, -xo, xo) && inside(cy, -yo, yo);
            bool inPort  = inside(cx, px0, px1) && inside(cy, py0, py1);

            // Solid z-slabs for this plan cell, aligned to the canonical
            // boundaries {0, t, zTop, D} so adjacent cells always share
            // exactly matching faces (internal faces are cancelled below).
            bool slab[3];
            if (!inInner) {
                slab[0] = slab[1] = slab[2] = true;      // wall band: full height
            } else if (inOpen) {
                slab[0] = !inPort; slab[1] = false; slab[2] = false; // slab or hollow
            } else if (inPort) {
                slab[0] = false; slab[1] = false; slab[2] = true;    // top plate only
            } else {
                slab[0] = true; slab[1] = false; slab[2] = true;     // slab + top plate
            }
            const double zBounds[4] = {0.0, t, zTop, D};
            for (int k = 0; k < 3; ++k) {
                if (slab[k]) emitBox(quads, x0, x1, y0, y1, zBounds[k], zBounds[k + 1]);
            }
        }
    }

    // Cancel coincident internal faces: pairs of quads with identical
    // corner sets and opposing normals are inside the solid.
    std::map<QKey, std::vector<int>> groups;
    for (size_t i = 0; i < quads.size(); ++i) groups[qkey(quads[i])].push_back(i);
    std::vector<char> removed(quads.size(), 0);
    for (auto &kv : groups) {
        auto &idxs = kv.second;
        if (idxs.size() == 2) {
            Vec3 n0 = vnewell(quads[idxs[0]].v[0], quads[idxs[0]].v[1],
                              quads[idxs[0]].v[2], quads[idxs[0]].v[3]);
            Vec3 n1 = vnewell(quads[idxs[1]].v[0], quads[idxs[1]].v[1],
                              quads[idxs[1]].v[2], quads[idxs[1]].v[3]);
            if (vdot(n0, n1) < 0) {
                removed[idxs[0]] = removed[idxs[1]] = 1;
            }
        }
    }

    // Triangulate surviving quads.
    std::vector<Tri> tris;
    tris.reserve(quads.size() * 2);
    for (size_t i = 0; i < quads.size(); ++i) {
        if (removed[i]) continue;
        const FQuad &q = quads[i];
        Vec3 n = vnewell(q.v[0], q.v[1], q.v[2], q.v[3]);
        tris.push_back({q.v[0], q.v[1], q.v[2]});
        tris.push_back({q.v[0], q.v[2], q.v[3]});
        (void)n;
    }

    // Write binary STL with 80-byte header stamp.
    std::ofstream out(path, std::ios::binary | std::ios::trunc);
    if (!out) return false;
    char header[80];
    std::memset(header, 0, sizeof(header));
    std::strncpy(header, "SiliconStudio (com.siliconstudio.mac)", 79);
    out.write(header, 80);
    uint32_t count = static_cast<uint32_t>(tris.size());
    out.write(reinterpret_cast<const char *>(&count), 4);

    auto writeVec = [&](const Vec3 &v) {
        float f[3] = {static_cast<float>(v.x), static_cast<float>(v.y), static_cast<float>(v.z)};
        out.write(reinterpret_cast<const char *>(f), sizeof(f));
    };
    for (const Tri &t : tris) {
        Vec3 u = vsub(t.b, t.a), v = vsub(t.c, t.a);
        Vec3 n = vcross(u, v);
        double len = std::sqrt(vdot(n, n));
        if (len > 1e-12) { n.x /= len; n.y /= len; n.z /= len; }
        writeVec(n);
        writeVec(t.a); writeVec(t.b); writeVec(t.c);
        uint16_t attr = 0;
        out.write(reinterpret_cast<const char *>(&attr), 2);
    }
    return out.good();
}

} // namespace siliconstudio

// ---- extern "C" entry points -------------------------------------------

int ss_route_trace(double startX, double startY,
                   double endX, double endY,
                   double gridMm, int maxPoints,
                   double *xs, double *ys) {
    if (!xs || !ys || maxPoints < 2) return 0;
    auto pl = siliconstudio::routePCBTrace({startX, startY}, {endX, endY}, gridMm);
    int n = std::min<int>(static_cast<int>(pl.points.size()), maxPoints);
    for (int i = 0; i < n; ++i) {
        xs[i] = pl.points[i].x;
        ys[i] = pl.points[i].y;
    }
    return n;
}

int ss_run_transient(double supplyVolts, double loadOhms,
                     double decouplingCapUF, double simSeconds,
                     int numPoints, int maxPoints,
                     double *timesSec, double *volts, double *ma) {
    if (!timesSec || !volts || !ma || numPoints < 2 || maxPoints < numPoints) return -1;
    numPoints = std::min(numPoints, maxPoints);
    // Build a transient netlist and try ngspice, else analytic fallback.
    char netlist[] = "/tmp/ss_rail_XXXXXX.cir";
    int fd = mkstemp(netlist);
    if (fd >= 0) {
        FILE *f = fdopen(fd, "w");
        if (f) {
            fprintf(f, "* SiliconStudio (com.siliconstudio.mac) power-rail transient\n");
            fprintf(f, "V1 RAW 0 DC %g\n", supplyVolts);
            fprintf(f, "RS RAW IN 1\n");           // 1 ohm source impedance -> inrush
            fprintf(f, "R1 IN 0 %g\n", loadOhms);
            fprintf(f, "C1 IN 0 %gU\n", decouplingCapUF);
            double tstep = simSeconds / numPoints;
            fprintf(f, ".tran %.6g %.6g 0 %.6g uic\n", tstep, simSeconds, tstep);
            fprintf(f, ".print tran v(in) i(v1)\n");
            fprintf(f, ".end\n");
            fclose(f);
            auto samples = siliconstudio::runNgspiceNetlist(
                netlist, supplyVolts, loadOhms, decouplingCapUF, simSeconds, numPoints);
            std::remove(netlist);
            if (!samples.empty()) {
                int n = std::min<int>(static_cast<int>(samples.size()), numPoints);
                for (int i = 0; i < n; ++i) {
                    timesSec[i] = samples[i].timeSec;
                    volts[i] = samples[i].railVolts;
                    ma[i] = samples[i].currentMA;
                }
                return 0;
            }
            std::remove(netlist);
        } else {
            close(fd);
        }
    }
    auto samples = siliconstudio::simulatePowerRail(supplyVolts, loadOhms,
                                                    decouplingCapUF, simSeconds, numPoints);
    for (size_t i = 0; i < samples.size(); ++i) {
        timesSec[i] = samples[i].timeSec;
        volts[i] = samples[i].railVolts;
        ma[i] = samples[i].currentMA;
    }
    return 0;
}

int ss_export_enclosure_stl(const char *path,
                            double widthMm, double heightMm, double depthMm,
                            double wallMm, double bezelMm,
                            double portWidthMm, double portHeightMm) {
    if (!path) return -1;
    return siliconstudio::exportEnclosureSTL(path, widthMm, heightMm, depthMm,
                                             wallMm, bezelMm,
                                             portWidthMm, portHeightMm) ? 0 : -1;
}
