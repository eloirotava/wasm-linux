/*
 * Liga o Xvfb a uma página: os retângulos alterados da tela saem por stdout e
 * mouse e teclado entram por stdin.
 *
 * Saída, por retângulo: x, y, largura e altura (u16 little-endian) e depois os
 * pixels RGBA. Entrada, 8 bytes por evento: tipo, detalhe, x (u16), y (u16) e
 * dois bytes sem uso.
 */
#ifdef HAVE_DIX_CONFIG_H
#include <dix-config.h>
#endif

#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include "scrnintstr.h"
#include "damage.h"
#include "dixstruct.h"
#include "input.h"
#include "inputstr.h"
#include "inpututils.h"
#include "opaque.h"
#include "pixmapstr.h"
#include "os.h"
#include "pagina.h"

#define INTERVALO_MS 16
#define MAX_RETANGULOS 16

enum { MOVE = 1, APERTA, SOLTA, TECLA_DESCE, TECLA_SOBE };

DeviceIntPtr paginaMouse, paginaTeclado;

static int saida = -1, entrada = -1;
static DamagePtr dano;
static CARD32 ultimo;
static CreateScreenResourcesProcPtr criaRecursos;

static void
encerra(void)
{
    dispatchException |= DE_TERMINATE;
    isItTimeToYield = TRUE;
}

static Bool
escreve(const void *dados, size_t tamanho)
{
    const char *p = dados;

    while (tamanho) {
        ssize_t n = write(saida, p, tamanho);

        if (n > 0) {
            p += n;
            tamanho -= n;
        }
        else if (n < 0 && errno == EAGAIN) {
            struct pollfd espera = { .fd = saida, .events = POLLOUT };

            poll(&espera, 1, -1);
        }
        else if (n < 0 && errno != EINTR) {
            encerra();
            return FALSE;
        }
    }
    return TRUE;
}

static Bool
enviaRetangulo(PixmapPtr tela, const BoxRec *caixa)
{
    static CARD8 *buffer;
    static size_t capacidade;
    int largura = caixa->x2 - caixa->x1, altura = caixa->y2 - caixa->y1;
    size_t tamanho = 8 + (size_t) largura * altura * 4;
    CARD16 cabecalho[4] = { caixa->x1, caixa->y1, largura, altura };
    CARD32 *destino;

    if (tamanho > capacidade) {
        free(buffer);
        buffer = malloc(tamanho);
        capacidade = buffer ? tamanho : 0;
        if (!buffer)
            return FALSE;
    }
    memcpy(buffer, cabecalho, 8);
    destino = (CARD32 *) (buffer + 8);
    for (int y = caixa->y1; y < caixa->y2; y++) {
        const CARD32 *linha = (const CARD32 *)
            ((const char *) tela->devPrivate.ptr + (size_t) y * tela->devKind);

        for (int x = caixa->x1; x < caixa->x2; x++) {
            CARD32 p = linha[x];

            *destino++ = 0xff000000 | (p & 0xff00) | (p >> 16 & 0xff) |
                (p & 0xff) << 16;
        }
    }
    return escreve(buffer, tamanho);
}

static void
antesDeEsperar(void *dado, void *espera)
{
    ScreenPtr pScreen = dado;
    RegionPtr regiao;
    const BoxRec *caixas;
    PixmapPtr tela;
    CARD32 agora;
    int n;

    if (!dano)
        return;
    regiao = DamageRegion(dano);
    if (!RegionNotEmpty(regiao))
        return;
    agora = GetTimeInMillis();
    if (agora - ultimo < INTERVALO_MS) {
        AdjustWaitForDelay(espera, INTERVALO_MS - (agora - ultimo));
        return;
    }
    ultimo = agora;

    tela = pScreen->GetScreenPixmap(pScreen);
    n = RegionNumRects(regiao);
    caixas = RegionRects(regiao);
    if (n > MAX_RETANGULOS) {
        caixas = RegionExtents(regiao);
        n = 1;
    }
    for (int i = 0; i < n; i++)
        if (!enviaRetangulo(tela, &caixas[i]))
            break;
    DamageEmpty(dano);
}

static void
depoisDeEsperar(void *dado, int resultado)
{
}

static void
trataEvento(const CARD8 *e)
{
    ValuatorMask mascara;

    valuator_mask_zero(&mascara);
    switch (e[0]) {
    case MOVE:
        valuator_mask_set(&mascara, 0, e[2] | e[3] << 8);
        valuator_mask_set(&mascara, 1, e[4] | e[5] << 8);
        QueuePointerEvents(paginaMouse, MotionNotify, 0,
                           POINTER_ABSOLUTE | POINTER_SCREEN, &mascara);
        break;
    case APERTA:
    case SOLTA:
        QueuePointerEvents(paginaMouse,
                           e[0] == APERTA ? ButtonPress : ButtonRelease,
                           e[1], 0, &mascara);
        break;
    case TECLA_DESCE:
    case TECLA_SOBE:
        QueueKeyboardEvents(paginaTeclado,
                            e[0] == TECLA_DESCE ? KeyPress : KeyRelease, e[1]);
        break;
    }
}

static void
leEntrada(int fd, int pronto, void *dado)
{
    static CARD8 buffer[8 * 128];
    static size_t cheio;
    ssize_t n = read(fd, buffer + cheio, sizeof(buffer) - cheio);
    size_t i;

    if (n < 0 && (errno == EAGAIN || errno == EINTR))
        return;
    if (n <= 0) {
        RemoveNotifyFd(fd);
        encerra();
        return;
    }
    cheio += n;
    for (i = 0; i + 8 <= cheio; i += 8)
        trataEvento(buffer + i);
    cheio -= i;
    memmove(buffer, buffer + i, cheio);
}

static Bool
paginaCriaRecursos(ScreenPtr pScreen)
{
    pScreen->CreateScreenResources = criaRecursos;
    if (!pScreen->CreateScreenResources(pScreen))
        return FALSE;
    dano = DamageCreate(NULL, NULL, DamageReportNone, TRUE, pScreen, NULL);
    if (!dano)
        return FALSE;
    DamageRegister(&pScreen->GetScreenPixmap(pScreen)->drawable, dano);
    return TRUE;
}

/* Guarda os canais da página antes que alguém escreva mensagens em stdout ou
 * que o xkbcomp os herde. */
void
paginaInicia(void)
{
    int nulo;

    if (saida >= 0)
        return;
    entrada = fcntl(0, F_DUPFD_CLOEXEC, 10);
    saida = fcntl(1, F_DUPFD_CLOEXEC, 10);
    nulo = open("/dev/null", O_RDONLY);
    if (entrada < 0 || saida < 0 || nulo < 0)
        FatalError("pagina: %s\n", strerror(errno));
    dup2(nulo, 0);
    close(nulo);
    dup2(2, 1);
}

Bool
paginaIniciaTela(ScreenPtr pScreen)
{
    if (pScreen->myNum != 0)
        return TRUE;
    criaRecursos = pScreen->CreateScreenResources;
    pScreen->CreateScreenResources = paginaCriaRecursos;
    return RegisterBlockAndWakeupHandlers(antesDeEsperar, depoisDeEsperar,
                                          pScreen);
}

void
paginaIniciaEntrada(void)
{
    SetNotifyFd(entrada, leEntrada, X_NOTIFY_READ, NULL);
}
