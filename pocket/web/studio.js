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
const sound=document.querySelector("#sound");
const rateSelect=document.querySelector("#rate");
let audioContext, playAt=0, muted=false, streamRate=115200;
sound.onclick=async()=>{
  muted=!muted;sound.textContent=muted ? "Включить звук" : "Выключить звук";
  if(audioContext) await (muted ? audioContext.suspend() : audioContext.resume());
};
function playSamples(bytes){
  if(muted || !audioContext || audioContext.state!=="running") return;
  const rate=streamRate===115200 ? 4000 : 16000;
  const sample=audioContext.createBuffer(1,bytes.length,rate===4000 ? 8000 : rate);
  // Web Audio implementations may reject buffers below 8 kHz.
  const values=sample.getChannelData(0);
  for(let i=0;i<bytes.length;i++) values[i]=(bytes[i]-128)/128;
  const source=audioContext.createBufferSource();source.buffer=sample;
  source.playbackRate.value=rate/sample.sampleRate;source.connect(audioContext.destination);
  if(playAt<audioContext.currentTime || playAt>audioContext.currentTime+.25) playAt=audioContext.currentTime+.04;
  source.start(playAt);playAt+=bytes.length/rate;
}
let delta=false, receivedPacket=false;
async function readFrames() {
  let pending=new Uint8Array(), expected=0, rows=new Set(), frames=0, stamp=Date.now();
  function present(){
    context.putImageData(frame,0,0);save.disabled=false;frames++;
    const now=Date.now();
    if(now-stamp>=1000){status.textContent=`USB · ${streamRate/1000} кбод · ${(1000*frames/(now-stamp)).toFixed(1)} FPS`;stamp=now;frames=0;}
  }
  while(!closing){
    const {value,done}=await reader.read();if(done) break;
    const bytes=new Uint8Array(pending.length+value.length);
    bytes.set(pending);bytes.set(value,pending.length);let pos=0;
    while(bytes.length-pos>=4){
      if(bytes[pos]!==71 || bytes[pos+1]!==66 || bytes[pos+3]!==49){pos++;continue;}
      const kind=bytes[pos+2];
      if(kind===70 && delta){if(rows.size===160)present();receivedPacket=true;pos+=4;continue;}
      if(bytes.length-pos<5) break;
      if(kind===83 && delta && bytes[pos+4]===32){
        if(bytes.length-pos<37) break;
        receivedPacket=true;playSamples(bytes.subarray(pos+5,pos+37));pos+=37;continue;
      }
      const row=bytes[pos+4];if(kind!==65 || row>=160){pos++;continue;}
      let cursor=pos+5,x=0;
      while(cursor+3<=bytes.length && x<240){
        const run=bytes[cursor];if(!run || x+run>240){x=241;break;}x+=run;cursor+=3;
      }
      if(x>240){pos++;expected=160;continue;}if(x<240)break;
      if(row===0)expected=0;
      if(delta || row===expected){
        let index=row*240*4;
        for(let i=pos+5;i<cursor;i+=3){
          const pixel=bytes[i+1]|bytes[i+2]<<8;
          const rgb=[0,5,10].map(shift=>{const v=pixel>>shift&31;return v<<3|v>>2;});
          for(let n=0;n<bytes[i];n++){for(const v of rgb)frame.data[index++]=v;frame.data[index++]=255;}
        }
        rows.add(row);receivedPacket=true;expected=row+1;
        if(!delta && expected===160){present();send("V");}
      }
      pos=cursor;
    }
    pending=bytes.slice(pos);
  }
}
async function start(){
  let failure="",fallback;
  connect.disabled=true;rateSelect.disabled=true;
  try{
    port=await navigator.serial.requestPort();
    if(window.AudioContext){audioContext=new AudioContext();if(!muted)await audioContext.resume();}
    await port.open({baudRate:115200,bufferSize:65536});
    streamRate=115200;
    if(rateSelect.value==="1500000"){
      const setup=port.writable.getWriter();
      try{await setup.write(encoder.encode("0W"));}finally{setup.releaseLock();}
      await new Promise(resolve=>setTimeout(resolve,150));
      await port.close();
      await port.open({baudRate:1500000,bufferSize:65536});streamRate=1500000;
    }
    writer=port.writable.getWriter();reader=port.readable.getReader();closing=false;
    save.disabled=true;context.clearRect(0,0,240,160);delta=true;receivedPacket=false;
    connect.textContent="Отключить";connect.disabled=false;status.textContent="Ожидание кадра FPGA…";
    send("0~J");playAt=0;
    fallback=setTimeout(()=>{
      if(receivedPacket)return;
      if(streamRate===115200){delta=false;send("V");}
      else {failure="Мост не ответил на 1,5 Мбод. Выберите совместимую скорость и подключитесь снова.";closing=true;reader?.cancel();}
    },1600);
    lease=setInterval(()=>send(delta ? "~" : "~V"),650);
    await readFrames();
  }catch(error){failure=error.message;}finally{
    clearTimeout(fallback);clearInterval(lease);release();
    if(writer){try{await writer.write(encoder.encode("0!"));}catch{}writer.releaseLock();}
    reader?.releaseLock();reader=writer=null;
    try{await port?.close();}catch{}port=null;
    if(audioContext)await audioContext.close();audioContext=null;
    closing=false;connect.textContent="Подключить USB";connect.disabled=false;rateSelect.disabled=false;
    status.textContent=failure || "USB отключён";
  }
}
connect.onclick=async()=>{if(reader){closing=true;connect.disabled=true;await reader.cancel();}else await start();};
save.onclick=()=>{const link=document.createElement("a");link.download="open-pocket-gba.png";link.href=canvas.toDataURL();link.click();};
if(!navigator.serial){connect.disabled=true;status.textContent="Откройте Studio в настольном Chrome или Edge через localhost или HTTPS.";}

if ("serviceWorker" in navigator) navigator.serviceWorker.register("./sw.js").catch(()=>{});
