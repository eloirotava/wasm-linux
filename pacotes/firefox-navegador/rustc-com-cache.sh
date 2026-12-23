#!/usr/bin/env bash
# O sccache já ficou parado para sempre no geckoservo. Com limite de tempo, a
# compilação segue sem ele.
case " $* " in *" --crate-name geckoservo "* | *" --crate-name gkrust "*) exec "$@" ;; esac
[ -e /tmp/sccache-travou ] && exec "$@"
timeout --foreground 1200 sccache "$@"
fim=$?
[ $fim = 124 ] || exit $fim
touch /tmp/sccache-travou
echo "sccache parou; compilando sem ele" >&2
exec "$@"
