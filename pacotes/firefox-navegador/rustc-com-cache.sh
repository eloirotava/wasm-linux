#!/usr/bin/env bash
# O sccache já ficou parado para sempre no geckoservo. Com limite de tempo, a
# compilação segue sem ele.
case " $* " in *" --crate-name geckoservo "* | *" --crate-name gkrust "* | *" --crate-name wgpu_core "*) exec "$@" ;; esac
timeout --foreground 480 sccache "$@"
fim=$?
[ $fim = 124 ] || exit $fim
echo "sccache parou; compilando sem ele" >&2
exec "$@"
