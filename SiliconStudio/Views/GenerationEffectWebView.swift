import SwiftUI
import WebKit

// MARK: - SoftGen generation overlay (nanobanana-style)
//
// Hosts the WebGL "soft flowing generation" effect from
// nano-banana-style-effect.html in a transparent, non-interactive
// WKWebView. The page exposes `window.__sg` (SoftGen instance) with
// start()/finish(); finish() dissolves the shader over ~1.6 s.

@MainActor
final class GenerationEffectController: ObservableObject {
    private weak var webView: WKWebView?
    private var pageReady = false
    private var pending: [String] = []

    func attach(_ webView: WKWebView) {
        self.webView = webView
    }

    func pageDidFinish() {
        pageReady = true
        let queued = pending
        pending.removeAll()
        for js in queued { evaluate(js) }
    }

    func start() { run("window.__sg && window.__sg.start()") }
    func finish() { run("window.__sg && window.__sg.finish()") }

    private func run(_ js: String) {
        if pageReady { evaluate(js) } else { pending.append(js) }
    }

    private func evaluate(_ js: String) {
        webView?.evaluateJavaScript(js, completionHandler: nil)
    }
}

struct GenerationEffectWebView: NSViewRepresentable {
    let controller: GenerationEffectController

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.preferences.setValue(true, forKey: "developerExtrasEnabled")
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.setValue(false, forKey: "drawsBackground")
        webView.navigationDelegate = context.coordinator
        webView.allowsMagnification = false
        webView.allowsBackForwardNavigationGestures = false
        controller.attach(webView)
        webView.loadHTMLString(Self.html, baseURL: nil)
        return webView
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(controller: controller) }

    final class Coordinator: NSObject, WKNavigationDelegate {
        let controller: GenerationEffectController
        init(controller: GenerationEffectController) { self.controller = controller }
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            controller.pageDidFinish()
        }
    }

    /// Embedded SoftGen page: transparent full-viewport host, WebGL fbm
    /// shader + spinning star badge + shimmer label, auto-instantiated.
    static let html = """
    <!DOCTYPE html>
    <html><head><meta charset="utf-8">
    <style>
      html,body{margin:0;height:100%;background:transparent;overflow:hidden}
      #host{position:fixed;inset:0}
    </style></head><body>
    <div id="host"></div>
    <script>
    \(softGenJS)
    window.__sg = new SoftGen(document.getElementById('host'),
      {speed:1, label:'silli is designing your device'});
    </script>
    </body></html>
    """

    /// The SoftGen IIFE from nano-banana-style-effect.html, verbatim.
    static let softGenJS = """
    (function(){
      const CSS=`
      @property --sg-a{syntax:'<angle>';initial-value:0deg;inherits:false}
      .sg-root{position:absolute;inset:0;border-radius:inherit;overflow:hidden;pointer-events:none;opacity:0;transition:opacity .5s;z-index:5}
      .sg-root.on{opacity:1}
      .sg-cv{position:absolute;inset:-6%;width:112%;height:112%;filter:blur(var(--sg-blur,14px)) saturate(1.15)}
      .sg-fallback{background:linear-gradient(125deg,#140b0b,#380d0d,#571410,#7e1e1a,#140b0b);background-size:300% 300%;animation:sg-pan 8s ease-in-out infinite}
      @keyframes sg-pan{50%{background-position:100% 100%}}
      .sg-edge{position:absolute;inset:0;border-radius:inherit;box-shadow:inset 0 0 70px rgba(255,70,60,.45),inset 0 0 14px rgba(255,170,160,.20);
        animation:sg-breathe 3.6s ease-in-out infinite;transition:opacity .6s}
      @keyframes sg-breathe{50%{opacity:.45}}
      .sg-badge{position:absolute;left:50%;top:50%;transform:translate(-50%,-50%);display:flex;flex-direction:column;align-items:center;gap:14px;transition:opacity .5s;z-index:7}
      .sg-star{width:46px;height:46px;animation:sg-spin 3.4s cubic-bezier(.6,0,.4,1) infinite;filter:drop-shadow(0 0 16px rgba(255,70,60,.7))}
      @keyframes sg-spin{0%{transform:scale(.85) rotate(0)}50%{transform:scale(1.08) rotate(180deg)}100%{transform:scale(.85) rotate(360deg)}}
      .sg-label{font:500 14px/1 "Google Sans",ui-sans-serif,system-ui,sans-serif;
        background:linear-gradient(90deg,rgba(255,170,160,.55) 35%,#ffc9c4 50%,rgba(255,170,160,.55) 65%) 0 0/250% 100%;
        -webkit-background-clip:text;background-clip:text;color:transparent;animation:sg-text 2.2s linear infinite;filter:drop-shadow(0 1px 12px rgba(0,0,0,.35))}
      @keyframes sg-text{to{background-position:-250% 0}}
      .sg-root.out .sg-badge,.sg-root.out .sg-edge,.sg-root.out .sg-frame{opacity:0}
      .sg-frame{position:absolute;inset:12px;border-radius:20px;pointer-events:none;z-index:4;
        border:1.5px solid rgba(255,190,180,.5);
        background:linear-gradient(160deg,rgba(255,255,255,.10),rgba(255,255,255,.03) 40%,rgba(255,70,60,.15));
        -webkit-backdrop-filter:blur(18px) saturate(1.3);backdrop-filter:blur(18px) saturate(1.3);
        box-shadow:0 0 30px rgba(255,70,60,.24),inset 0 0 30px rgba(255,70,60,.18);
        -webkit-mask-image:radial-gradient(ellipse 80% 80% at 50% 50%,#000 45%,transparent 88%);
        mask-image:radial-gradient(ellipse 80% 80% at 50% 50%,#000 45%,transparent 88%);
        animation:sg-frameBreathe 3.6s ease-in-out infinite;transition:opacity .6s}
      @keyframes sg-frameBreathe{50%{box-shadow:0 0 48px rgba(255,70,60,.38),inset 0 0 38px rgba(255,70,60,.24)}}
      @media (prefers-reduced-motion:reduce){.sg-star,.sg-label,.sg-edge,.sg-frame{animation-duration:16s}}`;
      if(!document.getElementById('sg-css')){const s=document.createElement('style');s.id='sg-css';s.textContent=CSS;document.head.appendChild(s)}

      const VS='attribute vec2 p;void main(){gl_Position=vec4(p,0.,1.);}';
      const FS=`precision highp float;
      uniform vec2 uRes;uniform float uTime,uReveal;
      float h(vec2 p){return fract(sin(dot(p,vec2(127.1,311.7)))*43758.5453123);}
      float n(vec2 p){vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);
        return mix(mix(h(i),h(i+vec2(1.,0.)),f.x),mix(h(i+vec2(0.,1.)),h(i+1.),f.x),f.y);}
      float fbm(vec2 p){float a=.5,s=0.;for(int i=0;i<6;i++){s+=a*n(p);p=p*2.03+vec2(1.7,9.2);a*=.52;}return s;}
      float ridge(vec2 p){return 1.-abs(2.*fbm(p)-1.);}
      vec3 pal(float t){t=fract(t)*5.;
        vec3 a=vec3(.05,.03,.04),b=vec3(.30,.04,.03),c=vec3(.75,.12,.06),d=vec3(1.,.38,.16),e=vec3(1.,.85,.6);
        if(t<1.)return mix(a,b,smoothstep(0.,1.,t));
        if(t<2.)return mix(b,c,smoothstep(0.,1.,t-1.));
        if(t<3.)return mix(c,d,smoothstep(0.,1.,t-2.));
        if(t<4.)return mix(d,e,smoothstep(0.,1.,t-3.));
        return mix(e,a,smoothstep(0.,1.,t-4.));}
      void main(){
        vec2 uv=gl_FragCoord.xy/uRes;
        vec2 p=uv*vec2(uRes.x/uRes.y,1.)*1.9;float t=uTime*.09;
        // triple domain warp — three fbm lookups feed the next
        vec2 q=vec2(fbm(p+t*.7),fbm(p+vec2(4.7,1.3)-t*.5));
        vec2 r=vec2(fbm(p+2.4*q+vec2(1.7,9.2)+.4*t),fbm(p+2.4*q+vec2(8.3,2.8)-.3*t));
        float f=fbm(p+2.4*r);
        float g=fbm(p*.9-r*.6+t*.15);
        vec3 col=pal(f*1.5+r.x*.9+g*.35+t*.3);
        // glowing ember filaments
        float fil=ridge(p*2.2+q*1.5-t*.4);
        col+=pow(fil,4.)*vec3(1.,.3,.12)*.5;
        // aurora ribbon sweeping across
        float band=exp(-pow((uv.y-.52-.22*sin(uv.x*5.+t*1.8))*4.5,2.));
        col+=band*vec3(1.,.25,.15)*(.25+.2*sin(t*3.+uv.x*8.));
        // hot core bloom
        float dc=length(uv-.5);
        col+=exp(-dc*3.2)*vec3(1.,.45,.25)*.5;
        // twinkling starfield
        vec2 sg=uv*vec2(uRes.x/uRes.y,1.)*38.;
        vec2 cell=floor(sg);vec2 sf=fract(sg)-.5;
        float sh=h(cell);
        if(sh>.992){
          float tw=.5+.5*sin(uTime*3.+sh*40.);
          col+=exp(-dot(sf,sf)*90.)*tw*vec3(1.,.8,.7)*.8;
        }
        // travelling diagonal light sweep
        float s=dot(uv,vec2(.8,.6));
        col+=exp(-pow((s-(fract(uTime*.07)*2.4-.5))*3.8,2.))*.18*vec3(1.,.4,.3);
        // vignette + grade + grain
        col*=1.-smoothstep(.45,.95,dc)*.55;
        col=pow(col,vec3(1.08));
        col+=(h(gl_FragCoord.xy+uTime*60.)-.5)*.05;
        // dissolve: noise-thresholded alpha so finish() eats the image unevenly
        float dn=n(uv*7.+uTime*.5);
        float a=clamp((1.-uReveal)*2.2-dn*uReveal*1.6,0.,1.)*.95;
        gl_FragColor=vec4(col*a,a);}`;

      class SoftGen{
        constructor(host,o={}){
          this.host=host;this.o=Object.assign({speed:1,label:'Creating your image'},o);
          if(getComputedStyle(host).position==='static')host.style.position='relative';
          const r=this.root=document.createElement('div');r.className='sg-root';
          r.innerHTML=`<canvas class="sg-cv"></canvas><div class="sg-edge"></div><div class="sg-frame"></div><div class="sg-badge">
            <svg class="sg-star" viewBox="0 0 24 24"><defs><linearGradient id="sgg" x1="0" y1="1" x2="1" y2="0">
            <stop offset="0" stop-color="#ff8a80"/><stop offset=".5" stop-color="#ff3b30"/><stop offset="1" stop-color="#ffc4b8"/></linearGradient></defs>
            <path fill="url(#sgg)" d="M12 0c.6 6.8 4.8 11.4 12 12-7.2.6-11.4 5.2-12 12-.6-6.8-4.8-11.4-12-12C7.2 11.4 11.4 6.8 12 0z"/></svg>
            <span class="sg-label">${this.o.label}</span></div>`;
          host.appendChild(r);
          this.cv=r.querySelector('canvas.sg-cv');this.T=0;this.reveal=0;this.raf=0;
          const gl=this.gl=this.cv.getContext('webgl',{alpha:true,premultipliedAlpha:true});
          if(!gl){this.cv.className+=' sg-fallback';return}
          const mk=(t,s)=>{const x=gl.createShader(t);gl.shaderSource(x,s);gl.compileShader(x);return x};
          const pr=gl.createProgram();gl.attachShader(pr,mk(gl.VERTEX_SHADER,VS));gl.attachShader(pr,mk(gl.FRAGMENT_SHADER,FS));
          gl.linkProgram(pr);gl.useProgram(pr);gl.bindBuffer(gl.ARRAY_BUFFER,gl.createBuffer());
          gl.bufferData(gl.ARRAY_BUFFER,new Float32Array([-1,-1,1,-1,-1,1,1,1]),gl.STATIC_DRAW);
          const l=gl.getAttribLocation(pr,'p');gl.enableVertexAttribArray(l);gl.vertexAttribPointer(l,2,gl.FLOAT,false,0,0);
          this.u={};['uRes','uTime','uReveal'].forEach(k=>this.u[k]=gl.getUniformLocation(pr,k));
        }
        draw(){
          const gl=this.gl;if(!gl)return;
          const w=Math.max(2,Math.round(this.cv.clientWidth*.75)),h=Math.max(2,Math.round(this.cv.clientHeight*.75));
          if(this.cv.width!==w||this.cv.height!==h){this.cv.width=w;this.cv.height=h;gl.viewport(0,0,w,h)}
          gl.uniform2f(this.u.uRes,w,h);gl.uniform1f(this.u.uTime,this.T);gl.uniform1f(this.u.uReveal,this.reveal);
          gl.clearColor(0,0,0,0);gl.clear(gl.COLOR_BUFFER_BIT);gl.drawArrays(gl.TRIANGLE_STRIP,0,4);
        }
        tick(n){
          const dt=Math.min(.05,(n-this.last)/1000||.016);
          this.T+=dt*this.o.speed;this.last=n;this.draw();
        }
        start(){
          cancelAnimationFrame(this.raf);this.reveal=0;this.last=performance.now();
          this.root.style.setProperty('--sg-blur','14px');this.root.classList.remove('out');this.root.classList.add('on');
          const loop=n=>{this.tick(n);this.raf=requestAnimationFrame(loop)};this.raf=requestAnimationFrame(loop);
        }
        finish(done){
          const t0=performance.now(),dur=1600;this.root.classList.add('out');
          const step=n=>{
            this.tick(n);const p=Math.min(1,(n-t0)/dur),e=p*p*(3-2*p);
            this.reveal=e;this.root.style.setProperty('--sg-blur',(14+e*26)+'px');
            if(p<1)this.raf=requestAnimationFrame(step);else{this.cancel();done&&done()}
          };
          cancelAnimationFrame(this.raf);this.last=performance.now();this.raf=requestAnimationFrame(step);
        }
        cancel(){cancelAnimationFrame(this.raf);this.root.classList.remove('on','out')}
      }
      window.SoftGen=SoftGen;
    })();
    """
}
