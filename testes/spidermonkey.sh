#!/bin/busybox sh
# O motor de JavaScript do Firefox, rodando na máquina.
export PATH=/bin:/sbin:/usr/bin:/usr/sbin
falha() { echo "vm test guest failure: $*"; exit 1; }
mkdir -p /proc && mount -t proc proc /proc
cd /tmp || falha cd
ls -l /bin/js
[ "$(js -e 'print([1,2,3].map(x => x * 14).join())')" = 14,28,42 ] || falha "conta simples"
cat >moderno.js <<'JS'
class Ponto { #x; constructor(x) { this.#x = x; } get x() { return this.#x; } }
const confere = (nome, ok) => { if (!ok) throw new Error(nome); print("ok " + nome); };
confere("classe", new Ponto(7).x === 7);
confere("regex", "2026-12-23".match(/(?<ano>\d{4})-(?<mes>\d\d)/).groups.mes === "12");
confere("bigint", 2n ** 100n === 1267650600228229401496703205376n);
confere("gerador", [...(function* () { yield 1; yield 2; })()].length === 2);
confere("json", JSON.stringify({ a: [1, { b: null }] }) === '{"a":[1,{"b":null}]}');
let fundo = 0; const cai = () => { fundo++; cai(); };
try { cai(); } catch (e) { confere("pilha cheia vira exceção", e instanceof InternalError && fundo > 500); }
let lixo = []; for (let i = 0; i < 3e5; i++) { lixo.push({ i, s: "x" + i }); if (i % 1e5 === 0) lixo = []; }
gc(); confere("coletor de lixo", lixo.length > 0);
let depois = false; Promise.resolve().then(() => { depois = true; }); drainJobQueue();
confere("promessa", depois);
const f = (n) => (n < 2 ? n : f(n - 1) + f(n - 2));
let t = dateNow(); f(25); print("TEMPO fib(25) " + (dateNow() - t).toFixed(0) + " ms");
JS
js moderno.js || falha "moderno.js saiu com $?"
echo "::vm-test::pass"
