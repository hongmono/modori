// The C interface of crates/modori-art-ffi, linked from target/<triple>/release/libmodori_art_ffi.a.
#include <stddef.h>
#include <stdint.h>

typedef struct {
  const uint8_t *data;
  size_t len;
} ModoriBytes;

/// PNG bytes, or NULL when the SVG cannot be drawn. Free them with modori_art_free.
uint8_t *modori_art_render(const uint8_t *svg, size_t svg_len, float width, float height, float scale,
                           const ModoriBytes *fonts, size_t font_count, size_t *out_len);
void modori_art_free(uint8_t *data, size_t len);
