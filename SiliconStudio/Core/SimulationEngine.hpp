/*
 * SimulationEngine.hpp
 * C++ API surface for the SiliconStudio native simulation core.
 * SiliconStudio (com.siliconstudio.mac)
 */
#ifndef SILICON_STUDIO_SIMULATION_ENGINE_HPP
#define SILICON_STUDIO_SIMULATION_ENGINE_HPP

#include <string>
#include <vector>

namespace siliconstudio {

struct Point2D {
    double x;
    double y;
};

struct Polyline {
    std::vector<Point2D> points;
};

/* 45-degree Manhattan auto-router. Endpoints are snapped to the grid and
 * the route is emitted as an orthogonal L with 45-degree chamfered corners. */
Polyline routePCBTrace(Point2D start, Point2D end, double gridMm = 0.5);

/* Transient RC rail model. */
struct TransientSample {
    double timeSec;
    double railVolts;
    double currentMA;
};

std::vector<TransientSample> simulatePowerRail(double supplyVolts,
                                               double loadOhms,
                                               double decouplingCapUF,
                                               double simSeconds,
                                               int numPoints);

/* Runs an ngspice transient netlist if the ngspice binary is present;
 * falls back to simulatePowerRail otherwise. */
std::vector<TransientSample> runNgspiceNetlist(const std::string &netlistPath,
                                               double supplyVolts,
                                               double loadOhms,
                                               double decouplingCapUF,
                                               double simSeconds,
                                               int numPoints);

/* Watertight binary STL enclosure mesh (millimeters). */
bool exportEnclosureSTL(const std::string &path,
                        double widthMm, double heightMm, double depthMm,
                        double wallMm, double bezelMm,
                        double portWidthMm, double portHeightMm);

} // namespace siliconstudio

#endif /* SILICON_STUDIO_SIMULATION_ENGINE_HPP */
