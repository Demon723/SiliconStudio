/*
 * SimulationEngineC.h
 * Pure-C ABI surface of the SiliconStudio native simulation core.
 * Consumed by Swift through SiliconStudio-Bridging-Header.h.
 * SiliconStudio (com.siliconstudio.mac)
 */
#ifndef SILICON_STUDIO_SIMULATION_ENGINE_C_H
#define SILICON_STUDIO_SIMULATION_ENGINE_C_H

#ifdef __cplusplus
extern "C" {
#endif

/*
 * Manhattan (45-degree) PCB trace router.
 * Snaps endpoints to a grid, then emits an L-shaped orthogonal route
 * (horizontal then vertical) quantized to 45-degree multiples of the grid.
 *
 * Returns the number of points written (>=2 on success, 0 on failure).
 * xs/ys must point to buffers of at least maxPoints doubles.
 */
int ss_route_trace(double startX, double startY,
                   double endX,   double endY,
                   double gridMm, int maxPoints,
                   double *xs, double *ys);

/*
 * Transient power-rail simulation.
 * Attempts an ngspice subprocess (.cir netlist, transient analysis).
 * Falls back to an analytic first-order RC solver when ngspice is
 * unavailable or fails.
 *
 * Fills timesSec/volts/ma arrays of length numPoints (<= maxPoints).
 * Returns 0 on success, non-zero on failure.
 */
int ss_run_transient(double supplyVolts, double loadOhms,
                     double decouplingCapUF, double simSeconds,
                     int numPoints, int maxPoints,
                     double *timesSec, double *volts, double *ma);

/*
 * Writes a watertight binary STL of the parametric mobile enclosure
 * (hollow shell, screen bezel lip, USB-C bottom cutout).
 * Dimensions in millimeters. Returns 0 on success.
 */
int ss_export_enclosure_stl(const char *path,
                            double widthMm, double heightMm, double depthMm,
                            double wallMm, double bezelMm,
                            double portWidthMm, double portHeightMm);

#ifdef __cplusplus
}
#endif

#endif /* SILICON_STUDIO_SIMULATION_ENGINE_C_H */
