// Two calls over libjxl's encoder, so the Rust side mirrors no C struct:
// a JPEG repacked as JPEG XL with its reconstruction data, and pixels
// encoded as lossless JPEG XL. Each returns 0 and a malloc'd buffer the
// caller frees with dutiva_jxl_free, or nonzero and nothing. Single
// threaded: no parallel runner.

#include <stdint.h>
#include <stdlib.h>

#include <jxl/encode.h>

static int dutiva_jxl_run(JxlEncoder* enc, uint8_t** out, size_t* out_len) {
  size_t cap = 64 * 1024;
  uint8_t* buf = (uint8_t*)malloc(cap);
  if (!buf) return 1;
  uint8_t* next = buf;
  size_t avail = cap;
  for (;;) {
    JxlEncoderStatus s = JxlEncoderProcessOutput(enc, &next, &avail);
    if (s == JXL_ENC_SUCCESS) break;
    if (s != JXL_ENC_NEED_MORE_OUTPUT) {
      free(buf);
      return 1;
    }
    size_t used = (size_t)(next - buf);
    size_t grown = cap * 2;
    uint8_t* more = (uint8_t*)realloc(buf, grown);
    if (!more) {
      free(buf);
      return 1;
    }
    buf = more;
    cap = grown;
    next = buf + used;
    avail = cap - used;
  }
  *out = buf;
  *out_len = (size_t)(next - buf);
  return 0;
}

int dutiva_jxl_from_jpeg(const uint8_t* jpeg, size_t len, int effort, uint8_t** out,
                         size_t* out_len) {
  JxlEncoder* enc = JxlEncoderCreate(NULL);
  if (!enc) return 1;
  int rc = 1;
  JxlEncoderFrameSettings* fs = NULL;
  if (JxlEncoderUseContainer(enc, JXL_TRUE) != JXL_ENC_SUCCESS) goto done;
  if (JxlEncoderStoreJPEGMetadata(enc, JXL_TRUE) != JXL_ENC_SUCCESS) goto done;
  fs = JxlEncoderFrameSettingsCreate(enc, NULL);
  if (!fs) goto done;
  if (JxlEncoderFrameSettingsSetOption(fs, JXL_ENC_FRAME_SETTING_EFFORT, effort) !=
      JXL_ENC_SUCCESS)
    goto done;
  if (JxlEncoderAddJPEGFrame(fs, jpeg, len) != JXL_ENC_SUCCESS) goto done;
  JxlEncoderCloseInput(enc);
  rc = dutiva_jxl_run(enc, out, out_len);
done:
  JxlEncoderDestroy(enc);
  return rc;
}

// channels: 1 grey, 2 grey and alpha, 3 RGB, 4 RGBA; bytes: 1 or 2 per
// sample, 16-bit samples big-endian. sRGB.
int dutiva_jxl_lossless(const uint8_t* pixels, size_t len, uint32_t width, uint32_t height,
                        uint32_t channels, uint32_t bytes, int effort, uint8_t** out,
                        size_t* out_len) {
  if (channels < 1 || channels > 4 || (bytes != 1 && bytes != 2)) return 1;
  JxlEncoder* enc = JxlEncoderCreate(NULL);
  if (!enc) return 1;
  int rc = 1;
  int alpha = channels == 2 || channels == 4;
  JxlBasicInfo info;
  JxlEncoderInitBasicInfo(&info);
  info.xsize = width;
  info.ysize = height;
  info.bits_per_sample = bytes * 8;
  info.exponent_bits_per_sample = 0;
  info.uses_original_profile = JXL_TRUE;
  info.num_color_channels = channels >= 3 ? 3 : 1;
  info.num_extra_channels = alpha ? 1 : 0;
  info.alpha_bits = alpha ? bytes * 8 : 0;
  info.alpha_exponent_bits = 0;
  JxlColorEncoding color;
  JxlEncoderFrameSettings* fs = NULL;
  JxlPixelFormat format = {channels, bytes == 1 ? JXL_TYPE_UINT8 : JXL_TYPE_UINT16,
                           JXL_BIG_ENDIAN, 0};
  if (JxlEncoderSetBasicInfo(enc, &info) != JXL_ENC_SUCCESS) goto done;
  JxlColorEncodingSetToSRGB(&color, channels < 3 ? JXL_TRUE : JXL_FALSE);
  if (JxlEncoderSetColorEncoding(enc, &color) != JXL_ENC_SUCCESS) goto done;
  fs = JxlEncoderFrameSettingsCreate(enc, NULL);
  if (!fs) goto done;
  if (JxlEncoderSetFrameLossless(fs, JXL_TRUE) != JXL_ENC_SUCCESS) goto done;
  if (JxlEncoderFrameSettingsSetOption(fs, JXL_ENC_FRAME_SETTING_EFFORT, effort) !=
      JXL_ENC_SUCCESS)
    goto done;
  if (JxlEncoderAddImageFrame(fs, &format, pixels, len) != JXL_ENC_SUCCESS) goto done;
  JxlEncoderCloseInput(enc);
  rc = dutiva_jxl_run(enc, out, out_len);
done:
  JxlEncoderDestroy(enc);
  return rc;
}

void dutiva_jxl_free(uint8_t* p) { free(p); }
