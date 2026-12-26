// O coletor de lixo do V8 só alinha a 8 bytes em 32 bits, e o absl::uint128 pede
// 16 no wasm. Solto<T> guarda os bytes de T sem esse alinhamento.
#ifndef THIRD_PARTY_BLINK_RENDERER_PLATFORM_HEAP_SOLTO_H_
#define THIRD_PARTY_BLINK_RENDERER_PLATFORM_HEAP_SOLTO_H_

#include <string.h>

#include <type_traits>

namespace blink {

template <typename T>
class Solto {
  static_assert(std::is_trivially_copyable_v<T>);

 public:
  Solto(const T& v) { memcpy(bytes_, &v, sizeof(T)); }
  template <typename U>
    requires(!std::is_same_v<U, T> && !std::is_same_v<U, Solto> &&
             std::is_convertible_v<const U&, T>)
  Solto(const U& v) : Solto(T(v)) {}
  operator T() const { return valor(); }
  T valor() const {
    alignas(T) unsigned char b[sizeof(T)];
    memcpy(b, bytes_, sizeof(T));
    return *reinterpret_cast<T*>(b);
  }

 private:
  alignas(8) unsigned char bytes_[sizeof(T)];
};

}  // namespace blink

#endif  // THIRD_PARTY_BLINK_RENDERER_PLATFORM_HEAP_SOLTO_H_
