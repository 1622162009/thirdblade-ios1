/* 素材库：读取 PowerShell 提取器生成的 manifest.json，按图集分组、按需加载。
   附带两张可选表：
     actions-map.json    推断出的动作段（begin/count）
     action-events.json  从引擎 _res_wc 里还原的判定脉冲（每把武器的命中帧）
   两者都缺失时自动回退到比例切分与固定命中延迟。 */
(function (global) {
  'use strict';

  class AssetLib {
    constructor(base) {
      this.base = base;
      this.manifest = null;
      this.groups = {};
      this.cache = new Map();     // file -> Image
      this.atlasCache = new Map(); // atlas -> Image[]
      this.actionsMap = null;     // 动作段表（可选）
      this.eventsMap = null;      // 判定脉冲表（可选）
    }

    async init() {
      const res = await fetch(this.base + 'manifest.json', { cache: 'force-cache' });
      if (!res.ok) throw new Error('manifest.json 读取失败: ' + res.status);
      this.manifest = await res.json();
      for (const f of this.manifest.atlases) {
        (this.groups[f.atlas] = this.groups[f.atlas] || []).push(f);
      }
      for (const k of Object.keys(this.groups)) {
        this.groups[k].sort((a, b) => a.index - b.index);
      }
      try {
        const am = await fetch(this.base + 'actions-map.json', { cache: 'force-cache' });
        if (am.ok) this.actionsMap = await am.json();
      } catch (e) {
        this.actionsMap = null;   // 没有动作表也能跑，回退比例切分
      }
      try {
        const ev = await fetch(this.base + 'action-events.json', { cache: 'force-cache' });
        if (ev.ok) this.eventsMap = await ev.json();
      } catch (e) {
        this.eventsMap = null;    // 没有脉冲表也能跑，回退固定命中延迟
      }
      return this;
    }

    /** 某图集的推断动作段：{ label: {from, count} }，每个 label 取帧数最多的一段 */
    actions(atlas) {
      if (!this.actionsMap || !this.actionsMap.atlases) return null;
      const hit = this.actionsMap.atlases.find(a => a.atlas === atlas);
      if (!hit) return null;
      const out = {};
      for (const s of hit.segments) {
        const old = out[s.label];
        if (!old || s.count > old.count) out[s.label] = { from: s.from, count: s.count };
      }
      return out;
    }

    /** 某图集的引擎判定脉冲：{ frames, slotA: [...], slotB: [...] } */
    events(atlas) {
      if (!this.eventsMap || !this.eventsMap.atlases) return null;
      return this.eventsMap.atlases.find(a => a.atlas === atlas) || null;
    }

    /**
     * 某个动作段里第一处判定帧的位置（0..1），把引擎脉冲投影到动画相对位置上。
     * from/count 为该段的帧区间；没有脉冲时返回 null。
     */
    pulsePos(atlas, from, count) {
      const ev = this.events(atlas);
      if (!ev || !count) return null;
      const lo = from, hi = from + count;
      let best = null;
      for (const list of [ev.slotA, ev.slotB]) {
        if (!list) continue;
        for (const f of list) {
          if (f >= lo && f < hi && (best === null || f < best)) best = f;
        }
      }
      if (best === null) return null;
      return (best - lo) / count;
    }

    /** 图集名列表，按帧数从多到少 */
    names() {
      return Object.keys(this.groups).sort((a, b) => this.groups[b].length - this.groups[a].length);
    }

    /** 某一图集的帧描述数组 */
    frames(atlas) {
      return this.groups[atlas] || [];
    }

    stats() {
      let n = 0, bytes = 0;
      for (const k of Object.keys(this.groups)) {
        n += this.groups[k].length;
        for (const f of this.groups[k]) bytes += f.bytes;
      }
      return { atlases: Object.keys(this.groups).length, frames: n, bytes };
    }

    /** 单张图片（带缓存） */
    image(file) {
      if (this.cache.has(file)) return Promise.resolve(this.cache.get(file));
      return new Promise((resolve, reject) => {
        const img = new Image();
        img.decoding = 'async';
        img.onload = () => { this.cache.set(file, img); resolve(img); };
        img.onerror = () => reject(new Error('图片加载失败: ' + file));
        img.src = this.base + file;
      });
    }

    /** 加载整个图集（分批，避免一次性塞满解码队列） */
    async atlas(name, onProgress, batch = 24) {
      if (this.atlasCache.has(name)) return this.atlasCache.get(name);
      const frames = this.frames(name);
      const out = new Array(frames.length);
      for (let i = 0; i < frames.length; i += batch) {
        const slice = frames.slice(i, i + batch);
        const imgs = await Promise.all(slice.map(f => this.image(f.file)));
        imgs.forEach((im, k) => { out[i + k] = im; });
        if (onProgress) onProgress(Math.min(i + batch, frames.length), frames.length);
        await new Promise(r => setTimeout(r, 0));
      }
      this.atlasCache.set(name, out);
      return out;
    }

    /** 加载图集的一个帧区间（战斗只需要一段） */
    async range(name, from, count, onProgress) {
      const frames = this.frames(name).slice(from, from + count);
      const out = new Array(frames.length);
      for (let i = 0; i < frames.length; i += 16) {
        const slice = frames.slice(i, i + 16);
        const imgs = await Promise.all(slice.map(f => this.image(f.file)));
        imgs.forEach((im, k) => { out[i + k] = im; });
        if (onProgress) onProgress(Math.min(i + 16, frames.length), frames.length);
      }
      return out;
    }
  }

  global.AssetLib = AssetLib;
})(window);