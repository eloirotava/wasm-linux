// PROVISÓRIO: some quando os objetos vierem de uma rodada com o conserto dos
// certificados em adaptar.py. Com isto, abrir https derruba o programa.
#include <memory>
#define F __attribute__((weak))
namespace net {
class TrustStoreChrome { public: ~TrustStoreChrome(); };
class SystemTrustStore { public: virtual ~SystemTrustStore() = default; };
F TrustStoreChrome::~TrustStoreChrome() {}
F std::unique_ptr<SystemTrustStore> CreateSslSystemTrustStoreChromeRoot(std::unique_ptr<TrustStoreChrome> c) { c.release(); return nullptr; }
class TestRootCerts { void Init(); };
F void TestRootCerts::Init() {}
}  // namespace net
