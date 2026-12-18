// Live CoreAudio HAL topology & 440 Hz loopback probe for MicProHiFiAudio.driver

#include <CoreAudio/AudioServerPlugIn.h>
#include <CoreAudio/CoreAudio.h>
#include <CoreFoundation/CoreFoundation.h>
#include <math.h>
#include <stdatomic.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

#define INPUT_UID  "com.yigitkonur.mic-pro-powerpack.hifi-mic.v1"
#define WRITER_UID "com.yigitkonur.mic-pro-powerpack.hifi-feeder.v1"

static AudioDeviceID deviceByUID(const char *uidStr) {
    CFStringRef uid = CFStringCreateWithCString(NULL, uidStr, kCFStringEncodingUTF8);
    AudioObjectPropertyAddress addr = {
        kAudioHardwarePropertyTranslateUIDToDevice,
        kAudioObjectPropertyScopeGlobal,
        kAudioObjectPropertyElementMain
    };
    AudioDeviceID dev = kAudioObjectUnknown;
    UInt32 size = sizeof(dev);
    OSStatus st = AudioObjectGetPropertyData(kAudioObjectSystemObject, &addr, sizeof(uid), &uid, &size, &dev);
    CFRelease(uid);
    return (st == noErr) ? dev : kAudioObjectUnknown;
}

static UInt32 readUInt32(AudioObjectID obj, AudioObjectPropertySelector sel, AudioObjectPropertyScope scope, bool *ok) {
    AudioObjectPropertyAddress addr = { sel, scope, kAudioObjectPropertyElementMain };
    UInt32 v = 0, size = sizeof(v);
    OSStatus st = AudioObjectGetPropertyData(obj, &addr, 0, NULL, &size, &v);
    if (ok) *ok = (st == noErr);
    return v;
}

static UInt32 streamCount(AudioDeviceID dev, AudioObjectPropertyScope scope) {
    AudioObjectPropertyAddress addr = { kAudioDevicePropertyStreams, scope, kAudioObjectPropertyElementMain };
    UInt32 size = 0;
    if (AudioObjectGetPropertyDataSize(dev, &addr, 0, NULL, &size) != noErr) return 0;
    return size / sizeof(AudioObjectID);
}

static double sampleRate(AudioDeviceID dev) {
    AudioObjectPropertyAddress addr = { kAudioDevicePropertyNominalSampleRate, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain };
    Float64 sr = 0;
    UInt32 size = sizeof(sr);
    AudioObjectGetPropertyData(dev, &addr, 0, NULL, &size, &sr);
    return sr;
}

static int cmdInspect(void) {
    AudioDeviceID mic = deviceByUID(INPUT_UID);
    AudioDeviceID feeder = deviceByUID(WRITER_UID);
    if (mic == kAudioObjectUnknown || feeder == kAudioObjectUnknown) {
        fprintf(stderr, "FAIL: Driver devices not loaded (mic=%u, feeder=%u)\n", mic, feeder);
        return 1;
    }
    bool ok = false;
    UInt32 micHidden = readUInt32(mic, kAudioDevicePropertyIsHidden, kAudioObjectPropertyScopeGlobal, &ok);
    UInt32 micIn = streamCount(mic, kAudioObjectPropertyScopeInput);
    UInt32 micOut = streamCount(mic, kAudioObjectPropertyScopeOutput);
    UInt32 micDefIn = readUInt32(mic, kAudioDevicePropertyDeviceCanBeDefaultDevice, kAudioObjectPropertyScopeInput, &ok);
    UInt32 micDefOut = readUInt32(mic, kAudioDevicePropertyDeviceCanBeDefaultDevice, kAudioObjectPropertyScopeOutput, &ok);
    UInt32 micSafety = readUInt32(mic, kAudioDevicePropertySafetyOffset, kAudioObjectPropertyScopeInput, &ok);
    UInt32 micClockAlg = readUInt32(mic, kAudioDevicePropertyClockAlgorithm, kAudioObjectPropertyScopeGlobal, &ok);
    double micSR = sampleRate(mic);

    UInt32 fdrHidden = readUInt32(feeder, kAudioDevicePropertyIsHidden, kAudioObjectPropertyScopeGlobal, &ok);
    UInt32 fdrIn = streamCount(feeder, kAudioObjectPropertyScopeInput);
    UInt32 fdrOut = streamCount(feeder, kAudioObjectPropertyScopeOutput);
    UInt32 fdrDefOut = readUInt32(feeder, kAudioDevicePropertyDeviceCanBeDefaultDevice, kAudioObjectPropertyScopeOutput, &ok);
    UInt32 fdrSafety = readUInt32(feeder, kAudioDevicePropertySafetyOffset, kAudioObjectPropertyScopeOutput, &ok);
    double fdrSR = sampleRate(feeder);

    printf("Mic ID=%u hidden=%u inStreams=%u outStreams=%u canDefIn=%u canDefOut=%u safety=%u clockAlg=0x%08X sr=%.0f\n",
           mic, micHidden, micIn, micOut, micDefIn, micDefOut, micSafety, micClockAlg, micSR);
    printf("Feeder ID=%u hidden=%u inStreams=%u outStreams=%u canDefOut=%u safety=%u sr=%.0f\n",
           feeder, fdrHidden, fdrIn, fdrOut, fdrDefOut, fdrSafety, fdrSR);

    if (micHidden != 0 || micIn != 1 || micOut != 0 || micDefIn != 1 || micDefOut != 0 || micSR != 48000.0 ||
        fdrHidden != 1 || fdrIn != 0 || fdrOut != 1 || fdrDefOut != 0 || fdrSR != 48000.0) {
        fprintf(stderr, "FAIL: Topology mismatch!\n");
        return 2;
    }
    printf("Topology: PASS\n");
    return 0;
}

typedef struct {
    _Atomic uint64_t framesWritten;
    _Atomic uint64_t framesRead;
    _Atomic uint64_t nonZeroFrames;
    _Atomic uint64_t zeroCrossings;
    double sumSq;
    float prevSample;
} LoopState;

static OSStatus writerProc(AudioObjectID dev, const AudioTimeStamp *now, const AudioBufferList *inData,
                           const AudioTimeStamp *inTime, AudioBufferList *outData,
                           const AudioTimeStamp *outTime, void *ctx) {
    (void)dev; (void)now; (void)inData; (void)inTime;
    LoopState *st = (LoopState *)ctx;
    if (!outData || outData->mNumberBuffers < 1 || !outTime) return noErr;
    float *buf = (float *)outData->mBuffers[0].mData;
    UInt32 frames = outData->mBuffers[0].mDataByteSize / (2 * sizeof(float));
    double t0 = outTime->mSampleTime;
    for (UInt32 i = 0; i < frames; ++i) {
        double phase = 2.0 * M_PI * 440.0 * (t0 + (double)i) / 48000.0;
        float s = (float)(0.5 * sin(phase));
        buf[i * 2] = s;
        buf[i * 2 + 1] = s;
    }
    atomic_fetch_add(&st->framesWritten, frames);
    return noErr;
}

static OSStatus readerProc(AudioObjectID dev, const AudioTimeStamp *now, const AudioBufferList *inData,
                           const AudioTimeStamp *inTime, AudioBufferList *outData,
                           const AudioTimeStamp *outTime, void *ctx) {
    (void)dev; (void)now; (void)inTime; (void)outData; (void)outTime;
    LoopState *st = (LoopState *)ctx;
    if (!inData || inData->mNumberBuffers < 1) return noErr;
    const float *buf = (const float *)inData->mBuffers[0].mData;
    UInt32 frames = inData->mBuffers[0].mDataByteSize / (2 * sizeof(float));
    uint64_t nz = 0, zc = 0;
    float prev = st->prevSample;
    for (UInt32 i = 0; i < frames; ++i) {
        float s = buf[i * 2];
        if (fabsf(s) > 1e-4f) nz++;
        if (prev <= 0.0f && s > 0.0f) zc++;
        st->sumSq += (double)s * (double)s;
        prev = s;
    }
    st->prevSample = prev;
    atomic_fetch_add(&st->framesRead, frames);
    atomic_fetch_add(&st->nonZeroFrames, nz);
    atomic_fetch_add(&st->zeroCrossings, zc);
    return noErr;
}

static int cmdLoopback(void) {
    AudioDeviceID mic = deviceByUID(INPUT_UID);
    AudioDeviceID feeder = deviceByUID(WRITER_UID);
    if (mic == kAudioObjectUnknown || feeder == kAudioObjectUnknown) {
        fprintf(stderr, "FAIL: Driver not loaded.\n");
        return 1;
    }
    LoopState st = {0};
    AudioDeviceIOProcID wProc = NULL, rProc = NULL;
    OSStatus s1 = AudioDeviceCreateIOProcID(feeder, writerProc, &st, &wProc);
    OSStatus s2 = AudioDeviceCreateIOProcID(mic, readerProc, &st, &rProc);
    if (s1 != noErr || s2 != noErr) {
        fprintf(stderr, "FAIL: CreateIOProcID failed (w=%d r=%d)\n", s1, s2);
        return 2;
    }
    s1 = AudioDeviceStart(feeder, wProc);
    usleep(80000);
    s2 = AudioDeviceStart(mic, rProc);
    if (s1 != noErr || s2 != noErr) {
        fprintf(stderr, "FAIL: AudioDeviceStart failed (w=%d r=%d)\n", s1, s2);
        AudioDeviceStop(feeder, wProc);
        AudioDeviceStop(mic, rProc);
        return 3;
    }
    usleep(1200000);
    AudioDeviceStop(mic, rProc);
    AudioDeviceStop(feeder, wProc);
    AudioDeviceDestroyIOProcID(mic, rProc);
    AudioDeviceDestroyIOProcID(feeder, wProc);

    uint64_t written = atomic_load(&st.framesWritten);
    uint64_t read = atomic_load(&st.framesRead);
    uint64_t nz = atomic_load(&st.nonZeroFrames);
    uint64_t zc = atomic_load(&st.zeroCrossings);
    double rms = read > 0 ? sqrt(st.sumSq / (double)read) : 0.0;
    double estHz = nz > 0 ? ((double)zc / ((double)nz / 48000.0)) : 0.0;
    printf("Loopback: written=%llu read=%llu nonZero=%llu rms=%.4f estFreq=%.1f Hz\n",
           written, read, nz, rms, estHz);
    if (nz < 24000 || rms < 0.25 || fabs(estHz - 440.0) > 15.0) {
        fprintf(stderr, "FAIL: Loopback audio integrity check failed.\n");
        return 4;
    }
    printf("Loopback: PASS (440 Hz recovered cleanly at %.1f Hz, RMS %.3f)\n", estHz, rms);
    return 0;
}

int main(int argc, char **argv) {
    if (argc < 2 || strcmp(argv[1], "inspect") == 0) return cmdInspect();
    if (strcmp(argv[1], "loopback") == 0) return cmdLoopback();
    fprintf(stderr, "Usage: %s [inspect|loopback]\n", argv[0]);
    return 64;
}
