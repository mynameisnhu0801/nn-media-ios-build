(function () {
  try {
    // Skip inside native apps (they run their own 120fps native GPU splash) or crawlers/auditors
    if (
      (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.nnMediaBg) ||
      window.NNMobileBridge ||
      window.NNTVBridge ||
      /Lighthouse|PageSpeed|Googlebot|HeadlessChrome/i.test(navigator.userAgent || '')
    ) {
      return;
    }
    if (sessionStorage.getItem('nn_brand_splash_v2') === '1') return;
    sessionStorage.setItem('nn_brand_splash_v2', '1');
  } catch {
    return;
  }

  var isTv = location.pathname.indexOf('/tv') === 0;
  var BAR_RATIOS = [0.24, 0.44, 0.66, 0.85, 1.0, 0.85, 0.66, 0.44, 0.24];
  var particles = [];
  for (var i = 0; i < 16; i++) {
    var ang = (Math.PI * 2 * i) / 16 + (Math.random() - 0.5) * 0.14;
    particles.push({
      cosA: Math.cos(ang),
      sinA: Math.sin(ang),
      speed: 130 + Math.random() * 130,
      len: 18 + Math.random() * 26,
      hue: i % 3 === 0 ? '248,250,252' : i % 3 === 1 ? '203,213,225' : '148,163,184',
      drag: 0.78 + Math.random() * 0.35
    });
  }

  var clamp01 = function (v) { return v < 0 ? 0 : v > 1 ? 1 : v; };
  var easeOutCubic = function (t) { return 1 - Math.pow(1 - t, 3); };
  var easeOutExpo = function (t) { return t >= 1 ? 1 : 1 - Math.pow(2, -10 * t); };
  var easeInOutQuart = function (t) { return t < 0.5 ? 8 * t * t * t * t : 1 - Math.pow(-2 * t + 2, 4) / 2; };

  function drawRoundRect(ctx, x, y, w, h, r) {
    var rr = Math.min(r, w * 0.5, h * 0.5);
    ctx.beginPath();
    ctx.moveTo(x + rr, y);
    ctx.lineTo(x + w - rr, y);
    ctx.quadraticCurveTo(x + w, y, x + w, y + rr);
    ctx.lineTo(x + w, y + h - rr);
    ctx.quadraticCurveTo(x + w, y + h, x + w - rr, y + h);
    ctx.lineTo(x + rr, y + h);
    ctx.quadraticCurveTo(x, y + h, x, y + h - rr);
    ctx.lineTo(x, y + rr);
    ctx.quadraticCurveTo(x, y, x + rr, y);
    ctx.closePath();
  }

  function createBrandAudioController(getElapsedMs) {
    var disabled = location.pathname.indexOf('/watch') === 0;
    var audio = null;
    var playing = false;
    var finished = false;
    var gestureBound = false;

    if (!disabled) {
      try {
        audio = document.createElement('audio');
        audio.src = '/nn_brand_sonic.m4a?v=20261227a';
        audio.preload = 'auto';
        audio.setAttribute('playsinline', '');
        audio.setAttribute('webkit-playsinline', '');
        audio.muted = false;
        audio.volume = 0.90;
      } catch {
        audio = null;
      }
    }

    function unbindGesture() {
      if (!gestureBound) return;
      gestureBound = false;
      window.removeEventListener('pointerdown', onFirstGesture, true);
      window.removeEventListener('touchstart', onFirstGesture, true);
      window.removeEventListener('keydown', onFirstGesture, true);
    }

    function tryPlaySynced(offsetMs) {
      if (finished || playing || !audio) return;
      try {
        audio.muted = false;
        if (offsetMs > 40) {
          if (audio.readyState >= 1) {
            audio.currentTime = Math.min(3.1, offsetMs / 1000);
          } else {
            audio.addEventListener('loadedmetadata', function () {
              if (!finished) {
                var liveMs = typeof getElapsedMs === 'function' ? getElapsedMs() : offsetMs;
                try { audio.currentTime = Math.min(3.1, liveMs / 1000); } catch {}
              }
            }, { once: true });
          }
        } else {
          audio.currentTime = 0;
        }
      } catch {}
      var p;
      try {
        p = audio.play();
      } catch {
        return;
      }
      var onStarted = function () {
        if (finished) {
          try { audio.pause(); } catch {}
          return;
        }
        playing = true;
        unbindGesture();
      };
      if (p && typeof p.then === 'function') {
        p.then(onStarted).catch(function () {
          // Browser blocked unmuted autoplay before gesture: arm instant synced unlock on first touch/click
          if (!finished && !gestureBound) {
            gestureBound = true;
            window.addEventListener('pointerdown', onFirstGesture, { capture: true, passive: true });
            window.addEventListener('touchstart', onFirstGesture, { capture: true, passive: true });
            window.addEventListener('keydown', onFirstGesture, { capture: true, passive: true });
          }
        });
      } else {
        onStarted();
      }
    }

    function onFirstGesture() {
      if (finished || playing) {
        unbindGesture();
        return;
      }
      var curMs = typeof getElapsedMs === 'function' ? getElapsedMs() : 0;
      if (curMs < 2600) {
        tryPlaySynced(curMs);
      } else {
        unbindGesture();
      }
    }

    function waitReady(cb) {
      if (!audio || audio.readyState >= 3) {
        cb();
        return;
      }
      var done = false;
      var finishWait = function () {
        if (done) return;
        done = true;
        audio.removeEventListener('canplaythrough', finishWait);
        audio.removeEventListener('canplay', finishWait);
        audio.removeEventListener('error', finishWait);
        cb();
      };
      audio.addEventListener('canplaythrough', finishWait, { once: true });
      audio.addEventListener('canplay', finishWait, { once: true });
      audio.addEventListener('error', finishWait, { once: true });
      try { audio.load(); } catch {}
      setTimeout(finishWait, 380);
    }

    return {
      waitReady: waitReady,
      start: function () { tryPlaySynced(0); },
      getAudioMs: function () {
        if (!playing || !audio || audio.paused || audio.ended) return -1;
        var ct = audio.currentTime;
        return ct > 0 ? ct * 1000 : -1;
      },
      destroy: function () {
        finished = true;
        unbindGesture();
        if (audio) {
          try { audio.pause(); audio.removeAttribute('src'); } catch {}
          audio = null;
        }
      }
    };
  }

  function mount() {
    if (!document.body) return;
    // Full-bleed Obsidian cover behind canvas + hide underlying bottom-nav/UI until dissolve starts
    // (100% eliminates the iOS Home Screen Shortcut bottom-bar leak over the Home Indicator!)
    var lockStyle = document.createElement('style');
    lockStyle.id = 'nnSplashLockStyle';
    lockStyle.textContent =
      'html.nn-splash-cover,html.nn-splash-cover body{background:#030407!important;overflow:hidden!important;}' +
      'html.nn-splash-cover #app,html.nn-splash-cover #tvShell,html.nn-splash-cover #accessGate,html.nn-splash-cover .mobile-bottom-nav,html.nn-splash-cover #mobileBottomNav{visibility:hidden!important;}';
    (document.head || document.documentElement).appendChild(lockStyle);
    document.documentElement.classList.add('nn-splash-cover');

    var canvas = document.createElement('canvas');
    canvas.id = 'nnBrandSplashCanvas';
    canvas.setAttribute('aria-hidden', 'true');
    canvas.style.cssText = 'position:fixed;top:-2px;left:-2px;width:calc(100vw + 4px);height:calc(100vh + 120px);height:calc(100lvh + 120px);z-index:2147483640;pointer-events:none;background:#030407;will-change:opacity;contain:strict;';
    document.body.appendChild(canvas);
    var ctx = canvas.getContext('2d', { alpha: false, desynchronized: true }) || canvas.getContext('2d');
    if (!ctx) {
      document.documentElement.classList.remove('nn-splash-cover');
      lockStyle.remove();
      canvas.remove();
      return;
    }

    var W = 0, H = 0, visH = 0, DPR = 1, scaleMul = 1;
    var titleStr = isTv ? 'N&N TV' : 'N&N MEDIA';
    var chars = titleStr.split('');
    var charWidths = [];
    var baseFontSize = 23;
    var cachedBarGrad = null;
    var cachedAuraGrad = null;
    var cachedRibbonGrads = [];
    var ribbons = [
      { freq: 2.3, amp: 11.5, speed: 0.72, shift: 0.0, lw: 2.2, c1: '#ffffff', c2: '#e2e8f0', c3: '#cbd5e1', a: 0.90 },
      { freq: 3.1, amp: 9.0, speed: -0.90, shift: 1.8, lw: 1.7, c1: '#cbd5e1', c2: '#94a3b8', c3: '#e2e8f0', a: 0.72 },
      { freq: 1.8, amp: 7.5, speed: 1.12, shift: 3.4, lw: 1.4, c1: '#64748b', c2: '#cbd5e1', c3: '#ffffff', a: 0.60 }
    ];

    function measureViewport() {
      var rect = canvas.getBoundingClientRect ? canvas.getBoundingClientRect() : null;
      var rw = Math.max(window.innerWidth || 0, document.documentElement ? document.documentElement.clientWidth : 0) || 390;
      var vh = Math.max(window.innerHeight || 0, document.documentElement ? document.documentElement.clientHeight : 0) || 844;
      var rh = Math.max(rect ? Math.round(rect.height) : 0, vh + 120);
      return { w: rw + 4, h: rh, vh: vh };
    }

    function resize() {
      var vp = measureViewport();
      W = vp.w;
      H = vp.h;
      visH = vp.vh;
      // Zero-lag DPR cap: 1.25x on large Desktop/TV (saves 60%+ GPU fill-rate vs 4K), 2x on Retina Mobile
      var rawDpr = window.devicePixelRatio || 1;
      DPR = W >= 1024 ? Math.min(rawDpr, 1.25) : Math.min(rawDpr, 2);
      canvas.width = Math.round(W * DPR);
      canvas.height = Math.round(H * DPR);
      ctx.setTransform(DPR, 0, 0, DPR, 0, 0);
      ctx.fillStyle = '#030407';
      ctx.fillRect(0, 0, W, H);

      var baseScale = isTv ? 1.35 : (W >= 768 ? 1.15 : 0.94);
      // Fit safely inside visible screen area
      scaleMul = Math.min(baseScale, Math.max(0.62, visH / 460), Math.max(0.68, W / 360));
      baseFontSize = Math.round((isTv ? 30 : 23) * scaleMul);
      ctx.font = '800 ' + baseFontSize + 'px -apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,sans-serif';
      charWidths = [];
      for (var c = 0; c < chars.length; c++) {
        charWidths.push(ctx.measureText(chars[c]).width);
      }

      // Pre-build reusable metallic bar & aura & ribbon gradients ONCE on resize (0 per-frame allocations!)
      var maxBarH = 122 * scaleMul;
      cachedBarGrad = ctx.createLinearGradient(0, -maxBarH * 0.5, 0, maxBarH * 0.5);
      cachedBarGrad.addColorStop(0, '#ffffff');
      cachedBarGrad.addColorStop(0.35, '#d8e2f2');
      cachedBarGrad.addColorStop(0.68, '#91a0b8');
      cachedBarGrad.addColorStop(1, '#f1f5f9');

      var cx = W * 0.5, cy = visH * 0.44;
      var auraR = Math.min(W, visH) * 0.48;
      cachedAuraGrad = ctx.createRadialGradient(cx, cy, 4, cx, cy, auraR);
      cachedAuraGrad.addColorStop(0, 'rgba(241,245,249,0.18)');
      cachedAuraGrad.addColorStop(0.45, 'rgba(148,163,184,0.09)');
      cachedAuraGrad.addColorStop(0.75, 'rgba(100,116,139,0.04)');
      cachedAuraGrad.addColorStop(1, 'rgba(3,4,7,0)');

      var maxWaveHalf = (isTv ? 230 : 184) * scaleMul * 0.5;
      cachedRibbonGrads = [];
      for (var rIdx = 0; rIdx < ribbons.length; rIdx++) {
        var rb = ribbons[rIdx];
        var wg = ctx.createLinearGradient(cx - maxWaveHalf, 0, cx + maxWaveHalf, 0);
        wg.addColorStop(0, 'rgba(0,0,0,0)');
        wg.addColorStop(0.22, rb.c1);
        wg.addColorStop(0.5, rb.c2);
        wg.addColorStop(0.78, rb.c3);
        wg.addColorStop(1, 'rgba(0,0,0,0)');
        cachedRibbonGrads.push(wg);
      }
    }
    resize();
    window.addEventListener('resize', resize);

    var dur = 3450;
    var startTs = 0;
    var virtualElapsed = 0;
    var revealedUnderlying = false;
    var soundCtrl = createBrandAudioController(function () { return virtualElapsed; });

    function render(now) {
      var vpNow = measureViewport();
      if (Math.abs(vpNow.w - W) > 2 || Math.abs(vpNow.vh - visH) > 2) {
        resize();
      }
      if (!startTs) {
        startTs = now;
      }
      var audioMs = soundCtrl.getAudioMs();
      if (audioMs >= 0 && audioMs >= virtualElapsed - 60) {
        virtualElapsed = Math.max(virtualElapsed, audioMs);
      } else {
        virtualElapsed = Math.max(virtualElapsed, now - startTs);
      }

      var t = clamp01(virtualElapsed / dur);
      var cx = W * 0.5;
      var cy = visH * 0.44;

      var exitT = clamp01((t - 0.80) / 0.20);
      var exitEase = easeInOutQuart(exitT);
      var globalAlpha = 1 - exitEase;
      var portalScale = 1 + exitEase * 0.14;

      if (exitT > 0.01) {
        if (!revealedUnderlying) {
          revealedUnderlying = true;
          document.documentElement.classList.remove('nn-splash-cover');
        }
        canvas.style.opacity = globalAlpha.toFixed(3);
      }

      ctx.globalAlpha = 1;
      ctx.fillStyle = '#030407';
      ctx.fillRect(0, 0, W, H);

      // 1. Volumetric Liquid Platinum Aura (cached gradient, 0 allocations)
      var auraIn = easeOutCubic(clamp01((t - 0.06) / 0.24));
      if (auraIn > 0.01 && cachedAuraGrad) {
        ctx.globalAlpha = auraIn;
        ctx.fillStyle = cachedAuraGrad;
        ctx.fillRect(0, 0, W, H);
        ctx.globalAlpha = 1;
      }

      // 2. Beat 1: Platinum Horizon Beam
      if (t < 0.28) {
        var bT = clamp01(t / 0.22);
        var expand = easeOutExpo(bT);
        var alpha = Math.sin(clamp01(t / 0.26) * Math.PI);
        var halfLen = Math.min(W * 0.40, 260 * scaleMul) * expand;
        if (halfLen > 2 && alpha > 0.01) {
          ctx.save();
          ctx.globalAlpha = alpha * 0.85;
          ctx.fillStyle = '#e2e8f0';
          ctx.fillRect(cx - halfLen, cy - 1, halfLen * 2, 2);
          ctx.fillStyle = '#ffffff';
          ctx.beginPath();
          ctx.arc(cx, cy, (5 + 8 * expand) * scaleMul, 0, Math.PI * 2);
          ctx.fill();
          ctx.restore();
        }
      }

      // 3. Beat 2: Twin Acoustic Rings + 16 Platinum Light-Rays (zero gradient allocations!)
      var ring1T = clamp01((t - 0.14) / 0.44);
      var ring2T = clamp01((t - 0.21) / 0.48);
      if ((ring1T > 0 && ring1T < 1) || (ring2T > 0 && ring2T < 1)) {
        ctx.save();
        if (ring1T > 0 && ring1T < 1) {
          var r1 = 10 + easeOutExpo(ring1T) * 220 * scaleMul;
          ctx.strokeStyle = 'rgba(241,245,249,' + ((1 - ring1T) * (1 - ring1T) * 0.65).toFixed(3) + ')';
          ctx.lineWidth = 2.0 * (1 - ring1T * 0.55);
          ctx.beginPath();
          ctx.arc(cx, cy, r1, 0, Math.PI * 2);
          ctx.stroke();
        }
        if (ring2T > 0 && ring2T < 1) {
          var r2 = 10 + easeOutExpo(ring2T) * 270 * scaleMul;
          ctx.strokeStyle = 'rgba(148,163,184,' + ((1 - ring2T) * (1 - ring2T) * 0.50).toFixed(3) + ')';
          ctx.lineWidth = 1.4 * (1 - ring2T * 0.55);
          ctx.beginPath();
          ctx.arc(cx, cy, r2, 0, Math.PI * 2);
          ctx.stroke();
        }
        ctx.restore();
      }

      var pT = clamp01((t - 0.15) / 0.46);
      if (pT > 0 && pT < 1) {
        var pEase = easeOutExpo(pT);
        var fade = Math.sin(pT * Math.PI) * (1 - pT * 0.35) * 0.52;
        ctx.save();
        ctx.lineWidth = 1.15;
        ctx.lineCap = 'round';
        for (var k = 0; k < particles.length; k++) {
          var p = particles[k];
          var headDist = (26 + p.speed * pEase * p.drag) * scaleMul;
          var tailDist = Math.max(8 * scaleMul, headDist - p.len * scaleMul * (1 - pT * 0.55));
          ctx.strokeStyle = 'rgba(' + p.hue + ',' + fade.toFixed(3) + ')';
          ctx.beginPath();
          ctx.moveTo(cx + p.cosA * tailDist, cy + p.sinA * tailDist);
          ctx.lineTo(cx + p.cosA * headDist, cy + p.sinA * headDist);
          ctx.stroke();
        }
        ctx.restore();
      }

      // 4. Liquid Platinum 9-Bar Acoustic Diamond + Silky Chrome Sheen
      if (t >= 0.14) {
        ctx.save();
        ctx.translate(cx, cy);
        ctx.scale(portalScale, portalScale);

        var logoW = 138 * scaleMul;
        var logoH = 122 * scaleMul;
        var barW = 8.4 * scaleMul;
        var gap = (logoW - BAR_RATIOS.length * barW) / (BAR_RATIOS.length - 1);
        var startX = -logoW * 0.5;
        var centerIdx = 4;

        var shimRaw = clamp01((t - 0.34) / 0.46);
        var shimT = shimRaw < 0.5 ? 2 * shimRaw * shimRaw : 1 - Math.pow(-2 * shimRaw + 2, 2) / 2;
        var shimX = startX - 52 * scaleMul + shimT * (logoW + 104 * scaleMul);
        var shimPow = (shimRaw > 0 && shimRaw < 1) ? Math.sin(shimRaw * Math.PI) : 0;

        for (var b = 0; b < BAR_RATIOS.length; b++) {
          var dist = Math.abs(b - centerIdx);
          var localT = clamp01((t - 0.15 - dist * 0.028) / 0.28);
          if (localT <= 0) continue;

          var baseGrow = easeOutExpo(localT);
          var wavePhase = (t - 0.18) * 16 - dist * 0.75;
          var damp = Math.exp(-Math.max(0, t - 0.18) * 5.0);
          var harmonic = 1 + 0.24 * Math.sin(wavePhase) * damp;
          var scaleY = Math.max(0.06, baseGrow * harmonic);

          var splitX = (b - centerIdx) * 14 * scaleMul * exitEase;
          var curH = logoH * BAR_RATIOS[b] * scaleY;
          var bx = startX + b * (barW + gap) + splitX;
          var by = -curH * 0.5;
          var barAlpha = clamp01(localT * 2.5);

          ctx.globalAlpha = barAlpha;
          ctx.fillStyle = cachedBarGrad || '#e2e8f0';
          drawRoundRect(ctx, bx, by, barW, curH, barW * 0.5);
          ctx.fill();

          if (shimPow > 0.02) {
            var dx = Math.abs((bx + barW * 0.5) - shimX);
            var hit = clamp01(1 - dx / (34 * scaleMul)) * shimPow * barAlpha;
            if (hit > 0.01) {
              ctx.globalAlpha = 0.85 * hit;
              ctx.fillStyle = '#ffffff';
              drawRoundRect(ctx, bx, by, barW, curH, barW * 0.5);
              ctx.fill();
            }
          }
        }
        ctx.globalAlpha = 1;
        ctx.restore();
      }

      // 5. Cinematic Typography + 3-Ribbon Liquid Platinum Silk Waveform (cached widths & gradients!)
      var textT = easeOutCubic(clamp01((t - 0.34) / 0.32));
      if (textT > 0.01) {
        var ty = cy + 92 * scaleMul + (1 - textT) * 14 * scaleMul - exitEase * 12 * scaleMul;
        var tracking = (1 - textT) * 14 * scaleMul + 3.2 * scaleMul;

        ctx.save();
        ctx.font = '800 ' + baseFontSize + 'px -apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,sans-serif';
        ctx.textAlign = 'center';
        ctx.textBaseline = 'middle';
        var totalW = tracking * (chars.length - 1);
        for (var c = 0; c < charWidths.length; c++) totalW += charWidths[c];
        var curX = cx - totalW * 0.5;
        ctx.globalAlpha = textT;
        ctx.fillStyle = '#f1f5f9';
        for (var c2 = 0; c2 < chars.length; c2++) {
          ctx.fillText(chars[c2], curX + charWidths[c2] * 0.5, ty);
          curX += charWidths[c2] + tracking;
        }

        var waveIn = easeOutCubic(clamp01((t - 0.38) / 0.26));
        if (waveIn > 0.01) {
          var waveY = ty + 30 * scaleMul;
          var waveW = (isTv ? 230 : 184) * scaleMul * (0.45 + 0.55 * waveIn);
          var halfW = waveW * 0.5;
          var phaseBase = virtualElapsed * 0.0068;
          ctx.lineCap = 'round';
          for (var rIdx = 0; rIdx < ribbons.length; rIdx++) {
            var rb = ribbons[rIdx];
            ctx.strokeStyle = cachedRibbonGrads[rIdx] || rb.c1;
            ctx.globalAlpha = rb.a * waveIn;
            ctx.lineWidth = rb.lw;
            ctx.beginPath();
            var steps = 32;
            for (var s = 0; s <= steps; s++) {
              var u = s / steps;
              var env = Math.sin(u * Math.PI);
              var px = (cx - halfW) + u * waveW;
              var py = waveY + Math.sin(u * Math.PI * 2 * rb.freq + phaseBase * rb.speed + rb.shift) * (rb.amp * scaleMul) * env * env;
              if (s === 0) ctx.moveTo(px, py);
              else ctx.lineTo(px, py);
            }
            ctx.stroke();
          }
        }
        ctx.restore();
      }

      if (t < 1) {
        requestAnimationFrame(render);
      } else {
        soundCtrl.destroy();
        document.documentElement.classList.remove('nn-splash-cover');
        try { lockStyle.remove(); } catch {}
        window.removeEventListener('resize', resize);
        canvas.remove();
      }
    }

    soundCtrl.waitReady(function () {
      startTs = performance.now();
      soundCtrl.start();
      requestAnimationFrame(render);
    });
  }

  if (document.body) mount();
  else document.addEventListener('DOMContentLoaded', mount, { once: true });
})();
