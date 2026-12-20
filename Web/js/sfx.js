/* 程序合成音效（Web 侧）：原版音频是 Ogg Vorbis，Safari/Chrome 都不解；
   没有转好的 m4a 时用 WebAudio 现场合成，参数与 iOS SynthEngine 对齐。 */
(function (global) {
  'use strict';

  const Sfx = {
    ac: null,
    master: null,
    muted: false,

    init() {
      if (this.ac) return;
      const AC = global.AudioContext || global.webkitAudioContext;
      if (!AC) return;
      this.ac = new AC();
      this.master = this.ac.createGain();
      this.master.gain.value = 0.55;
      this.master.connect(this.ac.destination);
    },

    resume() {
      if (this.ac && this.ac.state === 'suspended') this.ac.resume();
    },

    setMuted(v) {
      this.muted = !!v;
      if (this.master) this.master.gain.value = this.muted ? 0 : 0.55;
    },

    _noise(dur) {
      const ac = this.ac;
      const n = Math.max(1, Math.floor(ac.sampleRate * dur));
      const buf = ac.createBuffer(1, n, ac.sampleRate);
      const ch = buf.getChannelData(0);
      for (let i = 0; i < n; i++) ch[i] = (Math.random() * 2 - 1) * (1 - i / n);
      return buf;
    },

    _tone(o) {
      const ac = this.ac;
      const t = ac.currentTime + (o.delay || 0);
      const dur = o.dur || 0.15;
      const gain = o.gain == null ? 0.25 : o.gain;
      const osc = ac.createOscillator();
      const g = ac.createGain();
      osc.type = o.type || 'sine';
      osc.frequency.setValueAtTime(o.from || 440, t);
      if (o.to != null) osc.frequency.exponentialRampToValueAtTime(Math.max(20, o.to), t + dur);
      g.gain.setValueAtTime(0.0001, t);
      g.gain.exponentialRampToValueAtTime(gain, t + Math.min(0.012, dur * 0.2));
      g.gain.exponentialRampToValueAtTime(0.0001, t + dur);
      osc.connect(g);
      g.connect(this.master);
      osc.start(t);
      osc.stop(t + dur + 0.02);
    },

    _noiseHit(o) {
      const ac = this.ac;
      const t = ac.currentTime + (o.delay || 0);
      const dur = o.dur || 0.15;
      const src = ac.createBufferSource();
      src.buffer = this._noise(dur);
      const hp = ac.createBiquadFilter();
      hp.type = 'highpass';
      hp.frequency.setValueAtTime(o.hp || 900, t);
      if (o.sweep) hp.frequency.exponentialRampToValueAtTime(Math.max(60, o.sweep), t + dur);
      const g = ac.createGain();
      g.gain.value = o.gain == null ? 0.2 : o.gain;
      src.connect(hp);
      hp.connect(g);
      g.connect(this.master);
      src.start(t);
    },

    play(cue) {
      if (this.muted) return;
      this.init();
      if (!this.ac) return;
      this.resume();
      switch (cue) {
        case 'swing':
          this._noiseHit({ dur: 0.2, gain: 0.26, hp: 1600, sweep: 380 });
          this._tone({ type: 'triangle', from: 420, to: 160, dur: 0.16, gain: 0.08 });
          break;
        case 'hit':
          this._tone({ type: 'square', from: 150, to: 60, dur: 0.18, gain: 0.22 });
          this._noiseHit({ dur: 0.08, gain: 0.22, hp: 1800 });
          break;
        case 'monsterHit':
          this._tone({ type: 'sawtooth', from: 260, to: 120, dur: 0.16, gain: 0.16 });
          break;
        case 'monsterDie':
          this._tone({ type: 'sawtooth', from: 220, to: 80, dur: 0.5, gain: 0.18 });
          this._noiseHit({ dur: 0.4, gain: 0.14, hp: 400, sweep: 120 });
          break;
        case 'jump':
          this._tone({ type: 'square', from: 220, to: 740, dur: 0.12, gain: 0.12 });
          break;
        case 'hurt':
          this._tone({ type: 'square', from: 300, to: 110, dur: 0.24, gain: 0.2 });
          this._noiseHit({ dur: 0.12, gain: 0.16, hp: 700 });
          break;
        case 'die':
          this._tone({ type: 'sawtooth', from: 520, to: 80, dur: 0.7, gain: 0.22 });
          break;
        case 'combo':
          this._tone({ type: 'square', from: 1320, dur: 0.08, gain: 0.1 });
          this._tone({ type: 'square', from: 1760, dur: 0.08, gain: 0.08, delay: 0.06 });
          break;
        case 'uiOk':
          this._tone({ type: 'sine', from: 880, dur: 0.1, gain: 0.14 });
          break;
        case 'uiMove':
          this._tone({ type: 'sine', from: 620, dur: 0.06, gain: 0.1 });
          break;
        default:
          break;
      }
    }
  };

  global.Sfx = Sfx;
})(typeof window !== 'undefined' ? window : globalThis);