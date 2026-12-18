// Offline ASan/UBSan regression tests for MicProAudioCore (ring buffer, atomics, clock)

#include "../MicProAudioCore.h"
#include <assert.h>
#include <math.h>
#include <stdio.h>
#include <string.h>
#include <mach/mach_time.h>

static uint64_t gFakeHostTime = 1000000000ULL;
uint64_t MPTestHostTime(void) { return gFakeHostTime; }

static uint64_t secondsToTicks(double sec) {
    mach_timebase_info_data_t tb;
    mach_timebase_info(&tb);
    return (uint64_t)(sec * 1e9 * (double)tb.denom / (double)tb.numer);
}

int main(void) {
    MPInitialize();

    // 1. Sole writer enforcement
    assert(MPStartIO(MP_INPUT_DEVICE, 10) == 0);
    assert(MPStartIO(MP_INPUT_DEVICE, 11) == 0);
    assert(MPStartIO(MP_WRITER_DEVICE, 100) == 0);
    assert(MPStartIO(MP_WRITER_DEVICE, 100) == 0); // idempotent same client
    assert(MPStartIO(MP_WRITER_DEVICE, 101) != 0); // second writer rejected

    // 2. Unwritten timestamps read as exact digital silence
    float out[512 * MP_CHANNELS];
    for (int i = 0; i < 512 * (int)MP_CHANNELS; ++i) out[i] = 0.77f;
    MPRead(out, 512, 1000.0);
    for (int i = 0; i < 512 * (int)MP_CHANNELS; ++i) assert(out[i] == 0.0f);

    // 3. Timestamp-addressed write + two independent concurrent readers
    float src[512 * MP_CHANNELS];
    for (int i = 0; i < 512; ++i) {
        float s = sinf(2.0f * (float)M_PI * 440.0f * (float)i / (float)MP_SAMPLE_RATE);
        src[i * 2] = s;
        src[i * 2 + 1] = s * 0.5f;
    }
    MPWrite(src, 512, 4096.0, 100);

    // Unauthorized client write must be ignored
    float poison[512 * MP_CHANNELS];
    for (int i = 0; i < 512 * (int)MP_CHANNELS; ++i) poison[i] = -0.99f;
    MPWrite(poison, 512, 4096.0, 101);

    // Reader A reads 256-frame blocks; Reader B reads 512-frame block at same timestamps
    float readA1[256 * MP_CHANNELS], readA2[256 * MP_CHANNELS], readB[512 * MP_CHANNELS];
    MPRead(readA1, 256, 4096.0);
    MPRead(readA2, 256, 4096.0 + 256.0);
    MPRead(readB, 512, 4096.0);
    assert(memcmp(readA1, src, sizeof(readA1)) == 0);
    assert(memcmp(readA2, src + 256 * MP_CHANNELS, sizeof(readA2)) == 0);
    assert(memcmp(readB, src, sizeof(readB)) == 0);

    // 4. Invalid / NaN / negative timestamps never crash and yield silence
    MPRead(out, 128, NAN);
    for (int i = 0; i < 128 * (int)MP_CHANNELS; ++i) assert(out[i] == 0.0f);
    MPRead(out, 128, -64.0);
    for (int i = 0; i < 128 * (int)MP_CHANNELS; ++i) assert(out[i] == 0.0f);

    // 5. Stop writer -> new writer accepted; future timestamps read silence
    MPStopIO(MP_WRITER_DEVICE, 100);
    assert(MPStartIO(MP_WRITER_DEVICE, 101) == 0);
    MPRead(out, 256, 4096.0 + 1024.0);
    for (int i = 0; i < 256 * (int)MP_CHANNELS; ++i) assert(out[i] == 0.0f);

    // 6. Fractional sub-sample timestamps (e.g. 192-frame cycles) round cleanly with 100% continuity
    float fracRead[512 * MP_CHANNELS];
    MPWrite(src, 512, 8192.24, 101);
    MPRead(fracRead, 512, 8191.82);
    assert(memcmp(fracRead, src, sizeof(fracRead)) == 0);

    // 7. RemoveClient releases writer lock cleanly + stale writer auto-takeover after >1.5s idle
    MPReleaseClient(MP_WRITER_DEVICE, 101);
    assert(MPStartIO(MP_WRITER_DEVICE, 200) == 0);
    assert(MPStartIO(MP_WRITER_DEVICE, 201) != 0); // immediately busy
    gFakeHostTime += secondsToTicks(2.0);
    assert(MPStartIO(MP_WRITER_DEVICE, 201) == 0); // stale writer reclaimed cleanly!
    MPStopIO(MP_WRITER_DEVICE, 201);

    // 8. Clock continuity across 10-minute idle gap
    double s0 = 0, s1 = 0;
    uint64_t h0 = 0, h1 = 0, seed0 = 0, seed1 = 0;
    MPGetZeroTimeStamp(&s0, &h0, &seed0);
    gFakeHostTime += secondsToTicks(600.0);
    MPGetZeroTimeStamp(&s1, &h1, &seed1);
    assert(seed0 == 1 && seed1 == 1);
    double expectedSamples = 600.0 * MP_SAMPLE_RATE;
    assert(fabs((s1 - s0) - expectedSamples) <= (double)MP_PERIOD_FRAMES);

    // 9. Contiguous 192-frame Bluetooth cycles with .49 -> .51 fractional mSampleTime jitter
    //    must produce ZERO single-sample unwritten tag holes across 1,000 cycles (192,000 frames).
    assert(MPStartIO(MP_WRITER_DEVICE, 300) == 0);
    float block192[192 * MP_CHANNELS];
    float read192[192 * MP_CHANNELS];
    const double baseTime = 200000.0;
    for (int cycle = 0; cycle < 1000; ++cycle) {
        double nominal = baseTime + (double)(cycle * 192);
        // Alternate -0.49 / +0.51 fractional jitter that previously caused llround to skip 1 integer tag!
        double jittered = (cycle % 2 == 0) ? (nominal + 0.49) : (nominal + 0.51);
        for (int i = 0; i < 192; ++i) {
            float v = 0.5f + 0.25f * sinf(2.0f * (float)M_PI * 440.0f * (float)(cycle * 192 + i) / (float)MP_SAMPLE_RATE);
            block192[i * 2] = v;
            block192[i * 2 + 1] = v;
        }
        MPWrite(block192, 192, jittered, 300);
        MPRead(read192, 192, nominal);
        for (int i = 0; i < 192; ++i) {
            assert(read192[i * 2] > 0.20f); // zero 0.0f impulse holes!
            assert(fabsf(read192[i * 2] - block192[i * 2]) < 1e-6f);
        }
    }

    // 10. Real timeline jump (>2 frames) snaps cleanly; isolated 1-sample hole inside speech is smoothed, not 0.0f.
    float jumpSrc[64 * MP_CHANNELS];
    float jumpDst[64 * MP_CHANNELS];
    for (int i = 0; i < 64; ++i) {
        jumpSrc[i * 2] = 0.6f;
        jumpSrc[i * 2 + 1] = 0.6f;
    }
    MPWrite(jumpSrc, 64, 900000.0, 300); // large seek > 2 frames
    MPRead(jumpDst, 64, 900000.0);
    for (int i = 0; i < 64; ++i) assert(fabsf(jumpDst[i * 2] - 0.6f) < 1e-6f);

    // Deliberately leave 1 unwritten sample (950016) between two written segments and verify bracketed smoothing.
    MPWrite(jumpSrc, 16, 950000.0, 300);
    MPStopIO(MP_WRITER_DEVICE, 300);
    assert(MPStartIO(MP_WRITER_DEVICE, 301) == 0);
    MPWrite(jumpSrc, 16, 950017.0, 301);
    float bridge[33 * MP_CHANNELS];
    MPRead(bridge, 33, 950000.0);
    assert(fabsf(bridge[15 * 2] - 0.6f) < 1e-5f);
    assert(fabsf(bridge[16 * 2] - 0.6f) < 1e-5f); // bracketed 1-sample miss smoothed to 0.6 instead of 0.0f spike!
    assert(fabsf(bridge[17 * 2] - 0.6f) < 1e-5f);
    MPStopIO(MP_WRITER_DEVICE, 301);

    printf("PASS: MicProAudioCore offline tests (ASan/UBSan) — all 10 suites green.\n");
    return 0;
}
