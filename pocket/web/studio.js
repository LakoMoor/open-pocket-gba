const canvas = document.querySelector("canvas");
const context = canvas.getContext("2d");
const frame = context.createImageData(240, 160);
const status = document.querySelector("#status");
const connect = document.querySelector("#connect");
const save = document.querySelector("#save");
const encoder = new TextEncoder();
const keys = new Map(Object.entries({
  ArrowUp:"U", ArrowDown:"D", ArrowLeft:"L", ArrowRight:"R", KeyX:"A", KeyZ:"B",
  KeyQ:"Q", KeyE:"E", Enter:"T", ShiftLeft:"S", KeyM:"M", F2:"X"
}));
const held = new Set();
const buttons = new Map();
let port, reader, writer, lease, closing = false;
function send(text) {
  if (writer && !closing) writer.write(encoder.encode(text)).catch(error => {status.textContent = error.message;});
}
function key(symbol, down) {
  if (!writer || held.has(symbol) === down) return;
  if (down) held.add(symbol); else held.delete(symbol);
  buttons.get(symbol)?.classList.toggle("active", down);
  send(down ? symbol : symbol.toLowerCase());
}
function release() {
  held.clear();
  for (const button of buttons.values()) button.classList.remove("active");
  send("0");
}
for (const [label, symbol] of Object.entries({"↑":"U","↓":"D","←":"L","→":"R",A:"A",B:"B",L:"Q",R:"E",Start:"T",Select:"S","Меню":"M","Сброс":"X"})) {
  const button = document.createElement("button");
  button.textContent = label;
  button.onpointerdown = event => {button.setPointerCapture(event.pointerId); key(symbol,true);};
  button.onlostpointercapture = () => key(symbol,false);
  button.onkeydown = event => {if (event.code === "Space") {event.preventDefault();key(symbol,true);}};
  button.onkeyup = event => {if (event.code === "Space") {event.preventDefault();key(symbol,false);}};
  buttons.set(symbol,button);
  document.querySelector("#keys").append(button);
}
for (const event of ["keydown","keyup"]) window.addEventListener(event, e => {
  const symbol = keys.get(e.code);
  if (!writer || !symbol || e.ctrlKey || e.metaKey || e.altKey) return;
  e.preventDefault(); key(symbol,event === "keydown");
});
window.addEventListener("blur",release);
async function readFrames() {
  let pending = new Uint8Array(), expected = 0, count = 0;
  while (!closing) {
    const {value,done} = await reader.read();
    if (done) break;
    const bytes = new Uint8Array(pending.length+value.length);
    bytes.set(pending); bytes.set(value,pending.length);
    let pos = 0;
    while (bytes.length-pos >= 5) {
      if (bytes[pos]!==71 || bytes[pos+1]!==66 || bytes[pos+2]!==65 || bytes[pos+3]!==49 || bytes[pos+4]>=160) {pos++;continue;}
      const row = bytes[pos+4];
      let cursor=pos+5, x=0;
      while (cursor+3<=bytes.length && x<240) {
        const run=bytes[cursor];
        if(!run || x+run>240){x=241;break;}
        x+=run;cursor+=3;
      }
      if(x>240){pos++;expected=160;continue;}
      if(x<240) break;
      if(row===0) expected=0;
      if(row===expected){
        let index=row*240*4;
        for(let i=pos+5;i<cursor;i+=3){
          const pixel=bytes[i+1]|bytes[i+2]<<8;
          const rgb=[0,5,10].map(shift=>{const v=pixel>>shift&31;return v<<3|v>>2;});
          for(let n=0;n<bytes[i];n++){for(const v of rgb)frame.data[index++]=v;frame.data[index++]=255;}
        }
        context.putImageData(frame,0,0,0,row,240,1);
        expected++;
        if(expected===160){send("V");save.disabled=false;status.textContent=`USB подключён · кадров получено: ${++count}`;}
      }
      pos=cursor;
    }
    pending=bytes.slice(pos);
  }
}
async function start() {
  let failure="";
  connect.disabled=true;
  try {
    port=await navigator.serial.requestPort();
    await port.open({baudRate:115200,bufferSize:65536});
    writer=port.writable.getWriter(); reader=port.readable.getReader(); closing=false;
    save.disabled=true; context.clearRect(0,0,240,160);
    connect.textContent="Отключить";connect.disabled=false;
    status.textContent="Ожидание кадра FPGA…"; send("0~V");
    lease=setInterval(()=>send("~V"),1500);
    await readFrames();
  } catch(error) {failure=error.message;} finally {
    clearInterval(lease); release();
    if(writer){try {await writer.write(encoder.encode("0"));}catch{} writer.releaseLock();}
    reader?.releaseLock(); writer=reader=null;
    try{await port?.close();}catch{} port=null;
    closing=false;connect.textContent="Подключить USB"; connect.disabled=false;
    status.textContent=failure || "USB отключён";
  }
}
connect.onclick=async()=>{if(reader){closing=true;connect.disabled=true;await reader.cancel();}else await start();};
save.onclick=()=>{const link=document.createElement("a");link.download="open-pocket-gba.png";link.href=canvas.toDataURL();link.click();};
if(!navigator.serial){connect.disabled=true;status.textContent="Откройте Studio в настольном Chrome или Edge через localhost или HTTPS.";}

if ("serviceWorker" in navigator) navigator.serviceWorker.register("./sw.js").catch(()=>{});
