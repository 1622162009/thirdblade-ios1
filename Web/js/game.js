/* 战斗沙盘：用提取出的原始帧序列驱动横版动作场景 */
(function (global) {
  'use strict';

  const cfg = {
    playerAtlas: 'kale_2hsword',
    bgAtlas: 'forest_01',
    enemies: [
      { atlas: 'zombie_male', hp: 3, speed: 46, scale: 1.9 },
      { atlas: 'zombie_female', hp: 4, speed: 62, scale: 1.9 },
      { atlas: 'zombie_hunter', hp: 5, speed: 78, scale: 1.9 },
      { atlas: 'mon_mutant', hp: 8, speed: 38, scale: 1.7 }
    ],
    fps: 20,
    gravity: 2200,
    moveSpeed: 240,
    jumpSpeed: 900,
    worldWidth: 4200,
    groundY: 0.78            // 屏幕高度比例
  };

  // 把整段帧序列等分成动作段（原版动作索引表未公开，此处为可调近似）
  const SEGMENTS = { idle: [0, .12], run: [.12, .30], atk1: [.30, .42], atk2: [.42, .54], atk3: [.54, .66], jump: [.66, .74], hit: [.74, .84], die: [.84, 1] };

  class Fighter {
    constructor(atlas, frames, scale, lib) {
      this.atlas = atlas;
      this.lib = lib || null;
      this.frames = frames;
      this.scale = scale;
      this.x = 0; this.y = 0; this.vx = 0; this.vy = 0;
      this.face = 1;
      this.state = 'idle';
      this.t = 0;          // 状态内计时
      this.animT = 0;
      this.hp = 100; this.maxHp = 100;
      this.dead = false;
      this.seg = this.slice();
      this.attackCooldown = 0;
    }

    slice() {
      const n = this.frames.length;
      const out = {};
      const real = (this.lib && this.lib.actions) ? this.lib.actions(this.atlas) : null;
      for (const k in SEGMENTS) {
        const a = Math.floor(SEGMENTS[k][0] * n);
        const b = Math.max(a + 1, Math.floor(SEGMENTS[k][1] * n));
        out[k] = this.frames.slice(a, b);
        if (real && real[k] && real[k].count > 1) {
          const step = (real[k].count - 1) / Math.min(19, real[k].count - 1 || 1);
          const picked = [];
          const lim = Math.min(20, real[k].count);
          for (let i = 0; i < lim; i++) {
            picked.push(this.frames[Math.min(n - 1, real[k].from + Math.round(i * step))]);
          }
          out[k] = picked.filter(Boolean);
        }
      }
      return out;
    }

    setState(s, keepAnim) {
      if (this.state === s) return;
      this.state = s;
      this.t = 0;
      if (!keepAnim) this.animT = 0;
    }

    currentFrame() {
      const list = this.seg[this.state] || this.seg.idle;
      if (!list || !list.length) return null;
      const clamped = this.t > 0.9 && this.state === 'atk1' ? 0 : this.animT;
      const idx = Math.floor(clamped * cfg.fps) % list.length;
      return list[idx];
    }

    /** 命中时刻（秒）：把引擎 _res_wc 的判定脉冲投影到当前动画的相对位置上 */
    hitDelay() {
      const list = this.seg[this.state] || [];
      const dur = (list.length || 24) / cfg.fps;
      const real = (this.lib && this.lib.actions) ? this.lib.actions(this.atlas) : null;
      const r = real && real[this.state];
      if (r && this.lib && this.lib.pulsePos) {
        const pos = this.lib.pulsePos(this.atlas, r.from, r.count);
        if (pos !== null) return Math.max(0.04, Math.min(0.6, pos * dur));
      }
      return 0.12;   // 没有脉冲表时维持原手感
    }
  }

  class Game {
    constructor(lib) {
      this.lib = lib;
      this.canvas = document.getElementById('game');
      this.ctx = this.canvas.getContext('2d');
      this.keys = new Set();
      this.input = { left: 0, right: 0, atk: false, jump: false };
      this.player = null;
      this.enemyPool = [];
      this.enemies = [];
      this.bg = null;
      this.cam = 0;
      this.score = 0;
      this.combo = 0;
      this.comboTimer = 0;
      this.running = false;
      this.last = 0;
      this.spawnTimer = 0;
      this.over = false;
      this.resize();
      window.addEventListener('resize', () => this.resize());
      this.bindInput();
    }

    resize() {
      const dpr = Math.min(window.devicePixelRatio || 1, 2);
      this.dpr = dpr;
      this.W = innerWidth;
      this.H = innerHeight;
      this.canvas.width = Math.floor(this.W * dpr);
      this.canvas.height = Math.floor(this.H * dpr);
      this.canvas.style.width = this.W + 'px';
      this.canvas.style.height = this.H + 'px';
    }

    bindInput() {
      const map = { ArrowLeft: 'left', KeyA: 'left', ArrowRight: 'right', KeyD: 'right',
                    Space: 'jump', KeyK: 'jump', KeyJ: 'atk', KeyZ: 'atk' };
      addEventListener('keydown', e => {
        if (map[e.code]) { e.preventDefault(); this.keys.add(map[e.code]); if (map[e.code] === 'atk') this.doAttack(); if (map[e.code] === 'jump') this.doJump(); }
      });
      addEventListener('keyup', e => { if (map[e.code]) this.keys.delete(map[e.code]); });

      // 触摸摇杆
      const stick = document.getElementById('stick');
      const knob = document.getElementById('stick-knob');
      let active = null, cx = 0, cy = 0, R = 46;
      const start = e => {
        const t = e.changedTouches ? e.changedTouches[0] : e;
        active = t.identifier ?? 'm';
        const r = stick.getBoundingClientRect();
        cx = r.left + r.width / 2; cy = r.top + r.height / 2; R = r.width / 2.3;
        move(e);
      };
      const move = e => {
        if (active === null) return;
        const t = [...(e.changedTouches || [e])].find(x => (x.identifier ?? 'm') === active);
        if (!t) return;
        let dx = t.clientX - cx, dy = t.clientY - cy;
        const len = Math.hypot(dx, dy) || 1;
        const cl = Math.min(len, R);
        dx = dx / len * cl; dy = dy / len * cl;
        knob.style.transform = `translate(${dx}px,${dy}px)`;
        this.input.left = dx < -12 ? 1 : 0;
        this.input.right = dx > 12 ? 1 : 0;
        e.preventDefault();
      };
      const end = () => {
        active = null;
        knob.style.transform = 'translate(0,0)';
        this.input.left = this.input.right = 0;
      };
      stick.addEventListener('touchstart', start, { passive: false });
      stick.addEventListener('touchmove', move, { passive: false });
      stick.addEventListener('touchend', end);
      stick.addEventListener('touchcancel', end);

      document.getElementById('btn-atk').addEventListener('touchstart', e => { e.preventDefault(); this.doAttack(); });
      document.getElementById('btn-jump').addEventListener('touchstart', e => { e.preventDefault(); this.doJump(); });
      document.getElementById('btn-atk').addEventListener('click', () => this.doAttack());
      document.getElementById('btn-jump').addEventListener('click', () => this.doJump());
    }

    async start(onProgress) {
      document.getElementById('touch').classList.remove('hidden');
      document.getElementById('hud').classList.remove('hidden');

      const pFrames = await this.lib.atlas(cfg.playerAtlas, (d, t) => onProgress && onProgress('主角', d, t));
      const bgFrames = await this.lib.atlas(cfg.bgAtlas, (d, t) => onProgress && onProgress('场景', d, t));

      this.player = new Fighter(cfg.playerAtlas, pFrames, 2.2, this.lib);
      this.player.x = 200;
      this.player.hp = this.player.maxHp = 100;
      this.bg = bgFrames;

      // 敌人素材按需加载（每种取前 60 帧足矣）
      this.enemyPool = [];
      for (const e of cfg.enemies) {
        const frames = await this.lib.range(e.atlas, 0, Math.min(64, this.lib.frames(e.atlas).length),
          (d, t) => onProgress && onProgress('敌人 ' + e.atlas, d, t));
        this.enemyPool.push({ ...e, frames });
      }

      this.enemies = [];
      this.score = 0; this.combo = 0; this.cam = 0; this.over = false;
      this.spawnTimer = 0.6;
      this.running = true;
      this.last = performance.now();
      requestAnimationFrame(t => this.loop(t));
    }

    groundLine() { return this.H * cfg.groundY; }

    doAttack() {
      if (!this.running || this.over || !this.player) return;
      const p = this.player;
      if (p.attackCooldown > 0 || p.state === 'jump') return;
      const chain = ['atk1', 'atk2', 'atk3'];
      const next = p.state.startsWith('atk') ? chain[(chain.indexOf(p.state) + 1) % 3] : 'atk1';
      p.setState(next);
      p.attackCooldown = 0.34;
      p.hasHit = false;
      p.hitAt = p.hitDelay();   // 由引擎判定脉冲决定的命中时刻
      if (global.Sfx) global.Sfx.play('swing');
    }

    doJump() {
      if (!this.running || this.over || !this.player) return;
      const p = this.player;
      if (p.y <= 0.01) {
        p.vy = -cfg.jumpSpeed;
        p.setState('jump');
        if (global.Sfx) global.Sfx.play('jump');
      }
    }

    spawn() {
      const tpl = this.enemyPool[Math.floor(Math.random() * this.enemyPool.length)];
      const f = new Fighter(tpl.atlas, tpl.frames, tpl.scale, this.lib);
      f.x = this.cam + this.W * (0.9 + Math.random() * 0.6);
      f.hp = f.maxHp = tpl.hp;
      f.speed = tpl.speed;
      f.isEnemy = true;
      this.enemies.push(f);
    }

    update(dt) {
      const p = this.player;
      if (!p) return;

      p.attackCooldown = Math.max(0, p.attackCooldown - dt);
      p.t += dt;
      p.animT += dt;

      // 输入
      const k = this.keys;
      const left = this.input.left || k.has('left');
      const right = this.input.right || k.has('right');
      if (p.state !== 'atk1' && p.state !== 'atk2' && p.state !== 'atk3') {
        if (left || right) {
          p.vx = (right ? 1 : -1) * cfg.moveSpeed;
          p.face = right ? 1 : -1;
          if (p.y <= 0.01) p.setState('run');
        } else {
          p.vx = 0;
          if (p.y <= 0.01) p.setState('idle');
        }
      } else {
        p.vx *= 0.55;
      }

      p.x = Math.max(60, Math.min(cfg.worldWidth - 60, p.x + p.vx * dt));

      // 垂直
      p.vy += cfg.gravity * dt;
      p.y -= p.vy * dt;
      if (p.y <= 0) { p.y = 0; p.vy = 0; if (p.state === 'jump') p.setState(left || right ? 'run' : 'idle'); }

      // 攻击判定
      if (p.state.startsWith('atk') && !p.hasHit && p.t >= (p.hitAt || 0.12)) {
        p.hasHit = true;
        const hx = p.x + p.face * 90, hy = -p.y;
        for (const e of this.enemies) {
          if (e.dead) continue;
          if (Math.abs(e.x - hx) < 95 && Math.abs(e.y - hy) < 90) {
            e.hp -= 1;
            e.setState('hit');
            e.hitFlash = 0.18;
            this.combo++; this.comboTimer = 1.4;
            this.updateCombo();
            if (global.Sfx) {
              global.Sfx.play(this.combo >= 2 ? 'combo' : 'hit');
            }
            if (e.hp <= 0) {
              e.dead = true; e.setState('die'); this.score += 100 + this.combo * 10; this.updateScore();
              if (global.Sfx) global.Sfx.play('monsterDie');
            }
          }
        }
      }

      // 敌人
      for (const e of this.enemies) {
        if (e.dead) { e.t += dt; e.animT += dt; continue; }
        e.animT += dt; e.t += dt;
        const dir = Math.sign(p.x - e.x) || 1;
        e.face = dir;
        if (!(e.state === 'hit' && e.t < 0.25)) {
          e.x += dir * e.speed * dt;
          e.setState('run');
        }
        // 接触伤害
        if (Math.abs(e.x - p.x) < 56 && Math.abs(e.y - p.y) < 70 && p.hitCooldown !== true) {
          p.hp -= 6; p.setState('hit'); p.t = 0; p.hitCooldown = true;
          if (global.Sfx) global.Sfx.play('hurt');
          setTimeout(() => { p.hitCooldown = false; }, 500);
          this.updateHp();
          if (p.hp <= 0) {
            p.hp = 0; p.setState('die'); this.over = true; this.showOver();
            if (global.Sfx) global.Sfx.play('die');
          }
        }
      }
      this.enemies = this.enemies.filter(e => !(e.dead && e.t > 1.2));

      if (this.comboTimer > 0) {
        this.comboTimer -= dt;
        if (this.comboTimer <= 0) { this.combo = 0; this.updateCombo(); }
      }

      this.spawnTimer -= dt;
      if (this.spawnTimer <= 0 && this.enemies.length < 6) {
        this.spawn(); this.spawnTimer = 1.1 + Math.random();
      }

      // 摄像机
      const target = p.x - this.W * 0.42;
      this.cam += (target - this.cam) * Math.min(1, dt * 6);
      this.cam = Math.max(0, Math.min(cfg.worldWidth - this.W, this.cam));

      if (p.state === 'atk1' && p.t > 0.45) p.setState('idle');
      if (p.state === 'atk2' && p.t > 0.45) p.setState('idle');
      if (p.state === 'atk3' && p.t > 0.5) p.setState('idle');
      if (p.state === 'hit' && p.t > 0.4) p.setState('idle');
    }

    updateHp() {
      const p = this.player;
      const pct = Math.max(0, p.hp / p.maxHp);
      document.getElementById('hp').style.width = (pct * 100) + '%';
      document.getElementById('hp-txt').textContent = Math.max(0, Math.round(p.hp));
    }
    updateScore() { document.getElementById('score').textContent = 'SCORE ' + this.score; }
    updateCombo() {
      const el = document.getElementById('combo');
      if (this.combo >= 2) { el.textContent = this.combo + ' HIT'; el.classList.add('show'); }
      else el.classList.remove('show');
    }

    showOver() {
      const el = document.getElementById('combo');
      el.textContent = '败北';
      el.classList.add('show');
      setTimeout(() => { el.classList.remove('show'); this.reset(); }, 1600);
    }

    reset() {
      document.getElementById('touch').classList.add('hidden');
      document.getElementById('hud').classList.add('hidden');
      this.running = false;
      document.getElementById('menu').classList.remove('hidden');
    }

    loop(now) {
      const dt = Math.min(0.05, (now - this.last) / 1000);
      this.last = now;
      if (this.running) { this.update(dt); this.render(); }
      if (this.running) requestAnimationFrame(t => this.loop(t));
    }

    render() {
      const ctx = this.ctx, dpr = this.dpr, W = this.W, H = this.H;
      ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
      ctx.clearRect(0, 0, W, H);

      // 背景（视差 0.35）
      if (this.bg && this.bg.length) {
        const idx = Math.floor(performance.now() / 70) % this.bg.length;
        const img = this.bg[idx];
        const par = 0.35;
        const scale = Math.max(W / img.width, (H * 0.9) / img.height);
        const w = img.width * scale, h = img.height * scale;
        const off = -(this.cam * par) % w;
        ctx.imageSmoothingEnabled = true;
        for (let x = off - w; x < W + w; x += w) ctx.drawImage(img, x, H * cfg.groundY - h, w, h);
      }

      // 地面
      const gy = this.groundLine();
      const g = ctx.createLinearGradient(0, gy, 0, H);
      g.addColorStop(0, '#1a1f16');
      g.addColorStop(1, '#07080a');
      ctx.fillStyle = g;
      ctx.fillRect(0, gy, W, H - gy);
      ctx.strokeStyle = 'rgba(216,180,106,.25)';
      ctx.beginPath(); ctx.moveTo(0, gy); ctx.lineTo(W, gy); ctx.stroke();

      // 敌人
      const drawFighter = (f, shadow) => {
        const img = f.currentFrame();
        if (!img) return;
        const sx = f.x - this.cam;
        const baseY = gy - f.y;
        const w = img.width * f.scale, h = img.height * f.scale;
        ctx.save();
        ctx.imageSmoothingEnabled = false;
        if (shadow) {
          ctx.globalAlpha = 0.28;
          ctx.fillStyle = '#000';
          ctx.beginPath();
          ctx.ellipse(sx, baseY + 2, w * 0.34, 6, 0, 0, Math.PI * 2);
          ctx.fill();
          ctx.globalAlpha = 1;
        }
        ctx.translate(sx, baseY);
        ctx.scale(f.face, 1);
        if (f.hitFlash > 0) {
          ctx.globalAlpha = 0.85;
        }
        ctx.drawImage(img, -w / 2, -h, w, h);
        ctx.restore();
        if (f.hitFlash > 0) {
          f.hitFlash -= 0.016;
          ctx.save();
          ctx.globalCompositeOperation = 'lighter';
          ctx.fillStyle = 'rgba(255,120,90,.18)';
          ctx.fillRect(sx - w / 2, baseY - h, w, h);
          ctx.restore();
        }
        if (f.isEnemy && !f.dead && f.hp < f.maxHp) {
          const bw = 40;
          ctx.fillStyle = 'rgba(0,0,0,.6)';
          ctx.fillRect(sx - bw / 2, baseY - h - 10, bw, 4);
          ctx.fillStyle = '#c9382e';
          ctx.fillRect(sx - bw / 2, baseY - h - 10, bw * (f.hp / f.maxHp), 4);
        }
      };

      this.enemies.forEach(e => drawFighter(e, true));
      if (this.player) drawFighter(this.player, true);
    }
  }

  global.Game = Game;
})(window);