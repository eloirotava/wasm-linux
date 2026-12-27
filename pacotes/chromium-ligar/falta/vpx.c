// O codec VP8 do WebRTC fica desligado: toda função recusa. Só videochamada o usa.
#include <stdint.h>
#define F __attribute__((weak))
enum { NAO_SEI = 4 };  // VPX_CODEC_INCAPABLE
F const void *vpx_codec_vp8_cx(void) { return 0; }
F const void *vpx_codec_vp8_dx(void) { return 0; }
F const char *vpx_codec_err_to_string(int e) { return "VP8 desligado"; }
F const char *vpx_codec_error(const void *c) { return "VP8 desligado"; }
F const char *vpx_codec_error_detail(const void *c) { return 0; }
F int vpx_codec_destroy(void *c) { return NAO_SEI; }
F int vpx_codec_control_(void *c, int id, ...) { return NAO_SEI; }
F int vpx_codec_dec_init_ver(void *c, const void *i, const void *cfg, long f, int v) { return NAO_SEI; }
F int vpx_codec_decode(void *c, const uint8_t *d, unsigned n, void *p, long prazo) { return NAO_SEI; }
F void *vpx_codec_get_frame(void *c, const void **it) { return 0; }
F int vpx_codec_enc_init_ver(void *c, const void *i, const void *cfg, long f, int v) { return NAO_SEI; }
F int vpx_codec_enc_init_multi_ver(void *c, const void *i, void *cfg, int n, long f, void *dsf, int v) { return NAO_SEI; }
F int vpx_codec_enc_config_default(const void *i, void *cfg, unsigned uso) { return NAO_SEI; }
F int vpx_codec_enc_config_set(void *c, const void *cfg) { return NAO_SEI; }
F int vpx_codec_encode(void *c, const void *img, int64_t pts, unsigned long dur, long f, unsigned long prazo) { return NAO_SEI; }
F const void *vpx_codec_get_cx_data(void *c, const void **it) { return 0; }
F void *vpx_img_alloc(void *img, int fmt, unsigned w, unsigned h, unsigned a) { return 0; }
F void *vpx_img_wrap(void *img, int fmt, unsigned w, unsigned h, unsigned a, unsigned char *d) { return 0; }
F void vpx_img_free(void *img) {}
