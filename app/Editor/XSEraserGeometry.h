// Eraser radius in page units, shared by erasing, its outline and Pencil hover.
// A positive one-screen-point radius keeps precision usable and sampling steps nonzero.
#pragma once

static inline double XSEraserRadius(double pageRadius, int precise, double pointsPerUnit) {
    return precise ? 1.0 / (pointsPerUnit > 0 ? pointsPerUnit : 1.0) : pageRadius;
}
