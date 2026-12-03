// The Leica styles' own auto white balance (M9, M240) of a master capture, from the windows its ProProc pass (libOPAlgoCamHybridRaw)
// samples, and of the preview from the preview sampler's window means.
//
// The cameras' AWB runs once per exposure on the raw statistics: the M9's sparse lattice (19 x 29 windows and the B windows one column
// left), the M240's 30 x 30 window grid. Here it runs once per master capture on the frame's raw: ProProc's source is the demosaiced
// camera RGB before white balance, with the frame's AWB gains, ISP gain and CCM as kernel arguments. Before the frame's first tile a
// kernel averages the camera's windows of the source, normalised to the sensor clip, exactly where ProProc samples it. The CPU then puts
// The pass is recorded with the CCM and AWB gains ProProc applies (what makes the frame's LMT input) and its ISP gain. The frame's
// BasicTone pass finds it by its metadata CCM (within one step of the ISP's CCM grid: the metadata can carry another frame of the
// burst) and, with the frame's lens, CCT and metered exposure, puts the windows at the master engine's exposure (the frame's 18 % grey
// at 0.18, through the same front stage), meters BV from the frame's aperture / shutter / ISO and runs the firmware AWB once on the
// windows bridged under the scene light, the frame's own white (leica_wb.cpp). Its plane point (awb_x, awb_y; leica_frame.h) and the pass's CCM and gains (Key::cameraGain) go into the
// key of the LMT it bakes: the Leica styles render that same sensor RGB.
#pragma once

#include <array>
#include <array>
#include <cstddef>
#include <string>

#include "capture_dump.h"
#include "master_core.h"

// The camera whose firmware AWB the look asks for (wb = 2): 0 none, 1 M9, 2 M240.
int leicaAwbModel(const std::string &look, const mastercolor::Params &params);
// Preview window count of a model (RGB triples): M9 551 R/G windows then 551 B windows, M240 900 windows.
size_t leicaAwbPreviewWindows(int model);

// From the ProProc hook, for every capture tile of the stock kernel (43 arguments); runs once per frame, before its first tile.
void leicaCaptureProProc(void *engine, const CaptureKernelArgs &args, const size_t *offset, const size_t *global);
// What a master capture's main image takes from its ProProc pass: the CCM and AWB gains (R, G, B; G = 1) that made its LMT input and,
// when the look asks for the firmware AWB, the plane point.
struct LeicaFrame {
    std::array<float, 9> ccm{};
    std::array<float, 3> gain{};
    bool hasPoint = false;
    int x = 0, y = 0;
};
// The ProProc pass of the frame of `frameKey` (its metadata CCM, lens, CCT, luxBlend, look and settings) and ev100, the firmware AWB
// solved when the look asks for it (an error is logged when it cannot be). False when no pass is recorded for the frame.
bool leicaCaptureFrame(const mastercolor::Key &frameKey, double ev100, double rawBaseEv, LeicaFrame &out);
// Preview AWB of the key's look from GPU-sampled LMT-input codes in [0, 1] (leicaAwbPreviewWindows triples).
bool leicaPreviewAwb(const mastercolor::Key &key, const float *samples, size_t count, double ev100, double rawBaseEv, int &outX, int &outY);
