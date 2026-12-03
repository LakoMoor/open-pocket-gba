import vm from "node:vm";
import fs from "node:fs/promises";
import assert from "node:assert/strict";
const picture=Buffer.alloc(240*160*2);
for(let y=0;y<160;y++)for(let x=0;x<240;x++)picture.writeUInt16LE((x>>4)+(y<<5),2*(240*y+x));
const encoded=[];
for(let y=0;y<160;y++){
  encoded.push(71,66,65,49,y);
  for(let x=0;x<240;){
    const val=picture.readUInt16LE(2*(y*240+x));
    let end=x+1;
    while(end<240 && picture.readUInt16LE(2*(y*240+end))===val)end++;
    encoded.push(end-x,val&255,val>>8); x=end;
  }
}
encoded.push(71,66,83,49,32,...new Array(32).fill(128),71,66,70,49);
function element(){return {append(){},classList:{toggle(){},remove(){}},addEventListener(){}};}
const nodes=new Map();
const doc={querySelector(q){if(!nodes.has(q))nodes.set(q,element());return nodes.get(q);},createElement:element};
let frame,rows=0,cursor=0;
doc.querySelector("canvas").getContext=()=>({createImageData(){frame={data:new Uint8Array(240*160*4)};return frame;},putImageData(){rows++;},clearRect(){}});
const writes=[];
const reader={async read(){const a=cursor;cursor=Math.min(encoded.length,cursor+83);return a===cursor?{done:true}:{value:Uint8Array.from(encoded.slice(a,cursor))};},releaseLock(){}};
const port={async open(o){assert.equal(o.baudRate,115200);},async close(){},readable:{getReader:()=>reader},writable:{getWriter:()=>({async write(v){writes.push(Buffer.from(v).toString());},releaseLock(){}})}};
const box={document:doc,navigator:{serial:{requestPort:async()=>port}},window:element(),setTimeout:()=>1,clearTimeout(){},setInterval:()=>1,clearInterval(){},TextEncoder,Uint8Array};
vm.runInNewContext(await fs.readFile("web/studio.js","utf8"),box);await doc.querySelector("#connect").onclick();
assert.equal(rows,1);assert.ok(writes.includes("0~J"));assert.equal(doc.querySelector("#save").disabled,false);
for(let i=0;i<240*160;i++){const val=picture.readUInt16LE(i*2);for(let c=0;c<3;c++){let v=val>>(c*5)&31;assert.equal(frame.data[i*4+c],v<<3|v>>2);}}
console.log("Studio decoded 38,400 pixels across arbitrary read boundaries");
