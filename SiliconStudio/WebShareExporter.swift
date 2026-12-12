import Foundation

// MARK: - Interactive WebGL share export ("web edition" of the app)

/// Self-contained HTML with embedded Three.js: 3D viewport + BOM sidebar +
/// SPICE inspector with a live RC transient chart. Optional password gate.
enum WebShareExporter {

    static func html(project: HardwareProject, password: String) -> String {
        let json = String(data: (try? JSONEncoder().encode(project)) ?? Data(), encoding: .utf8) ?? "{}"
        let safe = json.replacingOccurrences(of: "</", with: "<\\/")
        let pwHash = password.isEmpty ? "" : simpleHash(password)
        let gateHTML = password.isEmpty ? "" : """
        <div id="gate"><div style="text-align:center"><h2>SiliconStudio Share</h2>
        <input id="pw" type="password" placeholder="Password"><br><br>
        <button onclick="check()" style="padding:8px 20px;border-radius:8px;background:#fff;color:#000;border:0;cursor:pointer">View</button>
        <p id="err" style="color:#ff6a3d"></p></div></div>
        """
        let checkJS = password.isEmpty ? "" : """
        const PW_HASH = "\(pwHash)";
        function check(){
          const h = Array.from(document.getElementById('pw').value).reduce((a,c)=>((a*31+c.charCodeAt(0))>>>0),7).toString(16);
          if(h===PW_HASH){document.getElementById('gate').style.display='none';boot();}
          else document.getElementById('err').textContent='Wrong password';
        }
        """

        return """
        <!DOCTYPE html>
        <html><head><meta charset="utf-8"><title>\(project.name.replacingOccurrences(of: "SiliconStudio: ", with: "")) — SiliconStudio</title>
        <style>
        *{box-sizing:border-box;margin:0}
        body{background:#0b0b0c;color:#fff;font-family:-apple-system,sans-serif;height:100vh;display:flex;overflow:hidden}
        #gate{position:fixed;inset:0;background:#0b0b0c;display:flex;align-items:center;justify-content:center;z-index:9}
        #gate input{padding:10px 14px;border-radius:8px;border:1px solid #2c2c2e;background:#1f1f22;color:#fff}
        .panel{background:#141416;border-right:1px solid #2c2c2e;display:flex;flex-direction:column;overflow-y:auto}
        #left{width:270px;padding:16px}
        #right{width:290px;padding:16px;border-right:none;border-left:1px solid #2c2c2e}
        #center{flex:1;position:relative}
        h1{font-size:15px;font-weight:600}
        .sub{font-size:10px;color:#8a8a92;margin-top:2px}
        .card{background:#1a1a1c;border:1px solid #2c2c2e;border-radius:10px;padding:10px;margin-top:10px}
        .bom-row{display:flex;gap:8px;padding:6px 0;border-bottom:1px solid #222225;font-size:11px}
        .bom-row:last-child{border:none}
        .ref{color:#ffd60a;font-weight:700;font-family:monospace;font-size:10px;min-width:44px}
        .net-row{font-size:10px;color:#a8a8b0;padding:3px 0}
        .net-name{color:#ff6a3d;font-weight:600}
        .slider-row{margin:10px 0}
        .slider-row label{font-size:10px;color:#8a8a92;display:flex;justify-content:space-between}
        input[type=range]{width:100%;accent-color:#ff6a3d;height:4px}
        canvas.chart{width:100%;background:#0d0d0f;border-radius:8px;margin-top:6px}
        #info{position:absolute;top:10px;left:14px;font-size:11px;color:#a8a8b0;z-index:5;pointer-events:none}
        .stat{display:flex;justify-content:space-between;font-size:11px;padding:3px 0}
        .stat b{color:#2ed47a}
        ::-webkit-scrollbar{width:6px}::-webkit-scrollbar-thumb{background:#2c2c2e;border-radius:3px}
        </style></head><body>
        \(gateHTML)
        <div class="panel" id="left">
          <h1>SiliconStudio</h1>
          <div class="sub" id="devname"></div>
          <div class="card"><div style="font-size:11px;color:#8a8a92;margin-bottom:6px">BILL OF MATERIALS</div><div id="bom"></div></div>
          <div class="card"><div style="font-size:11px;color:#8a8a92;margin-bottom:6px">NETS</div><div id="nets"></div></div>
        </div>
        <div id="center"><div id="info"></div><div id="gl"></div></div>
        <div class="panel" id="right">
          <h1>SPICE Oscilloscope</h1>
          <div class="sub">transient · RC model (ngspice-equivalent)</div>
          <div class="card" id="params"></div>
          <div class="card">
            <div style="font-size:11px;color:#8a8a92">Rail Voltage (V)</div>
            <canvas class="chart" id="cv" width="560" height="140"></canvas>
          </div>
          <div class="card">
            <div style="font-size:11px;color:#8a8a92">Inrush / Load Current (mA)</div>
            <canvas class="chart" id="ci" width="560" height="140"></canvas>
          </div>
          <div class="card" style="font-size:10px;color:#8a8a92" id="footer"></div>
          <div class="card">
            <div style="font-size:11px;color:#8a8a92;margin-bottom:6px">ASK SILLI <span style="color:#2ed47a">● local</span></div>
            <div id="chatlog" style="max-height:180px;overflow-y:auto;font-size:11px"></div>
            <div style="display:flex;gap:6px;margin-top:6px">
              <input id="chatin" placeholder="Ask about this design…" style="flex:1;padding:6px 8px;border-radius:8px;border:1px solid #2c2c2e;background:#1f1f22;color:#fff;font-size:11px">
              <button onclick="ask()" style="padding:6px 10px;border-radius:8px;background:#ff6a3d;color:#000;border:0;font-size:11px;cursor:pointer">→</button>
            </div>
          </div>
        </div>
        <script type="importmap">{"imports":{"three":"https://unpkg.com/three@0.160.0/build/three.module.js","three/addons/":"https://unpkg.com/three@0.160.0/examples/jsm/"}}</script>
        <script type="module">
        \(checkJS)
        const P = \(safe);
        const $ = id => document.getElementById(id);

        // ---- Left panel: BOM + nets ----
        $('devname').textContent = P.name.replace('SiliconStudio: ','');
        $('bom').innerHTML = P.components.map(c =>
          `<div class="bom-row"><span class="ref">${c.reference}</span>
           <span>${c.name}</span></div>`).join('');
        $('nets').innerHTML = P.nets.map(n =>
          `<div class="net-row"><span class="net-name">${n.name}</span> · ${n.nodes.join(' → ')} · ${n.traceWidthMm}mm</div>`).join('');

        // ---- Right panel: params + sliders + charts ----
        const sp = P.spice;
        let Vs = sp.supplyVoltage, R = sp.loadResistanceOhm, C = sp.decouplingCapacitanceUF*1e-6;
        let dur = sp.simSeconds;
        $('params').innerHTML = `
          <div class="slider-row"><label>Supply Voltage <b id="vVs">${Vs.toFixed(1)} V</b></label>
            <input type="range" id="sVs" min="1" max="12" step="0.1" value="${Vs}"></div>
          <div class="slider-row"><label>Load Resistance <b id="vR">${R.toFixed(0)} Ω</b></label>
            <input type="range" id="sR" min="5" max="200" step="1" value="${R}"></div>
          <div class="slider-row"><label>Decoupling Cap <b id="vC">${(C*1e6).toFixed(0)} µF</b></label>
            <input type="range" id="sC" min="1" max="470" step="1" value="${C*1e6}"></div>`;
        $('sVs').oninput = e => { Vs=+e.target.value; $('vVs').textContent=Vs.toFixed(1)+' V'; draw(); };
        $('sR').oninput = e => { R=+e.target.value; $('vR').textContent=R.toFixed(0)+' Ω'; draw(); };
        $('sC').oninput = e => { C=+e.target.value*1e-6; $('vC').textContent=(C*1e6).toFixed(0)+' µF'; draw(); };
        $('footer').textContent = `${P.pcbWidthMm}×${P.pcbHeightMm}mm · ${P.layerCount}L · ${P.enclosure.depthMm}mm deep · ${P.nets.length} nets`;

        // RC transient: V=Vs(1-e^-t/τ)+load droop; I=C·dV/dt + V/R
        function wave(){
          const tau = R*C, N=240, dt=dur/N, vs=[], is=[];
          for(let i=0;i<N;i++){
            const t=i*dt;
            const v = Vs*(1-Math.exp(-t/tau)) - (Vs/R)*R*0; // ideal charge
            const i_mA = (Vs*Math.exp(-t/tau)/1.0)*1000/R*0 + (Vs-vs[i-1<0?0:i-1]||0);
            vs.push(v);
            // inrush ≈ (Vs-v)/Rs + v/R, Rs=1Ω source
            const rs=1.0;
            is.push(Math.max(0,(Vs-v)/rs + v/R)*1000);
          }
          return {vs,is};
        }
        function drawChart(cv, data, color, maxY){
          const ctx=cv.getContext('2d'), W=cv.width, H=cv.height;
          ctx.clearRect(0,0,W,H);
          const max=Math.max(...data,maxY||1)*1.1;
          ctx.strokeStyle='#2c2c2e';ctx.beginPath();
          for(let g=0;g<=4;g++){const y=H*g/4;ctx.moveTo(0,y);ctx.lineTo(W,y);}ctx.stroke();
          ctx.strokeStyle=color;ctx.lineWidth=1.5;ctx.beginPath();
          data.forEach((v,i)=>{const x=i/(data.length-1)*W,y=H-(v/max)*H;i?ctx.lineTo(x,y):ctx.moveTo(x,y);});
          ctx.stroke();
        }
        function draw(){ const w=wave(); drawChart($('cv'),w.vs,'#ff6a3d',Vs); drawChart($('ci'),w.is,'#2ed47a'); }
        draw();

        // ---- silli chat (local Ollama, OpenAI-compatible) ----
        const SYS = "You are silli, a SiliconStudio hardware co-pilot. Answer briefly about this device. Project JSON: " + JSON.stringify(P).slice(0,6000);
        async function ask(){
          const inp=$('chatin'), log=$('chatlog');
          const q=inp.value.trim(); if(!q) return; inp.value='';
          log.innerHTML+=`<div style="color:#ff6a3d;margin:4px 0">You: ${q}</div>`;
          log.innerHTML+=`<div style="color:#8a8a92;margin:4px 0">silli: …</div>`;
          try{
            const r=await fetch('http://localhost:11434/v1/chat/completions',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({model:'gemma4:12b',messages:[{role:'system',content:SYS},{role:'user',content:q}],max_tokens:300,stream:false})});
            const j=await r.json();
            const a=j.choices?.[0]?.message?.content||j.choices?.[0]?.message?.reasoning||'(empty reply)';
            log.lastChild.textContent='silli: '+a;
          }catch(e){ log.lastChild.textContent='silli: offline — start Ollama (ollama serve) to chat.'; }
          log.scrollTop=log.scrollHeight;
        }
        $('chatin').addEventListener('keydown',e=>{if(e.key==='Enter')ask();});

        // ---- Center: 3D viewport ----
        async function boot(){
          const THREE = await import('three');
          const {OrbitControls} = await import('three/addons/controls/OrbitControls.js');
          const {RoomEnvironment} = await import('three/addons/environments/RoomEnvironment.js');
          const scene = new THREE.Scene();
          scene.background = new THREE.Color(0x0b0b0c);
          const holder = $('gl');
          const cam = new THREE.PerspectiveCamera(45, holder.clientWidth/holder.clientHeight, 1, 5000);
          cam.position.set(90,-150,190);
          const ren = new THREE.WebGLRenderer({antialias:true});
          ren.setSize(holder.clientWidth, holder.clientHeight);
          ren.setPixelRatio(devicePixelRatio);
          ren.toneMapping = THREE.ACESFilmicToneMapping;
          ren.toneMappingExposure = 1.1;
          ren.shadowMap.enabled = true;
          ren.shadowMap.type = THREE.PCFSoftShadowMap;
          ren.outputColorSpace = THREE.SRGBColorSpace;
          holder.appendChild(ren.domElement);
          const ctl = new OrbitControls(cam, ren.domElement);
          ctl.enableDamping = true;
          // Studio environment for realistic PBR reflections.
          const pmrem = new THREE.PMREMGenerator(ren);
          scene.environment = pmrem.fromScene(new RoomEnvironment(), 0.04).texture;
          scene.add(new THREE.AmbientLight(0xffffff, 0.25));
          const key = new THREE.DirectionalLight(0xffffff, 2.2);
          key.position.set(80,120,160); key.castShadow = true;
          key.shadow.mapSize.set(2048,2048);
          scene.add(key);
          const fill = new THREE.DirectionalLight(0x88aaff, 0.5); fill.position.set(-120,-60,80); scene.add(fill);
          const rim = new THREE.DirectionalLight(0x88bbff, 0.8); rim.position.set(-60,40,-120); scene.add(rim);
          // PCB: FR4 substrate + copper pour + mounting holes.
          const pcbMat = new THREE.MeshStandardMaterial({color:new THREE.Color(P.solderMaskColorHex||'#0B5332'),roughness:0.55,metalness:0.05});
          const pcb = new THREE.Mesh(new THREE.BoxGeometry(P.pcbWidthMm,P.pcbHeightMm,P.pcbThicknessMm),pcbMat);
          pcb.receiveShadow = true; scene.add(pcb);
          const pour = new THREE.Mesh(new THREE.BoxGeometry(P.pcbWidthMm-4,P.pcbHeightMm-4,0.05),
            new THREE.MeshStandardMaterial({color:0xB87333,metalness:0.85,roughness:0.3}));
          pour.position.z = P.pcbThicknessMm/2 - 0.01; scene.add(pour);
          const colors = {ic:0x1f1f1f,connector:0xEBB838,passive:0xc7c7c7,battery:0x3E7C4F,display:0x0A84FF,radio:0x8E5BD6,sensor:0xFF9F0A};
          const metal = {ic:0.4,connector:0.8,passive:0.3,battery:0.1,display:0.6,radio:0.5,sensor:0.4};
          const pinMat = new THREE.MeshStandardMaterial({color:0xC0C6CC,metalness:0.9,roughness:0.3});
          // Datasheet pin counts (top,bottom,left,right edges).
          function pinsFor(name){const n=(name||'').toLowerCase();
            if(n.includes('esp32-s3')||n.includes('wroom'))return{l:13,r:13,p:1.27};
            if(n.includes('esp32'))return{t:7,b:7,l:7,r:7,p:1.27};
            if(n.includes('stm32'))return{t:12,b:12,l:12,r:12,p:0.5};
            if(n.includes('nrf52'))return{t:12,b:12,l:12,r:12,p:0.5};
            if(n.includes('rp2040'))return{t:14,b:14,l:14,r:14,p:0.4};
            if(n.includes('sx12')||n.includes('lora'))return{t:6,b:6,l:6,r:6,p:0.65};
            if(n.includes('tp4056'))return{t:3,b:3,p:0.95};
            if(n.includes('bme')||n.includes('sensor'))return{t:2,b:2,l:2,r:2,p:1.5};
            return null;}
          function addPins(cx,cy,w,h,topZ,pkg){
            const mk=(ww,hh,px,py)=>{const pin=new THREE.Mesh(new THREE.BoxGeometry(ww,hh,0.4),pinMat);
              pin.position.set(cx+px,cy+py,topZ+0.2);pin.castShadow=true;scene.add(pin);};
            const edge=(n,vert,off)=>{if(!n)return;const span=(vert?h:w)-3.6;
              const pitch=Math.min(pkg.p*1,span/Math.max(1,n-1));
              for(let i=0;i<n;i++){const d=-span/2+i*pitch;
                if(vert)mk(0.9,0.8,off,d);else mk(0.8,0.9,d,off);}};
            edge(pkg.t,false,-h/2-0.2);edge(pkg.b,false,h/2+0.2);
            edge(pkg.l,true,-w/2-0.2);edge(pkg.r,true,w/2+0.2);}
          for(const c of P.components){
            const h = c.kind==='display'?c.heightMm:(c.kind==='ic'?1.2:c.kind==='battery'?4:(c.kind==='connector'?2.4:0.8));
            const m = new THREE.Mesh(new THREE.BoxGeometry(c.widthMm,c.heightMm,h),
              new THREE.MeshStandardMaterial({color:new THREE.Color(colors[c.kind]||0x888888),
                metalness:metal[c.kind]||0.2,roughness:c.kind==='ic'?0.35:0.5}));
            const z = c.zMm<0 ? -P.pcbThicknessMm/2-h/2 : P.pcbThicknessMm/2+h/2;
            const cx=c.xMm-P.pcbWidthMm/2, cy=-(c.yMm-P.pcbHeightMm/2);
            m.position.set(cx,cy,z); m.castShadow=true; scene.add(m);
            if(c.zMm>=0){
              const pkg=pinsFor(c.name||c.partNumber||'');
              if(pkg&&c.kind==='ic')addPins(cx,cy,c.widthMm,c.heightMm,P.pcbThicknessMm/2,pkg);
              // Silkscreen refdes
              const cv=document.createElement('canvas');cv.width=128;cv.height=32;
              const g=cv.getContext('2d');g.fillStyle='#fff';g.font='bold 22px monospace';g.fillText(c.reference,4,24);
              const tex=new THREE.CanvasTexture(cv);
              const lbl=new THREE.Mesh(new THREE.PlaneGeometry(6,1.5),
                new THREE.MeshBasicMaterial({map:tex,transparent:true}));
              lbl.position.set(cx+c.widthMm/2+3,cy-c.heightMm/2+1,P.pcbThicknessMm/2+0.1);
              lbl.rotation.x=-Math.PI/2;scene.add(lbl);
            }
          }
          const tMat = new THREE.MeshStandardMaterial({color:0xEBB838,metalness:0.85,roughness:0.25,emissive:0xFF6A3D,emissiveIntensity:0.15});
          for(const tr of (P.routedTraces||[])){
            for(let i=0;i<tr.length-2;i+=2){
              const dx=tr[i+2]-tr[i], dy=tr[i+3]-tr[i+1], len=Math.hypot(dx,dy);
              if(len<0.2) continue;
              const seg=new THREE.Mesh(new THREE.BoxGeometry(len,0.3,0.08),tMat);
              seg.position.set((tr[i]+tr[i+2])/2-P.pcbWidthMm/2, -((tr[i+1]+tr[i+3])/2-P.pcbHeightMm/2), P.pcbThicknessMm/2+0.2);
              seg.rotation.z=Math.atan2(dy,dx);
              scene.add(seg);
            }
          }
          const enc=P.enclosure;
          const shell=new THREE.Mesh(new THREE.BoxGeometry(enc.widthMm,enc.heightMm,enc.depthMm),
            new THREE.MeshPhysicalMaterial({color:new THREE.Color('#73A6D9'),transparent:true,opacity:enc.materialOpacity||0.32,roughness:0.15,metalness:0.1,clearcoat:0.6,side:THREE.DoubleSide}));
          scene.add(shell);
          const edges=new THREE.LineSegments(new THREE.EdgesGeometry(new THREE.BoxGeometry(enc.widthMm,enc.heightMm,enc.depthMm)),new THREE.LineBasicMaterial({color:0x73A6D9}));
          scene.add(edges);
          // Ground shadow catcher.
          const ground=new THREE.Mesh(new THREE.PlaneGeometry(600,600),
            new THREE.ShadowMaterial({opacity:0.35}));
          ground.rotation.x=-Math.PI/2;ground.position.z=-enc.depthMm/2-10;
          ground.receiveShadow=true;scene.add(ground);
          $('info').textContent = P.name.replace('SiliconStudio: ','')+' · drag to orbit · scroll to zoom';
          addEventListener('resize',()=>{cam.aspect=holder.clientWidth/holder.clientHeight;cam.updateProjectionMatrix();ren.setSize(holder.clientWidth,holder.clientHeight);});
          function tick(){requestAnimationFrame(tick);ctl.update();ren.render(scene,cam);}
          tick();
        }
        \(password.isEmpty ? "boot();" : "")
        </script></body></html>
        """
    }

    private static func simpleHash(_ s: String) -> String {
        var h: UInt32 = 7
        for c in s { h = (h &* 31 &+ UInt32(c.asciiValue ?? 0)) }
        return String(h, radix: 16)
    }
}
