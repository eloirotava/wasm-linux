// Abre a página e segue PASSOS, um JSON de [ação, argumentos…]: tela, espera,
// clica, arrasta, digita, tecla, roda, confere, terminal, mostra, visivel, recarrega e foto. Uma exceção na página ou
// um "confere" que não bate reprova. Uso: node tela.mjs URL [segundos]; fotos em ./fotos.
import { spawn } from "node:child_process";
import { mkdirSync, mkdtempSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
const T="fotos", PORTA=9378;
mkdirSync(T,{recursive:true});
const c=spawn(process.env.NAVEGADOR??"google-chrome",["--headless=new","--no-sandbox","--disable-gpu","--disable-dev-shm-usage",`--user-data-dir=${mkdtempSync(tmpdir()+"/tela-")}`,`--remote-debugging-port=${PORTA}`,"--window-size=1000,644","about:blank"],{stdio:"ignore",detached:true});
const fim=(n)=>{try{process.kill(-c.pid,"SIGKILL")}catch{};process.exit(n)};
const zz=(ms)=>new Promise(r=>setTimeout(r,ms));
let alvo;for(let i=0;i<60&&!alvo;i++){await zz(500);try{alvo=(await(await fetch(`http://127.0.0.1:${PORTA}/json`)).json()).find(x=>x.type==="page")}catch{}}
let excecoes=0;const ws=new WebSocket(alvo.webSocketDebuggerUrl);await new Promise(r=>ws.onopen=r);
let id=0;const p=new Map();
ws.onmessage=(m)=>{const d=JSON.parse(m.data);if(d.id)p.get(d.id)?.(d.result);else if(d.method==="Target.attachedToTarget")escuta(d.params.sessionId);else if(d.method==="Runtime.exceptionThrown")excecoes++,console.log("EXC",JSON.stringify(d.params.exceptionDetails).slice(0,900));else if(d.method==="Runtime.consoleAPICalled")console.log("CONSOLE",d.params.args.map(a=>a.value??a.description).join(" ").slice(0,6000))};
const cmd=(method,params={},sessionId)=>new Promise(r=>{p.set(++id,r);ws.send(JSON.stringify({id,method,params,sessionId}))});
// Cada processo da máquina é um worker, e a pilha de quem cai só sai no console dele.
const escuta=(sessao)=>{cmd("Runtime.enable",{},sessao);cmd("Target.setAutoAttach",{autoAttach:true,waitForDebuggerOnStart:false,flatten:true},sessao)};
const js=async(e)=>(await cmd("Runtime.evaluate",{expression:e,awaitPromise:true,returnByValue:true}))?.result?.value;
const term=()=>js(`(()=>{const b=window.terminal?.buffer.active;if(!b)return"";let s="";for(let i=0;i<b.length;i++)s+=b.getLine(i).translateToString(true)+"\\n";return s.trimEnd()})()`);
const foto=async(n)=>{const r=await cmd("Page.captureScreenshot");writeFileSync(`${T}/${n}.png`,Buffer.from(r.data,"base64"))};
const t0=Date.now(),t=()=>((Date.now()-t0)/1000).toFixed(1)+"s";
setTimeout(async()=>{console.log("TEMPO ESGOTADO",await js("document.getElementById('estado').textContent"),(await term()).slice(-3000));await foto("esgotado");fim(2)},Number(process.argv[3]??85)*1000);
escuta();await cmd("Page.enable");await cmd("Emulation.setTimezoneOverride",{timezoneId:"America/Sao_Paulo"});await cmd("Emulation.setDeviceMetricsOverride",{width:1000,height:700,deviceScaleFactor:1,mobile:false});await cmd("Page.navigate",{url:process.argv[2]});
const ate=async(e)=>{while(!await js(e))await zz(300)};
await ate("!!window.linux && !document.getElementById('alternar').disabled");console.log("LIGADA",t());
const mouse=(type,x,y,button="none")=>cmd("Input.dispatchMouseEvent",{type,x,y,button,clickCount:type==="mouseMoved"?0:1});
const clica=async(x,y,b="left")=>{await mouse("mouseMoved",x,y);await zz(150);await mouse("mousePressed",x,y,b);await zz(80);await mouse("mouseReleased",x,y,b)};
for(const [a,...r] of JSON.parse(process.env.PASSOS)){
  if(a==="tela"){await js("document.getElementById('alternar').click()");await ate("document.querySelector('#tela canvas').dataset.quadros>0 || document.getElementById('tela').hidden");}
  if(a==="espera")await zz(r[0]);
  if(a==="clica")await clica(...r);
  if(a==="digita")for(const ch of r[0]){const k=ch===" "?["Space"," "]:ch==="\n"?["Enter","Enter"]:/[a-z]/.test(ch)?["Key"+ch.toUpperCase(),ch]:/[0-9]/.test(ch)?["Digit"+ch,ch]:ch==="-"?["Minus","-"]:ch==="."?["Period","."]:ch==="/"?["IntlRo","/"]:["Unidentified",ch];await cmd("Input.dispatchKeyEvent",{type:"keyDown",code:k[0],key:k[1]});await cmd("Input.dispatchKeyEvent",{type:"keyUp",code:k[0],key:k[1]});await zz(40)}
  if(a==="roda")console.log("$",r[0],"\n"+await js(`linux.run(["sh","-c",${JSON.stringify(r[0])}]).then(r=>new TextDecoder().decode(r.stdout)+new TextDecoder().decode(r.stderr))`));
  if(a==="arrasta"){const [x1,y1,x2,y2]=r;await mouse("mouseMoved",x1,y1);await zz(100);await mouse("mousePressed",x1,y1,"left");for(let i=1;i<=10;i++){await mouse("mouseMoved",x1+(x2-x1)*i/10,y1+(y2-y1)*i/10,"left");await zz(40)}await mouse("mouseReleased",x2,y2,"left")}
  if(a==="tecla"){const teclas=r.map((code)=>({code,key:"Unidentified"}));for(const k of teclas)await cmd("Input.dispatchKeyEvent",{type:"keyDown",...k});for(const k of teclas.reverse())await cmd("Input.dispatchKeyEvent",{type:"keyUp",...k});await zz(40)}
  if(a==="confere"){const saida=await js(`linux.run(["sh","-c",${JSON.stringify(r[0])}]).then(r=>new TextDecoder().decode(r.stdout)+new TextDecoder().decode(r.stderr))`);if(!new RegExp(r[1]).test(saida)){console.log("FALHOU",r[0],"esperava",r[1],"veio",JSON.stringify(saida));await foto("falhou");fim(1)}}
  if(a==="visivel"){const q=`document.getElementById("tela").hidden!==${r[0]==="tela"}`;for(let i=0;i<200&&!await js(q);i++)await zz(200);if(!await js(q)){console.log("FALHOU: não está em",r[0]);await foto("falhou");fim(1)}}
  if(a==="recarrega"){await js("window.linux=undefined;location.reload()");await zz(1500);await ate("!!window.linux && !document.getElementById('alternar').disabled")}
  if(a==="terminal")await js(`terminal.input(${JSON.stringify(r[0])})`);
  if(a==="mostra"){let v;for(let i=0;i<40&&!(v=new RegExp(r[0]).test(await term()));i++)await zz(250);if(!v){console.log("FALHOU o terminal não mostrou",r[0],"e sim",await term());await foto("falhou");fim(1)}}
  if(a==="foto")await foto(r[0]);
  console.log("OK",a,r.join(" ").slice(0,60).trim(),t(),await js("document.getElementById('estado').textContent"));
}
console.log(excecoes?"FALHOU: exceção na página":"PASSOU");fim(excecoes?1:0);
