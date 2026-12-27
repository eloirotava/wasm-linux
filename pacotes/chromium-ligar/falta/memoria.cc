// O contador de memória compartilhada usa o endereço como chave. O nosso mmap()
// devolve o mesmo endereço a quem mapeia o mesmo arquivo, então a segunda baixa
// não acharia a dela. Serve só para diagnóstico: aqui não conta nada.
namespace base {
class SharedMemoryMapping;
class SharedMemoryTracker {
 public:
  void IncrementMemoryUsage(const SharedMemoryMapping&);
  void DecrementMemoryUsage(const SharedMemoryMapping&);
};
void SharedMemoryTracker::IncrementMemoryUsage(const SharedMemoryMapping&) {}
void SharedMemoryTracker::DecrementMemoryUsage(const SharedMemoryMapping&) {}
}  // namespace base
