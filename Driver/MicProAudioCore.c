// Mic Pro Powerpack — CoreAudio HAL Virtual Microphone Core
// MIT License. Inspired by Apple NullAudio (MIT) and CamMicLink (MIT).
// Real-time safe IO: zero locks, zero allocations, zero logging, lock-free 64-bit atomics.

#include "MicProAudioCore.h"
#include <limits.h>
#include <mach/mach_time.h>
#include <math.h>
#include <stdatomic.h>
#include <stdbool.h>
#include <stdlib.h>
#include <string.h>

_Static_assert(ATOMIC_LLONG_LOCK_FREE == 2, "Realtime storage requires lock-free 64-bit atomics");
_Static_assert(sizeof(float) == 4, "PCM must be IEEE-754 Float32");
_Static_assert((MP_RING_FRAMES & (MP_RING_FRAMES - 1)) == 0, "Ring size must be a power of two");

typedef struct {
    _Atomic uint64_t tag;
    _Atomic uint64_t pcm;
} MPFrame;

static MPFrame gFrames[MP_RING_FRAMES];
static _Atomic uint64_t gWriter = 0; // 0 = no active writer; otherwise (clientID + 1)
static _Atomic uint64_t gWriterLastActivity = 0;
static _Atomic int64_t gWriterNextSample = INT64_MIN;
static uint64_t gAnchor = 0;
static double gTicksPerFrame = 0.0;
static uint64_t gStaleWriterTicks = 0;

#ifdef MP_TEST
extern uint64_t MPTestHostTime(void);
#define MPNow MPTestHostTime
#else
#define MPNow mach_absolute_time
#endif

void MPInitialize(void) {
    // Anchored once during plug-in initialize so public input & hidden feeder share one continuous clock.
    mach_timebase_info_data_t tb;
    mach_timebase_info(&tb);
    gTicksPerFrame = 1e9 * (double)tb.denom / (double)tb.numer / MP_SAMPLE_RATE;
    gStaleWriterTicks = (uint64_t)(1.5 * gTicksPerFrame * MP_SAMPLE_RATE);
    gAnchor = MPNow();
    atomic_store(&gWriter, 0);
    atomic_store(&gWriterLastActivity, 0);
    atomic_store(&gWriterNextSample, INT64_MIN);
    for (uint32_t i = 0; i < MP_RING_FRAMES; ++i) {
        atomic_store(&gFrames[i].tag, UINT64_MAX);
        atomic_store(&gFrames[i].pcm, 0);
    }
}

int MPStartIO(uint32_t device, uint32_t client) {
    if (device == MP_INPUT_DEVICE) return 0;
    if (device != MP_WRITER_DEVICE) return -1;
    uint64_t desired = (uint64_t)client + 1;
    uint64_t now = MPNow();
    uint64_t expected = 0;
    if (atomic_compare_exchange_strong(&gWriter, &expected, desired)) {
        atomic_store_explicit(&gWriterLastActivity, now, memory_order_relaxed);
        atomic_store_explicit(&gWriterNextSample, INT64_MIN, memory_order_relaxed);
        return 0;
    }
    if (expected == desired) {
        atomic_store_explicit(&gWriterLastActivity, now, memory_order_relaxed);
        return 0;
    }
    // Safety net: if a previous writer exited uncleanly without StopIO/RemoveClient and has
    // produced zero audio for >1.5s, allow the new producer to reclaim the writer slot cleanly.
    uint64_t last = atomic_load_explicit(&gWriterLastActivity, memory_order_relaxed);
    if (gStaleWriterTicks > 0 && now >= last && (now - last) >= gStaleWriterTicks) {
        if (atomic_compare_exchange_strong(&gWriter, &expected, desired)) {
            atomic_store_explicit(&gWriterLastActivity, now, memory_order_relaxed);
            atomic_store_explicit(&gWriterNextSample, INT64_MIN, memory_order_relaxed);
            return 0;
        }
    }
    return -1;
}

void MPStopIO(uint32_t device, uint32_t client) {
    if (device != MP_WRITER_DEVICE) return;
    uint64_t expected = (uint64_t)client + 1;
    if (atomic_compare_exchange_strong(&gWriter, &expected, 0)) {
        atomic_store_explicit(&gWriterLastActivity, 0, memory_order_relaxed);
        atomic_store_explicit(&gWriterNextSample, INT64_MIN, memory_order_relaxed);
    }
}

void MPReleaseClient(uint32_t device, uint32_t client) {
    MPStopIO(device, client);
}

void MPGetZeroTimeStamp(double *sample, uint64_t *host, uint64_t *seed) {
    uint64_t now = MPNow();
    double elapsed = now >= gAnchor ? (double)(now - gAnchor) / gTicksPerFrame : 0.0;
    uint64_t periods = (uint64_t)(elapsed / MP_PERIOD_FRAMES);
    *sample = (double)(periods * MP_PERIOD_FRAMES);
    *host = gAnchor + (uint64_t)(*sample * gTicksPerFrame);
    *seed = 1;
}

static bool sampleIndex(double time, uint32_t frames, int64_t *start) {
    if (!isfinite(time) || time < -(double)MP_RING_FRAMES || time > 9e15) return false;
    // Round cleanly to nearest integer sample index: macOS 26 Tahoe Bluetooth-active IO cycles
    // (e.g. 192 frames against 512-frame ZTS period) can pass small sub-sample fractional timestamps.
    *start = (int64_t)llround(time);
    return frames <= MP_MAX_IO_FRAMES;
}

static _Atomic uint64_t gGuardWindow = 0;
static _Atomic uint32_t gGuardCount = 0;

static bool withinIOBudget(void) {
    double ticksPerSecond = gTicksPerFrame * MP_SAMPLE_RATE;
    uint64_t window = ticksPerSecond > 0.0 ? (uint64_t)((double)MPNow() / ticksPerSecond) : 0;
    uint64_t old = atomic_load_explicit(&gGuardWindow, memory_order_relaxed);
    if (old != window && atomic_compare_exchange_strong(&gGuardWindow, &old, window)) {
        atomic_store_explicit(&gGuardCount, 0, memory_order_relaxed);
    }
    return atomic_fetch_add_explicit(&gGuardCount, 1, memory_order_relaxed) < 50000;
}

void MPWrite(const float *src, uint32_t frames, double sampleTime, uint32_t client) {
    int64_t rounded = 0;
    if (!src || !frames || !sampleIndex(sampleTime, frames, &rounded) ||
        atomic_load(&gWriter) != (uint64_t)client + 1 || !withinIOBudget()) {
        return;
    }
    atomic_store_explicit(&gWriterLastActivity, MPNow(), memory_order_relaxed);

    // Keep consecutive writer blocks strictly contiguous when fractional mSampleTime rounding
    // jitters by +/-1..2 frames (e.g. macOS 26 Tahoe 192-frame Bluetooth IO cycles crossing .49 -> .51),
    // eliminating single-sample unwritten tag holes while still snapping on real timeline seeks.
    int64_t expected = atomic_load_explicit(&gWriterNextSample, memory_order_relaxed);
    int64_t first = rounded;
    if (expected != INT64_MIN && llabs(rounded - expected) <= 2) {
        first = expected;
    }
    atomic_store_explicit(&gWriterNextSample, first + (int64_t)frames, memory_order_relaxed);

    for (uint32_t i = 0; i < frames; ++i) {
        int64_t t = first + i;
        if (t < 0) continue;
        uint64_t bits = 0;
        memcpy(&bits, src + i * MP_CHANNELS, sizeof(bits));
        MPFrame *slot = &gFrames[(uint64_t)t & (MP_RING_FRAMES - 1)];
        atomic_store(&slot->tag, UINT64_MAX);
        atomic_store(&slot->pcm, bits);
        atomic_store(&slot->tag, (uint64_t)t);
    }
}

static inline bool readSlotAt(int64_t t, float outFrame[MP_CHANNELS]) {
    if (t < 0) return false;
    MPFrame *slot = &gFrames[(uint64_t)t & (MP_RING_FRAMES - 1)];
    uint64_t tag = atomic_load(&slot->tag);
    if (tag != (uint64_t)t) return false;
    uint64_t bits = atomic_load(&slot->pcm);
    if (atomic_load(&slot->tag) != tag) return false;
    memcpy(outFrame, &bits, sizeof(bits));
    return true;
}

void MPRead(float *dst, uint32_t frames, double sampleTime) {
    if (!dst) return;
    memset(dst, 0, (size_t)frames * MP_CHANNELS * sizeof(float));
    int64_t first = 0;
    if (!frames || !sampleIndex(sampleTime, frames, &first) || !withinIOBudget()) {
        return;
    }
    bool prevValid = false;
    float prevL = 0.0f, prevR = 0.0f;
    for (uint32_t i = 0; i < frames; ++i) {
        int64_t t = first + i;
        float frame[MP_CHANNELS];
        if (readSlotAt(t, frame)) {
            dst[i * MP_CHANNELS] = frame[0];
            dst[i * MP_CHANNELS + 1] = frame[1];
            prevL = frame[0];
            prevR = frame[1];
            prevValid = true;
            continue;
        }
        // Conceal isolated 1-sample tag miss bracketed by valid neighbors so a rare
        // writer/reader boundary race never injects a sharp 0.0f Dirac click into speech.
        if (prevValid) {
            float nextFrame[MP_CHANNELS];
            if (readSlotAt(t + 1, nextFrame)) {
                dst[i * MP_CHANNELS] = 0.5f * (prevL + nextFrame[0]);
                dst[i * MP_CHANNELS + 1] = 0.5f * (prevR + nextFrame[1]);
                prevL = dst[i * MP_CHANNELS];
                prevR = dst[i * MP_CHANNELS + 1];
                continue;
            }
        }
        prevValid = false;
        prevL = 0.0f;
        prevR = 0.0f;
    }
}
