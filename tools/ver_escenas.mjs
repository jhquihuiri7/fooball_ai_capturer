// Dibuja las escenas de bienvenida (lib/src/onboarding/escenas.dart) sin Flutter, para verlas
// mientras se hacen: node tools/ver_escenas.mjs > escenas.html
// Traduce el mismo código, no una copia. Lo que manda sigue siendo la app.
import { readFileSync } from 'node:fs';
const leer = (f) => readFileSync(new URL('../' + f, import.meta.url), 'utf8');
const colores = Object.fromEntries([...leer('lib/src/theme/zero_colors.dart')
  .matchAll(/static const Color (\w+) = Color\(0x(..)(......)\)/g)]
  .map(([, n, a, rgb]) => [n, [parseInt(rgb.slice(0, 2), 16), parseInt(rgb.slice(2, 4), 16), parseInt(rgb.slice(4), 16), parseInt(a, 16) / 255]]));
const js = leer('lib/src/onboarding/escenas.dart')
  .replace(/^(library|import).*$/gm, '')
  .replace(/<double>\[/g, '[')
  .replace(/^(?:void|double) (\w+)\(([^)]*)\)/gm, (_, n, a) => `function ${n}(${a.replace(/(Pincel|double|int) /g, '')})`)
  .replace(/^(function .*\)) => ([^;]*);/gm, '$1 { return $2; }')
  .replace(/final double /g, 'const ').replace(/\bint i\b/g, 'let i');
const fuente = readFileSync(new URL('../assets/fonts/Archivo-Bold.ttf', import.meta.url)).toString('base64');
console.log(`<!doctype html><meta charset=utf-8><style>@font-face{font-family:Archivo;src:url(data:font/ttf;base64,${fuente})}
body{margin:0;background:#12181A;display:flex;flex-wrap:wrap}</style><body><script>
const ZeroColors=${JSON.stringify(colores)};
const tramo=(t,a,b)=>{const x=Math.min(1,Math.max(0,(t-a)/(b-a)));return x*x*(3-2*x)};
const entre=(a,b,k)=>a+(b-a)*k, seno=v=>Math.sin(v*2*Math.PI), coseno=v=>Math.cos(v*2*Math.PI);
class Pincel{constructor(c){this.c=c;this.a=[1];c.lineCap=c.lineJoin='round'}
get A(){return this.a[this.a.length-1]} k(c){return 'rgba('+c.slice(0,3)+','+c[3]*this.A+')'}
f(c){this.c.fillStyle=this.k(c);this.c.fill()} s(c,w){this.c.strokeStyle=this.k(c);this.c.lineWidth=w;this.c.stroke()}
mete(x,y,g,e,a){const c=this.c;c.save();c.translate(x,y);c.rotate(g);c.scale(e,e);this.a.push(this.A*Math.min(1,Math.max(0,a)))}
saca(){this.c.restore();this.a.pop()}
b(x,y,w,h,r){this.c.beginPath();this.c.roundRect(x-w/2,y-h/2,w,h,r)}
recorta(x,y,w,h,r){this.c.save();this.b(x,y,w,h,r);this.c.clip();this.a.push(this.A)}
caja(x,y,w,h,r,c){this.b(x,y,w,h,r);this.f(c)} marco(x,y,w,h,r,c,g){this.b(x,y,w,h,r);this.s(c,g)}
o(x,y,r){this.c.beginPath();this.c.arc(x,y,r,0,7)} punto(x,y,r,c){this.o(x,y,r);this.f(c)} anillo(x,y,r,c,w){this.o(x,y,r);this.s(c,w)}
l(v){this.c.beginPath();this.c.moveTo(v[0],v[1]);for(let i=2;i<v.length;i+=2)this.c.lineTo(v[i],v[i+1])}
linea(v,c,w){this.l(v);this.s(c,w)} zona(v,c){this.l(v);this.c.closePath();this.f(c)}
texto(s,x,y,z,c){const g=this.c;g.font=z+'px Archivo';g.textAlign='center';g.textBaseline='middle';g.fillStyle=this.k(c);g.fillText(s,x,y+z*.06)}}
${js}
const escenas=[escenaDos,escenaJuntar,escenaSigue,escenaVivo];
const lienzos=escenas.map(()=>{const c=document.createElement('canvas');c.width=c.height=640;document.body.append(c);return c});
function pinta(t){lienzos.forEach((l,i)=>{const c=l.getContext('2d');c.setTransform(1,0,0,1,0,0);c.clearRect(0,0,640,640);c.setTransform(2,0,0,2,320,320);escenas[i](new Pincel(c),t)})}
</script>`);
