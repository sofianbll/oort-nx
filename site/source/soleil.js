/* Le son du Soleil : trois sinus purs à la hauteur du bourdon solaire mesuré, et une salle.
   Ni saturation, ni battement, ni bruit, ni position mobile en HRTF (elle grésillait). Mesures : ../../soleil/RAPPORT.md. */
(() => {
  // Accordé sur la voix choisie (même note, graves), pour ne jamais jurer avec les autres sons. Le bourdon mesuré est à 142,24 Hz.
  const root = f => { f = f || 523; while (f > 172) f /= 2; return f < 118 ? f * 1.5 : f };
  const LENGTH = 1.2, WET = .035;
  // Montée en cosinus, descente exponentielle refermée en cosinus : aucune cassure.
  const bell = (u, rise, fall) => u <= 0 ? 0 : (u < rise ? .5 - .5 * Math.cos(Math.PI * u / rise) : Math.exp(-(u - rise) / fall));
  const close = u => u > LENGTH - .4 ? .5 + .5 * Math.cos(Math.PI * Math.min(1, (u - LENGTH + .4) / .4)) : 1;
  const curve = fn => Float32Array.from({ length: 2048 }, (_, i) => i === 0 || i === 2047 ? 0 : fn(i / 2047 * LENGTH) * close(i / 2047 * LENGTH));
  const body = curve(u => bell(u, .13, .19) + .26 * bell(u - .36, .15, .2));
  const second = curve(u => bell(u, .10, .14) + .2 * bell(u - .36, .13, .16));
  const third = curve(u => bell(u, .09, .12));
  // L'espace : une salle immense et sombre. Elle arrive en retard, s'ouvre lentement, met un peu plus d'une seconde à s'éteindre.
  // Filtrée deux fois vers le grave pour rester lisse ; gauche et droite à égalité.
  const rooms = new WeakMap();
  function space(ctx) {
    if (rooms.has(ctx)) return rooms.get(ctx);
    const n = ctx.sampleRate * 1.9 | 0, b = ctx.createBuffer(1, n, ctx.sampleRate), k = 1 - Math.exp(-2 * Math.PI * 340 / ctx.sampleRate);
    { const c = 0;
      const d = b.getChannelData(c); let seed = 14238, l1 = 0, l2 = 0, l3 = 0, e = 0;
      for (let i = 0; i < n; i++) {
        seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0;
        l1 += k * (seed / 2147483648 - 1 - l1); l2 += k * (l1 - l2); l3 += k * (l2 - l3);
        const u = i / ctx.sampleRate - .05, v = u < 0 ? 0 : (u < .16 ? .5 - .5 * Math.cos(Math.PI * u / .16) : Math.exp(-(u - .16) / .36)) * (i > n * .8 ? .5 + .5 * Math.cos(Math.PI * (i - n * .8) / (n * .2)) : 1);
        d[i] = l3 * v; e += d[i] * d[i];
      }
      // Même force à gauche et à droite là où vit le son, pas seulement en moyenne.
      let q = 0; for (let f = 122; f <= 168; f += 2) { let x = 0, y = 0; for (let i = 0; i < n; i += 4) { const a = 2 * Math.PI * f * i / ctx.sampleRate; x += d[i] * Math.cos(a); y += d[i] * Math.sin(a) } q += x * x + y * y }
      const s = 14 / Math.sqrt(q / 24) / 4; for (let i = 0; i < n; i++) d[i] *= s;
    }
    // La même salle des deux côtés, à 17 ms d'écart : large, et toujours à égalité.
    const c = new ConvolverNode(ctx, { buffer: b, disableNormalization: true, channelCount: 1, channelCountMode: 'explicit' }), l = new StereoPannerNode(ctx, { pan: -.9 }), q = new StereoPannerNode(ctx, { pan: .9 }), d = new DelayNode(ctx, { delayTime: .017 }), o = new GainNode(ctx);
    c.connect(l); c.connect(d); d.connect(q); l.connect(o); q.connect(o); o.in = c; rooms.set(ctx, o); return o;
  }
  let last = null;
  function coeur(ctx, out, { t0, pan = 0, f } = {}) {
    const ROOT = root(f);
    const t = Math.max(ctx.currentTime, t0 || 0);
    if (last && t - last.t < .05) return;
    if (last) { last.g.gain.cancelScheduledValues(t); last.g.gain.setTargetAtTime(0, t, .03) }
    const master = new GainNode(ctx, { gain: .058 }), clean = new BiquadFilterNode(ctx, { type: 'lowpass', frequency: 700, Q: .5 });
    const room = space(ctx), send = new GainNode(ctx, { gain: WET }), cut = new BiquadFilterNode(ctx, { type: 'highpass', frequency: 95, Q: .5 });
    clean.connect(master); master.connect(out); master.connect(cut); cut.connect(send); send.connect(room.in); room.connect(out);
    const part = (mult, level, env, where) => {
      const o = new OscillatorNode(ctx, { frequency: ROOT * mult }), g = new GainNode(ctx, { gain: 0 }), l = new GainNode(ctx, { gain: level }), p = new StereoPannerNode(ctx, { pan: where });
      // La hauteur se pose en douceur, une seule fois.
      o.frequency.setValueAtTime(ROOT * mult * .955, t); o.frequency.setTargetAtTime(ROOT * mult, t, .06);
      o.connect(g); g.connect(l); l.connect(p); p.connect(clean); g.gain.setValueCurveAtTime(env, t, LENGTH); o.start(t); o.stop(t + LENGTH + .02); return o;
    };
    const first = part(1, 1, body, pan * .1);
    part(2, .17, second, pan * .1); part(3, .03, third, 0);
    const me = last = { t, g: master };
    first.onended = () => { master.disconnect(); setTimeout(() => send.disconnect(), 4000); if (last === me) last = null };
  }
  window.Soleil = { voices: { coeur } };
})();
