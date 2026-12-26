// Starts GymMane on the phone: first the on-device storage (sw.js), then the
// app. Also the few iPhone abilities Flutter's web engine doesn't cover.
(function () {
  'use strict';
  window.gmOnDevice = true;

  // ---- one size for what is drawn and what can be touched
  // Flutter swaps the viewport tag for its own, without viewport-fit=cover. On a
  // home screen app iOS then resizes the page while it runs and the buttons end
  // up drawn lower than where they react.
  var content = Object.getOwnPropertyDescriptor(HTMLMetaElement.prototype, 'content');
  Object.defineProperty(HTMLMetaElement.prototype, 'content', {
    configurable: true,
    enumerable: true,
    get: content.get,
    set: function (v) {
      if (/width=device-width/.test(v) && !/viewport-fit/.test(v)) v += ', viewport-fit=cover';
      content.set.call(this, v);
    },
  });
  // iOS can report a page shorter than the screen here; Flutter must measure the
  // same box that receives the touches.
  if (navigator.standalone) {
    document.documentElement.classList.add('gm-app');
    Object.defineProperty(document.documentElement, 'clientHeight', {
      configurable: true,
      get: function () { return Math.round(document.body.getBoundingClientRect().height); },
    });
  }
  // Closing the keyboard can leave the page scrolled a little.
  if (window.visualViewport) {
    window.visualViewport.addEventListener('resize', function () {
      if (window.visualViewport.height > window.innerHeight - 80 && (window.scrollY || window.visualViewport.offsetTop)) window.scrollTo(0, 0);
    });
  }

  // ---- start
  function startApp() {
    var s = document.createElement('script');
    s.src = 'flutter_bootstrap.js';
    document.body.appendChild(s);
  }

  function until(target, event, ms) {
    return new Promise(function (ok) {
      var t = setTimeout(ok, ms);
      target.addEventListener(event, function () { clearTimeout(t); ok(); }, { once: true });
    });
  }

  async function boot() {
    var sw = navigator.serviceWorker;
    if (!sw) return startApp();
    var known = localStorage.getItem('gm_sw') === '1';
    try {
      var reg = await sw.register('sw.js', { updateViaCache: 'none' });
      if (reg.waiting && sw.controller) {
        // A new version finished downloading last time: switch before starting.
        var changed = until(sw, 'controllerchange', 5000);
        reg.waiting.postMessage('activate');
        await changed;
      }
      if (!sw.controller) await until(sw, 'controllerchange', known ? 5000 : 180000);
    } catch (e) {
      console.warn('GymMane storage', e);
    }
    if (!sw.controller && known && !sessionStorage.getItem('gm_retry')) {
      // The data is there but not reachable yet; opening empty would look like a loss.
      sessionStorage.setItem('gm_retry', '1');
      return location.reload();
    }
    if (sw.controller) {
      localStorage.setItem('gm_sw', '1');
      sessionStorage.removeItem('gm_retry');
    }
    if (navigator.storage && navigator.storage.persist) navigator.storage.persist().catch(function () {});
    startApp();
  }

  window.addEventListener('flutter-first-frame', function () {
    setTimeout(function () {
      var c = navigator.serviceWorker && navigator.serviceWorker.controller;
      if (c) c.postMessage('warm');
    }, 3000);
  });

  // ---- notch and home bar
  var probe = document.createElement('div');
  probe.style.cssText = 'position:fixed;visibility:hidden;pointer-events:none;width:0;height:0;' +
    'padding:env(safe-area-inset-top) env(safe-area-inset-right) env(safe-area-inset-bottom) env(safe-area-inset-left)';
  document.body.appendChild(probe);
  window.gmSafeArea = function (side) {
    return parseFloat(getComputedStyle(probe)['padding' + side]) || 0;
  };

  // ---- keep the screen on
  var wantAwake = false, lock = null;
  async function hold() {
    if (!wantAwake || lock || !navigator.wakeLock || document.visibilityState !== 'visible') return;
    try {
      var l = await navigator.wakeLock.request('screen');
      if (!wantAwake) return l.release();
      lock = l;
      l.addEventListener('release', function () { if (lock === l) lock = null; });
    } catch (_) {}
  }
  window.gmKeepAwake = function (on) {
    wantAwake = on;
    if (on) hold();
    else if (lock) { lock.release(); lock = null; }
  };

  // ---- sounds: iOS only lets a page make noise after a touch, once unlocked it keeps working
  var audio = null, playing = null;
  function unlock() {
    try {
      if (!audio) {
        if (navigator.audioSession) navigator.audioSession.type = 'transient';
        audio = new (window.AudioContext || window.webkitAudioContext)();
      }
      if (audio.state !== 'running') audio.resume().catch(function () {});
    } catch (_) {}
  }
  ['touchend', 'pointerup', 'keydown'].forEach(function (e) {
    window.addEventListener(e, unlock, { capture: true, passive: true });
  });
  window.gmPlay = async function (bytes, volume) {
    unlock();
    if (!audio) return;
    try {
      var sound = await audio.decodeAudioData(bytes.slice().buffer);
      if (playing) try { playing.stop(); } catch (_) {}
      var gain = audio.createGain();
      gain.gain.value = volume;
      playing = audio.createBufferSource();
      playing.buffer = sound;
      playing.connect(gain).connect(audio.destination);
      playing.start();
    } catch (_) {}
  };
  window.gmStop = function () {
    if (playing) try { playing.stop(); } catch (_) {}
    playing = null;
  };

  document.addEventListener('visibilitychange', function () {
    if (document.visibilityState !== 'visible') return;
    hold();
    if (audio && audio.state !== 'running') audio.resume().catch(function () {});
  });

  // ---- saving files goes through the share sheet, home screen apps can't download
  var queue = [], flushing = false;
  window.gmShare = function (name, bytes, mime) {
    if (!/iPhone|iPad|iPod/.test(navigator.userAgent) || !navigator.canShare) return false;
    var f = new File([bytes.slice()], name, { type: mime });
    if (!navigator.canShare({ files: [f] })) return false;
    queue.push(f);
    if (!flushing) {
      flushing = true;
      setTimeout(function () {
        var files = queue;
        queue = [];
        flushing = false;
        navigator.share({ files: files }).catch(function (e) {
          // Making the file took longer than iOS remembers the tap, so ask for another.
          if (e.name === 'NotAllowedError') ask(files);
        });
      }, 0);
    }
    return true;
  };
  function ask(files) {
    var lang = (navigator.language || '').slice(0, 2);
    var label = { es: 'Guardar archivo', fr: 'Enregistrer le fichier', it: 'Salva file', de: 'Datei sichern',
      pt: 'Salvar arquivo', ar: 'حفظ الملف' }[lang] || 'Save file';
    var veil = document.createElement('div');
    veil.style.cssText = 'position:fixed;inset:0;z-index:20;display:flex;align-items:flex-end;justify-content:center;' +
      'background:rgba(0,0,0,.55);padding:0 20px calc(28px + env(safe-area-inset-bottom))';
    var b = document.createElement('button');
    b.textContent = label;
    b.style.cssText = 'width:100%;max-width:420px;height:56px;border:0;border-radius:28px;background:#F2EEE9;color:#0A0A0A;' +
      'font:700 17px -apple-system,sans-serif';
    veil.appendChild(b);
    veil.addEventListener('click', function (e) {
      veil.remove();
      if (e.target === b) navigator.share({ files: files }).catch(function () {});
    });
    document.body.appendChild(veil);
  }

  boot();
})();
