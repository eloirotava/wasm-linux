/* This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at http://mozilla.org/MPL/2.0/. */

// Chamadas entre JavaScript e C++ cujo tipo só se conhece na hora.
//
// Em wasm, chamar por ponteiro uma função de outro tipo derruba o programa. O
// executável final passa pelo `wasm-opt --fpcast-emu`, que dá a toda função
// chamada por ponteiro o mesmo tipo: cada argumento vira um inteiro de 64 bits,
// e os que sobram são ignorados. Então basta chamar (e responder) com o máximo
// de argumentos.

#include "xptcprivate.h"

#include <string.h>

#define MAXIMO 22

using Generica = uint64_t (*)(void*, uint64_t, uint64_t, uint64_t, uint64_t,
                              uint64_t, uint64_t, uint64_t, uint64_t, uint64_t,
                              uint64_t, uint64_t, uint64_t, uint64_t, uint64_t,
                              uint64_t, uint64_t, uint64_t, uint64_t, uint64_t,
                              uint64_t, uint64_t, uint64_t);

extern "C" nsresult NS_InvokeByIndex(nsISupports* that, uint32_t methodIndex,
                                     uint32_t paramCount,
                                     nsXPTCVariant* params) {
  MOZ_RELEASE_ASSERT(paramCount <= MAXIMO);
  uint64_t a[MAXIMO] = {0};
  for (uint32_t i = 0; i < paramCount; i++) {
    const nsXPTCVariant& p = params[i];
    if (p.IsIndirect()) {
      a[i] = reinterpret_cast<uintptr_t>(&p.val);
      continue;
    }
    // Inteiros menores que 32 bits viajam estendidos, como na ABI de C em wasm.
    switch (p.type.Tag()) {
      case nsXPTType::T_I8: a[i] = uint32_t(int32_t(p.val.i8)); break;
      case nsXPTType::T_I16: a[i] = uint32_t(int32_t(p.val.i16)); break;
      case nsXPTType::T_U8: a[i] = p.val.u8; break;
      case nsXPTType::T_U16: a[i] = p.val.u16; break;
      case nsXPTType::T_BOOL: a[i] = p.val.b; break;
      case nsXPTType::T_CHAR: a[i] = uint32_t(int32_t(int8_t(p.val.c))); break;
      case nsXPTType::T_WCHAR: a[i] = p.val.wc; break;
      case nsXPTType::T_I64:
      case nsXPTType::T_U64:
      case nsXPTType::T_DOUBLE: a[i] = p.val.u64; break;
      default: a[i] = p.val.u32; break;
    }
  }
  auto tabela = *reinterpret_cast<Generica**>(that);
  return nsresult(uint32_t(tabela[methodIndex](
      that, a[0], a[1], a[2], a[3], a[4], a[5], a[6], a[7], a[8], a[9], a[10],
      a[11], a[12], a[13], a[14], a[15], a[16], a[17], a[18], a[19], a[20],
      a[21])));
}

static nsresult Atende(uint32_t metodo, nsXPTCStubBase* self,
                       const uint64_t* a) {
  const nsXPTMethodInfo* info;
  self->mEntry->GetMethodInfo(uint16_t(metodo), &info);
  nsXPTCMiniVariant valores[MAXIMO];
  const uint8_t n = info->ParamCount();
  const uint8_t contexto = info->IndexOfJSContext();
  MOZ_RELEASE_ASSERT(n < MAXIMO);
  for (uint8_t i = 0; i < n; i++) {
    if (i == contexto) {
      a++;
    }
    // Pouco importa o tipo: os bytes baixos do inteiro são o valor.
    valores[i].val.u64 = *a++;
  }
  return self->mOuter->CallMethod(uint16_t(metodo), info, valores);
}

#define STUB_ENTRY(n)                                                          \
  nsresult nsXPTCStubBase::Stub##n(                                            \
      uint64_t a0, uint64_t a1, uint64_t a2, uint64_t a3, uint64_t a4,         \
      uint64_t a5, uint64_t a6, uint64_t a7, uint64_t a8, uint64_t a9,         \
      uint64_t a10, uint64_t a11, uint64_t a12, uint64_t a13, uint64_t a14,    \
      uint64_t a15, uint64_t a16, uint64_t a17, uint64_t a18, uint64_t a19,    \
      uint64_t a20, uint64_t a21) {                                            \
    const uint64_t a[] = {a0,  a1,  a2,  a3,  a4,  a5,  a6,  a7,               \
                          a8,  a9,  a10, a11, a12, a13, a14, a15,              \
                          a16, a17, a18, a19, a20, a21};                       \
    return Atende(n, this, a);                                                 \
  }

#define SENTINEL_ENTRY(n)                      \
  nsresult nsXPTCStubBase::Sentinel##n() {     \
    NS_ERROR("nsXPTCStubBase::Sentinel called"); \
    return NS_ERROR_NOT_IMPLEMENTED;           \
  }

#include "xptcstubsdef.inc"
