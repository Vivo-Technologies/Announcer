/* vqa_enc - encode 16-bit mono PCM into Vivo VQA1, the compressed voice format of the Announcer plugin.
 *
 * VQA1 is QOA-style ("Quite OK Audio") adaptive prediction with 4-bit residuals, cut into small frames so the
 * Core can start decoding anywhere with little waste:
 *   file   = header (24 bytes) + frames
 *   header = "VQA1", rate u32le, samples u64le, frame_samples u16le (510), frame_bytes u16le (288), 4 zero bytes
 *   frame  = LMS state: history[4] i16be, weights[4] i16be (16 bytes), then 34 slices
 *   slice  = u64be: scalefactor index (4 bits) + 15 residuals (4 bits each), 15 samples
 * Decoding a sample:  p = (sum weights[i]*history[i]) >> 13 ;  r = clamp(p + DQ[sf][q]) ;
 *                     delta = DQ[sf][q] >> 4 ; weights[i] += history[i] < 0 ? -delta : delta ; shift r in.
 * 510 samples in 288 bytes = 4.52 bits per sample (16-bit PCM / 3.54), about 35 dB SNR on speech at 24 kHz
 * (3-bit residuals reached 4.33x but only 29 dB, with audible hiss in sibilants). Last frame is zero-padded.
 *
 *   cc -O2 -o vqa_enc vqa_enc.c && ./vqa_enc 24000 < voice.raw > voice.vqa
 * Version 0.1.0.0  Vivo Technologies
 */
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define SLICE 15
#define SLICES 34
#define FRAME (SLICE * SLICES)
#define FRAME_BYTES (16 + 8 * SLICES)

static const int SF[16] = {1, 7, 21, 45, 84, 138, 211, 304, 421, 562, 731, 928, 1157, 1419, 1715, 2048};
static const double MUL[16] = {0.25, -0.25, 0.85, -0.85, 1.6, -1.6, 2.5, -2.5, 3.5, -3.5, 4.7, -4.7, 6.2, -6.2, 8, -8};
static int DQ[16][16];

typedef struct { int h[4], w[4]; } lms_t;

static int clamp16(int v) { return v < -32768 ? -32768 : (v > 32767 ? 32767 : v); }

static int predict(const lms_t *l) {
  int64_t p = 0;
  for (int i = 0; i < 4; i++) p += (int64_t)l->w[i] * l->h[i];
  return (int)(p >> 13); /* arithmetic shift = floor, same as Lua // 8192 */
}

static void update(lms_t *l, int r, int d) {
  int delta = d >> 4;
  for (int i = 0; i < 4; i++) l->w[i] += l->h[i] < 0 ? -delta : delta;
  l->h[0] = l->h[1]; l->h[1] = l->h[2]; l->h[2] = l->h[3]; l->h[3] = r;
}

/* nearest dequantised level to res for scalefactor s (levels alternate +m, -m with m ascending) */
static int nearest(int s, int res) {
  int a = abs(res), j = 0;
  while (j < 7 && abs(a - DQ[s][2 * j + 2]) <= abs(a - DQ[s][2 * j])) j++;
  return 2 * j + (res < 0 ? 1 : 0);
}

/* encode one slice with scalefactor s; returns squared error (+ weight penalty), fills q[] and lms.
   Gives up (returns UINT64_MAX) as soon as the error passes limit: another scalefactor already does better. */
static uint64_t try_slice(const int *x, int n, int s, lms_t *l, int *q, uint64_t limit) {
  uint64_t err = 0;
  for (int k = 0; k < SLICE; k++) {
    int v = k < n ? x[k] : 0;
    int p = predict(l);
    int best = nearest(s, v - p);
    int r = clamp16(p + DQ[s][best]);
    int64_t e = (int64_t)(v - r);
    if (k < n) err += (uint64_t)(e * e);
    if (err > limit) return UINT64_MAX;
    q[k] = best;
    update(l, r, DQ[s][best]);
  }
  /* keep the predictor tame (as QOA does): penalise very large weights */
  int64_t wp = (((int64_t)l->w[0] * l->w[0] + (int64_t)l->w[1] * l->w[1] + (int64_t)l->w[2] * l->w[2] +
                 (int64_t)l->w[3] * l->w[3]) >> 18) - 0x8ff;
  if (wp > 0) err += (uint64_t)(wp * wp);
  return err;
}

static void put16(uint8_t *p, int v) { p[0] = (uint8_t)((v >> 8) & 255); p[1] = (uint8_t)(v & 255); }

int main(int argc, char **argv) {
  uint32_t rate = argc > 1 ? (uint32_t)atoi(argv[1]) : 24000;
  for (int s = 0; s < 16; s++)
    for (int j = 0; j < 16; j++) {
      int m = (int)floor(SF[s] * fabs(MUL[j]) + 0.5);
      DQ[s][j] = MUL[j] < 0 ? -m : m;
    }
  static uint8_t hdr[24];
  memcpy(hdr, "VQA1", 4);
  fwrite(hdr, 1, 24, stdout); /* rewritten at the end when stdout is a file */
  lms_t l = {{0, 0, 0, 0}, {0, 0, -(1 << 13), 1 << 14}};
  int16_t in[FRAME];
  int x[FRAME];
  uint64_t total = 0;
  uint8_t out[FRAME_BYTES];
  size_t n;
  while ((n = fread(in, 2, FRAME, stdin)) > 0) {
    for (size_t k = 0; k < FRAME; k++) x[k] = k < n ? in[k] : 0; /* host is little-endian (Apple / x86) */
    for (int i = 0; i < 4; i++) { put16(out + 2 * i, l.h[i]); put16(out + 8 + 2 * i, l.w[i]); }
    for (int sl = 0; sl < SLICES; sl++) {
      int base = sl * SLICE, left = (int)n - base;
      left = left < 0 ? 0 : (left > SLICE ? SLICE : left);
      uint64_t best_err = UINT64_MAX;
      int best_s = 0, best_q[SLICE], q[SLICE];
      lms_t best_l = l;
      for (int s = 0; s < 16; s++) {
        lms_t t = l;
        uint64_t e = try_slice(x + base, left, s, &t, q, best_err);
        if (e < best_err) { best_err = e; best_s = s; best_l = t; memcpy(best_q, q, sizeof q); }
      }
      l = best_l;
      uint64_t word = (uint64_t)best_s << 60;
      for (int k = 0; k < SLICE; k++) word |= (uint64_t)best_q[k] << (56 - 4 * k);
      for (int b = 0; b < 8; b++) out[16 + 8 * sl + b] = (uint8_t)(word >> (56 - 8 * b));
    }
    fwrite(out, 1, FRAME_BYTES, stdout);
    total += n;
  }
  if (fseek(stdout, 0, SEEK_SET) == 0) {
    for (int i = 0; i < 4; i++) hdr[4 + i] = (uint8_t)(rate >> (8 * i));
    for (int i = 0; i < 8; i++) hdr[8 + i] = (uint8_t)(total >> (8 * i));
    hdr[16] = FRAME & 255; hdr[17] = FRAME >> 8; hdr[18] = FRAME_BYTES & 255; hdr[19] = FRAME_BYTES >> 8;
    fwrite(hdr, 1, 24, stdout);
  }
  fprintf(stderr, "vqa_enc: %llu samples -> %llu bytes\n", (unsigned long long)total,
          (unsigned long long)(24 + (total + FRAME - 1) / FRAME * FRAME_BYTES));
  return 0;
}
