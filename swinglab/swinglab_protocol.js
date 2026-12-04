/* AI-assisted OpenAI Codex, 2026-12-02. Strict, testable UART protocol adapter. */
(function(root,factory){ const api=factory(); if(typeof module==='object'&&module.exports)module.exports=api;else root.SwingProtocol=api; })(typeof globalThis!=='undefined'?globalThis:this,()=>{
  function decodeStatus(v){return {stage:v>>>29,phase:(v>>>26)&7,valid:(v>>>25)&1,ready:(v>>>24)&1,shot_ok:(v>>>23)&1,z_armed:(v>>>22)&1,forward_axis:(v>>>20)&3,forward_negative:(v>>>19)&1,power:(v>>>13)&63,spin:(v>>>10)&7,strength:(v>>>8)&3};}
  function parse(line){
    const p=line.trim().split(','); let v,s;
    if(p[0]==='H'||p[0]==='N'){
      const hex=p[0]==='H';
      if(!(p.length===9||(hex&&p.length===11))) return null;
      const re=hex?/^[0-9a-fA-F]{1,8}$/:/^\d{1,10}$/;
      if(!p.slice(1).every(x=>re.test(x)))return null;
      v=p.slice(1).map(x=>parseInt(x,hex?16:10));
      if(v[0]>0xffffffff||v.slice(1,4).some(x=>x>1023)||v.slice(4,6).some(x=>x>255)||v.slice(6,8).some(x=>x>1))return null;
      s={tick:v[0],ax:v[1],ay:v[2],az:v[3],jx:v[4],jy:v[5],c:v[6],z:v[7],protocol:hex?'H':'N',expectedHz:200,unitMs:1,modulus:4294967296};
      if(v.length===10){if(v[9]>65535)return null;s.status=v[8];s.fpga=decodeStatus(v[8]);s.errors=v[9];if(!s.fpga.valid)return null;}
    }else if(p.length===16&&p.every(x=>/^[0-9a-fA-F]{4}$/.test(x))){
      v=p.map(x=>parseInt(x,16));
      if(!(v[7]&4)||v.slice(1,4).some(x=>x>1023)||v[4]>3)return null;
      s={tick:v[0],ax:v[1],ay:v[2],az:v[3],jx:null,jy:null,c:(v[4]>>1)&1,z:v[4]&1,protocol:'Rev6',expectedHz:60,unitMs:1000/60,modulus:65536,errors:v[15]>>>2,
        fpga:{stage:v[5],phase:v[6],valid:1,ready:(v[7]>>1)&1,shot_ok:v[7]&1,forward_axis:v[8],forward_negative:v[9],forward_accel:v[10]>=32768?v[10]-65536:v[10],forward_velocity:v[11]>=32768?v[11]-65536:v[11],power:v[12],spin:v[13],strength:v[14],z_armed:v[15]&1}};
    }else return null;
    // Rev5/6 fault signature: do not treat an all-ones read as an actual release.
    if(s.ax===1023&&s.ay===1023&&s.az===1023&&!s.c&&!s.z)return null;
    return s;
  }
  class Stream {
    constructor(){this.reset();}
    reset(){this.buffer='';this.last=null;this.elapsed=0;this.rejected=0;}
    sample(line){const s=parse(line);if(!s){this.rejected++;return null;}
      let discontinuity=!this.last||s.protocol!==this.last.protocol;
      if(!discontinuity){let delta=s.tick-this.last.tick;
        if(delta< -s.modulus/2)delta+=s.modulus;
        else if(delta<0||delta>s.modulus/2)discontinuity=true;
        if(!discontinuity){if(delta===0){this.rejected++;return null;}this.elapsed+=delta*s.unitMs;if(delta*s.unitMs>250)discontinuity=true;}
      }
      if(discontinuity)this.elapsed=s.tick*s.unitMs;
      this.last=s;s.t=this.elapsed;s.discontinuity=discontinuity;return s;
    }
    push(text){this.buffer+=text;const out=[];let i;
      while((i=this.buffer.indexOf('\n'))>=0){const l=this.buffer.slice(0,i);this.buffer=this.buffer.slice(i+1);const s=this.sample(l);if(s)out.push(s);}
      if(this.buffer.length>512){this.buffer='';this.rejected++;}return out;
    }
  }
  const csvCell=x=>x==null?'':'"'+String(x).replace(/"/g,'""')+'"';
  return {parse,decodeStatus,Stream,csvCell};
});
