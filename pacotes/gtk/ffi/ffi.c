#include "ffi.h"
#include <string.h>

#define MAXIMO 16
#define TIPO(nome, tam, t) ffi_type ffi_type_##nome = { tam, tam, FFI_TYPE_##t, 0 }
ffi_type ffi_type_void = { 1, 1, FFI_TYPE_VOID, 0 };
TIPO (uint8, 1, UINT);
TIPO (sint8, 1, SINT);
TIPO (uint16, 2, UINT);
TIPO (sint16, 2, SINT);
TIPO (uint32, 4, UINT);
TIPO (sint32, 4, SINT);
TIPO (uint64, 8, UINT);
TIPO (sint64, 8, SINT);
TIPO (float, 4, FLOAT);
TIPO (double, 8, DOUBLE);
TIPO (pointer, 4, UINT);

typedef uint64_t (*generica) (uint64_t, uint64_t, uint64_t, uint64_t, uint64_t,
                              uint64_t, uint64_t, uint64_t, uint64_t, uint64_t,
                              uint64_t, uint64_t, uint64_t, uint64_t, uint64_t,
                              uint64_t);

ffi_status
ffi_prep_cif (ffi_cif *cif, ffi_abi abi, unsigned n, ffi_type *ret, ffi_type **tipos)
{
  if (abi != FFI_DEFAULT_ABI)
    return FFI_BAD_ABI;
  if (n > MAXIMO)
    return FFI_BAD_TYPEDEF;
  cif->abi = abi;
  cif->nargs = n;
  cif->rtype = ret;
  cif->arg_types = tipos;
  return FFI_OK;
}

/* Inteiros menores que 32 bits viajam estendidos, como na ABI de C em wasm. */
static uint32_t
estende (const ffi_type *t, uint32_t v)
{
  if (t->size == 1)
    return t->type == FFI_TYPE_SINT ? (uint32_t) (int8_t) v : (uint8_t) v;
  if (t->size == 2)
    return t->type == FFI_TYPE_SINT ? (uint32_t) (int16_t) v : (uint16_t) v;
  return v;
}

void
ffi_call (ffi_cif *cif, void (*fn) (void), void *ret, void **args)
{
  uint64_t a[MAXIMO] = { 0 }, r;

  for (unsigned i = 0; i < cif->nargs; i++)
    {
      const ffi_type *t = cif->arg_types[i];

      if (t->size == 8)
        memcpy (&a[i], args[i], 8);
      else
        {
          uint32_t v = 0;
          memcpy (&v, args[i], t->size);
          a[i] = estende (t, v);
        }
    }

  r = ((generica) fn) (a[0], a[1], a[2], a[3], a[4], a[5], a[6], a[7], a[8],
                       a[9], a[10], a[11], a[12], a[13], a[14], a[15]);

  if (!ret || cif->rtype->type == FFI_TYPE_VOID)
    return;
  if (cif->rtype->size == 8)
    memcpy (ret, &r, 8);
  else
    {
      uint32_t v = estende (cif->rtype, (uint32_t) r);
      memcpy (ret, &v, 4);
    }
}
