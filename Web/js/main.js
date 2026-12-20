/* 入口：初始化素材库、菜单、图鉴与 PWA */
(function () {
  'use strict';

  const $ = id => document.getElementById(id);

  // 素材目录：与本工程 Assets/Extracted 同级
  const BASE = new URL('../Assets/Extracted/', location.href).href;

  const boot = async () => {
    let lib;
    try {
      lib = await new AssetLib(BASE).init();
    } catch (err) {
      $('load-txt').textContent = '素材加载失败：' + err.message + '\n请通过 http(s) 打开，不要直接双击 index.html';
      return;
    }

    const st = lib.stats();
    $('loading').classList.add('hidden');
    $('menu').classList.remove('hidden');
    $('asset-stat').textContent = `素材：${st.atlases} 组图集 / ${st.frames} 帧 / ${(st.bytes / 1048576).toFixed(1)} MB`;

    const gallery = new Gallery(lib);
    const game = new Game(lib);

    $('btn-play').addEventListener('click', async () => {
      if (window.Sfx) window.Sfx.play('uiOk');
      $('menu').classList.add('hidden');
      $('loading').classList.remove('hidden');
      $('load-txt').textContent = '载入战斗素材…';
      await game.start((label, d, t) => {
        $('load-txt').textContent = `${label}  ${d}/${t}`;
      });
      $('loading').classList.add('hidden');
      $('hud').classList.remove('hidden');
      $('touch').classList.remove('hidden');
      game.updateHp(); game.updateScore();
    });

    $('btn-gallery').addEventListener('click', () => {
      if (window.Sfx) window.Sfx.play('uiMove');
      $('menu').classList.add('hidden');
      gallery.open();
    });

    $('btn-about').addEventListener('click', () => {
      if (window.Sfx) window.Sfx.play('uiMove');
      $('menu').classList.add('hidden');
      $('about').classList.remove('hidden');
    });

    $('gal-back').addEventListener('click', () => {
      $('gallery').classList.add('hidden');
      $('menu').classList.remove('hidden');
    });
    $('about-back').addEventListener('click', () => {
      $('about').classList.add('hidden');
      $('menu').classList.remove('hidden');
    });

    if ('serviceWorker' in navigator) {
      navigator.serviceWorker.register('sw.js').catch(() => {});
    }
  };

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', boot);
  } else {
    boot();
  }
})();