/* 素材图鉴：浏览 52 个图集，逐帧播放验证提取结果 */
(function (global) {
  'use strict';

  class Gallery {
    constructor(lib) {
      this.lib = lib;
      this.listEl = document.getElementById('gal-list');
      this.viewEl = document.getElementById('gal-view');
      this.titleEl = document.getElementById('gal-title');
      this.ctx = this.viewEl.getContext('2d');
      this.playing = null;
      this.timer = 0;
      this.busy = false;
      this.bind();
    }

    bind() {
      this.viewEl.addEventListener('click', () => this.close());
      window.addEventListener('resize', () => this.draw());
    }

    open() {
      if (!this.listEl.childElementCount) this.buildList();
      document.getElementById('gallery').classList.remove('hidden');
    }

    buildList() {
      const stat = this.lib.stats();
      this.titleEl.textContent = `素材 · ${stat.atlases} 组 / ${stat.frames} 帧`;
      const html = this.lib.names().map(name => {
        const f = this.lib.frames(name);
        const box = f[0];
        return `<button class="gal-item" data-atlas="${name}">
          <b>${name}</b>
          <span>${f.length} 帧 · ${box.width}×${box.height}</span>
        </button>`;
      }).join('');
      this.listEl.innerHTML = html;
      this.listEl.querySelectorAll('.gal-item').forEach(el => {
        el.addEventListener('click', () => this.play(el.dataset.atlas));
      });
    }

    async play(name) {
      if (this.busy) return;
      this.busy = true;
      const ctx = this.ctx;
      ctx.fillStyle = '#05070a';
      ctx.fillRect(0, 0, this.viewEl.width, this.viewEl.height);
      this.viewEl.classList.add('on');
      this.titleEl.textContent = name + ' · 加载中…';

      const frames = await this.lib.atlas(name, (done, total) => {
        this.titleEl.textContent = `${name} · ${done}/${total}`;
      });

      this.playing = { name, frames, i: 0 };
      this.resize();
      this.titleEl.textContent = `${name} · ${frames.length} 帧`;
      this.busy = false;
      this.tick();
    }

    resize() {
      const dpr = Math.min(window.devicePixelRatio || 1, 2);
      this.viewEl.width = Math.floor(innerWidth * dpr);
      this.viewEl.height = Math.floor(innerHeight * dpr);
      this.viewEl.style.width = innerWidth + 'px';
      this.viewEl.style.height = innerHeight + 'px';
      this.dpr = dpr;
    }

    tick() {
      if (!this.playing) return;
      this.draw();
      this.playing.i = (this.playing.i + 1) % this.playing.frames.length;
      const fps = this.playing.frames.length > 200 ? 30 : 12;
      this.timer = setTimeout(() => this.tick(), 1000 / fps);
    }

    draw() {
      const p = this.playing;
      if (!p) return;
      const ctx = this.ctx, dpr = this.dpr || 1;
      ctx.setTransform(1, 0, 0, 1, 0, 0);
      ctx.fillStyle = '#05070a';
      ctx.fillRect(0, 0, this.viewEl.width, this.viewEl.height);

      // 棋盘格背景
      const s = 24 * dpr;
      ctx.fillStyle = '#0c1017';
      for (let y = 0; y < this.viewEl.height; y += s) {
        for (let x = 0; x < this.viewEl.width; x += s) {
          if (((x / s) + (y / s)) % 2 === 0) ctx.fillRect(x, y, s, s);
        }
      }

      const img = p.frames[p.i];
      if (!img) return;
      const scale = Math.min(
        (this.viewEl.width * 0.78) / img.width,
        (this.viewEl.height * 0.66) / img.height,
        8 * dpr
      );
      const w = img.width * scale, h = img.height * scale;
      ctx.imageSmoothingEnabled = false;
      ctx.drawImage(img, (this.viewEl.width - w) / 2, (this.viewEl.height - h) / 2, w, h);

      ctx.fillStyle = 'rgba(0,0,0,.65)';
      ctx.fillRect(0, this.viewEl.height - 46 * dpr, this.viewEl.width, 46 * dpr);
      ctx.fillStyle = '#d8b46a';
      ctx.font = `${13 * dpr}px -apple-system, sans-serif`;
      ctx.fillText(`${p.i + 1} / ${p.frames.length}   ${img.width}×${img.height}   点击屏幕返回`, 14 * dpr, this.viewEl.height - 18 * dpr);
    }

    close() {
      clearTimeout(this.timer);
      this.playing = null;
      this.viewEl.classList.remove('on');
    }
  }

  global.Gallery = Gallery;
})(window);