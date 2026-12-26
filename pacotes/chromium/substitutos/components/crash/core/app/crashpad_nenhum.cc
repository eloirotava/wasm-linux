// Aqui não há relator de travamentos: ele lê a memória e os registradores de
// outro processo, e o wasm não tem como. As funções existem e não fazem nada.
#include <stdlib.h>

#include <optional>
#include <string>
#include <vector>

#include "base/files/file_path.h"
#include "base/logging.h"
#include "base/time/time.h"
#include "components/crash/core/app/crashpad.h"

namespace crash_reporter {

bool InitializeCrashpad(bool, const std::string&) {
  return false;
}
void DestroyCrashpadClient() {}
void SetUploadConsent(bool) {}
void GetReports(std::vector<Report>* reports) {
  reports->clear();
}
void RequestSingleCrashUpload(const std::string&) {}
void DumpWithoutCrashing() {}
void CrashWithoutDumping(const std::string& message) {
  LOG(ERROR) << message;
  abort();
}
std::optional<base::FilePath> GetCrashpadDatabasePath() {
  return std::nullopt;
}
void ClearReportsBetween(const base::Time&, const base::Time&) {}
void SetFirstChanceExceptionHandler(bool (*)(int, siginfo_t*, void*)) {}
bool GetHandlerSocket(int*, pid_t*) {
  return false;
}

}  // namespace crash_reporter
