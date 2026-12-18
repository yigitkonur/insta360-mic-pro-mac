// Mic Pro Powerpack — CoreAudio HAL Virtual Microphone Core
// MIT License. Inspired by Apple NullAudio (MIT) and CamMicLink (MIT).
// Continuous 48 kHz host-clock + lock-free timestamp-addressed stereo PCM ring.

#ifndef MICPRO_AUDIO_CORE_H
#define MICPRO_AUDIO_CORE_H

#include <stdint.h>

#define MP_SAMPLE_RATE          48000.0
#define MP_CHANNELS             2u
#define MP_PERIOD_FRAMES        512u
#define MP_DELAY_FRAMES         2048u
#define MP_SAFETY_OFFSET_FRAMES 128u
#define MP_RING_FRAMES          65536u
#define MP_MAX_IO_FRAMES        8192u

#define MP_INPUT_DEVICE     2u
#define MP_WRITER_DEVICE    4u

void MPInitialize(void);
int  MPStartIO(uint32_t device, uint32_t client);
void MPStopIO(uint32_t device, uint32_t client);
void MPReleaseClient(uint32_t device, uint32_t client);
void MPGetZeroTimeStamp(double *sample, uint64_t *host, uint64_t *seed);
void MPRead(float *dst, uint32_t frames, double sampleTime);
void MPWrite(const float *src, uint32_t frames, double sampleTime, uint32_t client);

#endif
