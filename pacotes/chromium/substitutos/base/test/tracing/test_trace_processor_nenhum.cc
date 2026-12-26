// O original é uma biblioteca .so, que não existe aqui, e só serve a testes.
#include <memory>
#include <string>
#include <vector>

#include "test_trace_processor_impl.h"

namespace perfetto::trace_processor {
struct Config {};
class TraceProcessor {};
}  // namespace perfetto::trace_processor

namespace base::test {

QueryResultOrError::QueryResultOrError(const QueryResult& result)
    : result_(result) {}
QueryResultOrError::QueryResultOrError(const std::string& error)
    : error_(error) {}
QueryResultOrError::~QueryResultOrError() = default;

TestTraceProcessorImpl::TestTraceProcessorImpl() = default;
TestTraceProcessorImpl::~TestTraceProcessorImpl() = default;
TestTraceProcessorImpl::TestTraceProcessorImpl(TestTraceProcessorImpl&&) =
    default;
TestTraceProcessorImpl& TestTraceProcessorImpl::operator=(
    TestTraceProcessorImpl&&) = default;

QueryResultOrError TestTraceProcessorImpl::ExecuteQuery(
    const std::string&) const {
  return QueryResultOrError(std::string("sem processador de rastros"));
}
absl::Status TestTraceProcessorImpl::ParseTrace(const std::vector<char>&) {
  return absl::UnimplementedError("sem processador de rastros");
}
absl::Status TestTraceProcessorImpl::OverrideSqlPackage(
    const std::string&,
    const PerfettoSQLPackage&) {
  return absl::UnimplementedError("sem processador de rastros");
}

}  // namespace base::test
