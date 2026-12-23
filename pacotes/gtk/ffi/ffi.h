/* A parte da libffi que a GLib usa, para programas que passam pelo
 * --fpcast-emu do Binaryen: ali toda chamada por ponteiro recebe e devolve
 * inteiros de 64 bits, e montar uma chamada em tempo de execução vira C puro. */
#ifndef FFI_H
#define FFI_H
#include <stddef.h>
#include <stdint.h>

typedef unsigned long ffi_arg;
typedef signed long ffi_sarg;
typedef enum { FFI_OK = 0, FFI_BAD_TYPEDEF, FFI_BAD_ABI, FFI_BAD_ARGTYPE } ffi_status;
typedef enum { FFI_FIRST_ABI = 0, FFI_WASM32, FFI_LAST_ABI, FFI_DEFAULT_ABI = FFI_WASM32 } ffi_abi;

typedef struct _ffi_type {
  size_t size;
  unsigned short alignment;
  unsigned short type;
  struct _ffi_type **elements;
} ffi_type;

enum { FFI_TYPE_VOID, FFI_TYPE_UINT, FFI_TYPE_SINT, FFI_TYPE_FLOAT, FFI_TYPE_DOUBLE };

extern ffi_type ffi_type_void, ffi_type_uint8, ffi_type_sint8, ffi_type_uint16,
  ffi_type_sint16, ffi_type_uint32, ffi_type_sint32, ffi_type_uint64,
  ffi_type_sint64, ffi_type_float, ffi_type_double, ffi_type_pointer;
#define ffi_type_uchar ffi_type_uint8
#define ffi_type_schar ffi_type_sint8
#define ffi_type_ushort ffi_type_uint16
#define ffi_type_sshort ffi_type_sint16
#define ffi_type_uint ffi_type_uint32
#define ffi_type_sint ffi_type_sint32
#define ffi_type_ulong ffi_type_uint32
#define ffi_type_slong ffi_type_sint32

typedef struct {
  ffi_abi abi;
  unsigned nargs;
  ffi_type **arg_types;
  ffi_type *rtype;
} ffi_cif;

#define FFI_FN(f) ((void (*) (void)) f)
ffi_status ffi_prep_cif (ffi_cif *, ffi_abi, unsigned, ffi_type *, ffi_type **);
void ffi_call (ffi_cif *, void (*) (void), void *, void **);
#endif
