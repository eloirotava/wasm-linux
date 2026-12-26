// Pacotes web assinados (os "Isolated Web Apps" do Chrome) não existem nesta
// versão: o original é Rust e chega ao C++ pelo Crubit. Tudo aqui recusa. Nenhuma
// assinatura é aceita e nenhum pacote é lido.
#ifndef COMPONENTS_WEB_PACKAGE_SIGNED_WEB_BUNDLES_RUST_SIGNED_WEB_BUNDLES_RUST_H_
#define COMPONENTS_WEB_PACKAGE_SIGNED_WEB_BUNDLES_RUST_SIGNED_WEB_BUNDLES_RUST_H_

#include <stdint.h>

#include <array>
#include <string>
#include <string_view>
#include <vector>

#include "base/containers/span.h"
#include "base/types/expected.h"

namespace web_package::signed_web_bundles::rust {

struct Bytes : std::vector<uint8_t> {
  base::span<const uint8_t> to_span() const { return *this; }
};
struct Texto {
  std::string valor;
  std::string_view as_str() const { return valor; }
  std::string_view to_string_view() const { return valor; }
};
struct SignatureType {
  enum class Tag { Ed25519, EcdsaP256SHA256, Unknown };
  Tag tag = Tag::Unknown;
};
struct SignatureStackEntry {
  SignatureType signature_type;
  Bytes public_key, signature, attributes_cbor;
};
struct IntegrityBlock {
  uint64_t size = 0;
  Texto web_bundle_id;
  Bytes attributes_cbor;
  std::vector<SignatureStackEntry> signature_stack;
};
struct ParseError {
  Texto message;
  bool is_version_error = false;
};

inline base::expected<IntegrityBlock, ParseError> parse_integrity_block(
    base::span<const uint8_t>) {
  return base::unexpected(
      ParseError{{"Signed Web Bundles are not supported in this build."}});
}
inline bool verify_ed25519_signature(base::span<const uint8_t>,
                                     base::span<const uint8_t>,
                                     base::span<const uint8_t>) {
  return false;
}
inline bool verify_ecdsa_p256_signature(base::span<const uint8_t>,
                                        base::span<const uint8_t>,
                                        base::span<const uint8_t>) {
  return false;
}
inline Bytes create_empty_integrity_block_cbor(base::span<const uint8_t>) {
  return {};
}
inline Bytes create_signature_payload(base::span<const uint8_t>,
                                      base::span<const uint8_t>,
                                      base::span<const uint8_t>) {
  return {};
}
struct Sha512Hasher {
  void update(base::span<const uint8_t>) {}
  std::array<uint8_t, 64> finish() && { return {}; }
};

}  // namespace web_package::signed_web_bundles::rust

#endif  // COMPONENTS_WEB_PACKAGE_SIGNED_WEB_BUNDLES_RUST_SIGNED_WEB_BUNDLES_RUST_H_
