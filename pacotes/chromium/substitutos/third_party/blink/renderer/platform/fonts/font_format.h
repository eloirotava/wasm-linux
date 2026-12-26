// O mesmo que opentype/format_check.rs, em C++: que tabelas uma fonte tem. O
// original chega ao C++ pelo Crubit, que só funciona com o Rust do Google.
#ifndef THIRD_PARTY_BLINK_RENDERER_PLATFORM_FONTS_FONT_FORMAT_H_
#define THIRD_PARTY_BLINK_RENDERER_PLATFORM_FONTS_FONT_FORMAT_H_

#include <stdint.h>

#include <optional>
#include <vector>

#include "base/containers/span.h"

namespace font_format {

struct FontFormatInfo {
  std::vector<uint32_t> tags;
  std::optional<uint16_t> colr_version;
  std::optional<uint16_t> avar_major;
};

namespace interno {

constexpr uint32_t Tag(const char (&t)[5]) {
  return uint32_t{static_cast<uint8_t>(t[0])} << 24 |
         uint32_t{static_cast<uint8_t>(t[1])} << 16 |
         uint32_t{static_cast<uint8_t>(t[2])} << 8 | static_cast<uint8_t>(t[3]);
}

// Inteiro big-endian de N bytes, ou nada se passar do fim.
template <size_t N>
std::optional<uint32_t> Le(base::span<const uint8_t> d, uint64_t pos) {
  if (pos + N > d.size()) {
    return std::nullopt;
  }
  uint32_t v = 0;
  for (size_t i = 0; i < N; ++i) {
    v = v << 8 | d[static_cast<size_t>(pos) + i];
  }
  return v;
}

inline bool Tem(const FontFormatInfo& f, uint32_t tag) {
  for (uint32_t t : f.tags) {
    if (t == tag) {
      return true;
    }
  }
  return false;
}

}  // namespace interno

inline FontFormatInfo get_font_format_info(base::span<const uint8_t> d) {
  using interno::Le;
  using interno::Tag;
  uint64_t inicio = 0;
  std::optional<uint32_t> versao = Le<4>(d, 0);
  if (versao == Tag("ttcf")) {  // Coleção: vale a primeira fonte.
    std::optional<uint32_t> n = Le<4>(d, 8), primeira = Le<4>(d, 12);
    if (!n || !*n || !primeira) {
      return {};
    }
    inicio = *primeira;
    versao = Le<4>(d, inicio);
  }
  if (versao != 0x00010000u && versao != Tag("OTTO") && versao != Tag("true")) {
    return {};
  }
  std::optional<uint32_t> n = Le<2>(d, inicio + 4);
  if (!n || inicio + 12 + uint64_t{*n} * 16 > d.size()) {
    return {};
  }
  FontFormatInfo f;
  for (uint32_t i = 0; i < *n; ++i) {
    const uint64_t registro = inicio + 12 + uint64_t{i} * 16;
    const uint32_t tag = *Le<4>(d, registro);
    const uint64_t pos = *Le<4>(d, registro + 8);
    const uint64_t tamanho = *Le<4>(d, registro + 12);
    f.tags.push_back(tag);
    if (pos + tamanho > d.size()) {
      continue;
    }
    // Os menores tamanhos de cabeçalho que ainda são uma tabela legível.
    if (tag == Tag("COLR") && tamanho >= 14) {
      f.colr_version = static_cast<uint16_t>(*Le<2>(d, pos));
    } else if (tag == Tag("avar") && tamanho >= 8) {
      f.avar_major = static_cast<uint16_t>(*Le<2>(d, pos));
    }
  }
  return f;
}

inline bool is_colrv0(const FontFormatInfo& f) { return f.colr_version == 0; }
inline bool is_colrv1(const FontFormatInfo& f) { return f.colr_version == 1; }
inline bool is_avar2(const FontFormatInfo& f) { return f.avar_major == 2; }
inline bool is_variable(const FontFormatInfo& f) {
  return interno::Tem(f, interno::Tag("fvar"));
}
inline bool is_sbix(const FontFormatInfo& f) {
  return interno::Tem(f, interno::Tag("sbix"));
}
inline bool is_cbdt_cblc(const FontFormatInfo& f) {
  return interno::Tem(f, interno::Tag("CBDT")) &&
         interno::Tem(f, interno::Tag("CBLC"));
}
inline bool is_ebdt_eblc(const FontFormatInfo& f) {
  return interno::Tem(f, interno::Tag("EBDT")) &&
         interno::Tem(f, interno::Tag("EBLC"));
}
inline bool is_cff2(const FontFormatInfo& f) {
  return interno::Tem(f, interno::Tag("CFF2"));
}

}  // namespace font_format

#endif  // THIRD_PARTY_BLINK_RENDERER_PLATFORM_FONTS_FONT_FORMAT_H_
