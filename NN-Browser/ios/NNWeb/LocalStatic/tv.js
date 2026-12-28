(() => {
  'use strict';

  const STORAGE = {
    accessPass: 'nn_access_pass_v1',
    pendingEmail: 'nn_access_pending_email_v1',
    history: 'nn_media_history_v1',
    favorites: 'nn_media_favorites_v1',
    subs: 'nn_media_subs_v1',
    queries: 'nn_media_queries_v1',
    prefs: 'nn_media_prefs_v1',
    impressions: 'nn_tv_recent_seen_v1',
    kidsLocal: 'nn_tv_kids_state_v1'
  };

  const GLOBAL_STORAGE = new Set([STORAGE.accessPass, STORAGE.pendingEmail]);

  function getTvAccountScope() {
    return (
      (typeof state !== 'undefined' && (state.user?.email || state.user?.username)) ||
      (typeof tvGateEmailCurrent !== 'undefined' && tvGateEmailCurrent) ||
      ''
    )
      .trim()
      .toLowerCase();
  }

  function tvScopedKey(k) {
    if (GLOBAL_STORAGE.has(k)) return k;
    const sc = getTvAccountScope();
    return sc ? `nn_acct:${sc}:${k}` : '';
  }

  function purgeLegacyTvStorage() {
    try {
      [STORAGE.history, STORAGE.favorites, STORAGE.subs, STORAGE.queries, STORAGE.prefs, 'nn_tv_recent_seen_v1']
        .forEach((k) => localStorage.removeItem(k));
    } catch {}
  }

  const readStore = (k, fb) => {
    try {
      const sk = tvScopedKey(k);
      if (!sk) return fb;
      const r = localStorage.getItem(sk);
      return r ? JSON.parse(r) : fb;
    } catch {
      return fb;
    }
  };
  const writeStore = (k, v) => {
    try {
      const sk = tvScopedKey(k);
      if (!sk) return;
      localStorage.setItem(sk, JSON.stringify(v));
    } catch {}
  };
  purgeLegacyTvStorage();
  const $ = (id) => document.getElementById(id);
  const safeOn = (el, ev, fn, opts) => {
    if (el && typeof el.addEventListener === 'function') {
      try {
        el.addEventListener(ev, fn, opts);
      } catch (err) {
        console.warn('[N&N TV] listener bind failed:', ev, err?.message || err);
      }
    }
  };
  const esc = (s) =>
    String(s || '')
      .replace(/&/g, '&amp;')
      .replace(/</g, '&lt;')
      .replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;')
      .replace(/'/g, '&#39;');

  const formatSec = (sec) => {
    const s = Math.max(0, Math.floor(Number(sec) || 0));
    const h = Math.floor(s / 3600);
    const m = Math.floor((s % 3600) / 60);
    const r = s % 60;
    return h > 0 ? `${h}:${String(m).padStart(2, '0')}:${String(r).padStart(2, '0')}` : `${m}:${String(r).padStart(2, '0')}`;
  };

  // Smart YouTube HD Thumbnail Cache & Silent Zero-Flicker Upgrader (4K/1080p Smart TV)
  const NN_YT_THUMB_RE = /^https?:\/\/i\d?\.ytimg\.com\/vi(?:_webp)?\/([A-Za-z0-9_-]{11})\/([a-z0-9_]+)\.(jpg|webp)(\?.*)?$/i;
  const NN_SKIP_THUMB_VARIANTS = new Set(['oar1', 'oar2', 'oar3', 'frame0', 'frame1', 'frame2', 'frame3', '1', '2', '3']);
  const NN_THUMB_DOWN_LADDER = ['maxresdefault', 'hq720', 'sddefault', 'hqdefault', 'mqdefault'];
  const NN_THUMB_LRU_MAX = 800;
  const NN_THUMB_MAX_CONC = 3;
  const nnHdThumbCache = window.__nnHdThumbCache instanceof Map ? window.__nnHdThumbCache : (window.__nnHdThumbCache = new Map());
  const nnThumbPending = new Map();
  const nnThumbQueue = [];
  let nnThumbActive = 0;
  let nnThumbResumeTimer = null;

  function thumbCacheGet(vid) {
    if (!vid || !nnHdThumbCache.has(vid)) return null;
    const val = nnHdThumbCache.get(vid);
    nnHdThumbCache.delete(vid);
    nnHdThumbCache.set(vid, val);
    return val;
  }

  function thumbCacheSet(vid, url) {
    if (!vid || !url) return;
    if (nnHdThumbCache.has(vid)) nnHdThumbCache.delete(vid);
    while (nnHdThumbCache.size >= NN_THUMB_LRU_MAX) {
      const oldest = nnHdThumbCache.keys().next().value;
      if (oldest === undefined) break;
      nnHdThumbCache.delete(oldest);
    }
    nnHdThumbCache.set(vid, url);
  }

  function normalizeYtThumbUrl(url) {
    const raw = String(url || '').trim();
    if (!raw) return '';
    if (raw.startsWith('//')) return `https:${raw}`;
    if (/^http:\/\/i\d?\.ytimg\.com\//i.test(raw)) return `https://${raw.slice(7)}`;
    return raw;
  }

  function resolveBestThumbUrl(url, videoId) {
    const norm = normalizeYtThumbUrl(url);
    const m = norm ? NN_YT_THUMB_RE.exec(norm) : null;
    const vid = (videoId && /^[A-Za-z0-9_-]{11}$/.test(String(videoId))) ? String(videoId) : (m ? m[1] : '');
    if (vid) {
      const cached = thumbCacheGet(vid);
      if (cached && cached !== '__same__') return cached;
    }
    if (norm) return norm;
    return vid ? `https://i.ytimg.com/vi/${vid}/hqdefault.jpg` : '';
  }

  function downgradeBrokenYtThumb(img, vid, curVariant) {
    if (!img || !vid || !/^[A-Za-z0-9_-]{11}$/.test(vid)) return false;
    const tried = new Set(String(img.dataset.nnThumbTried || '').split(',').filter(Boolean));
    tried.add(curVariant);
    const idx = NN_THUMB_DOWN_LADDER.indexOf(curVariant);
    const start = idx >= 0 ? idx + 1 : 2;
    let nextVariant = '';
    for (let i = start; i < NN_THUMB_DOWN_LADDER.length; i++) {
      if (!tried.has(NN_THUMB_DOWN_LADDER[i])) {
        nextVariant = NN_THUMB_DOWN_LADDER[i];
        break;
      }
    }
    if (!nextVariant) return false;
    tried.add(nextVariant);
    img.dataset.nnThumbTried = Array.from(tried).join(',');
    img.dataset.nnThumbVid = vid;
    const nextUrl = `https://i.ytimg.com/vi/${vid}/${nextVariant}.jpg`;
    img.dataset.nnThumbProbed = nextUrl;
    if (nextVariant === 'hqdefault' || nextVariant === 'mqdefault') img.dataset.nnThumbDone = '1';
    img.src = nextUrl;
    return true;
  }

  function pumpThumbProbeQueue() {
    if (typeof state !== 'undefined' && state.playerOpen) {
      if (!nnThumbResumeTimer && nnThumbQueue.length > 0) {
        nnThumbResumeTimer = setTimeout(() => {
          nnThumbResumeTimer = null;
          pumpThumbProbeQueue();
        }, 2500);
      }
      return;
    }
    while (nnThumbActive < NN_THUMB_MAX_CONC && nnThumbQueue.length > 0) {
      const vid = nnThumbQueue.shift();
      const job = nnThumbPending.get(vid);
      if (!job) continue;
      if (!job.waiters.some((w) => w.img && w.img.isConnected && w.img.dataset.nnThumbVid === vid)) {
        nnThumbPending.delete(vid);
        continue;
      }
      nnThumbActive++;
      runThumbProbeStep(vid, job);
    }
  }

  function runThumbProbeStep(vid, job) {
    if (job.idx >= job.candidates.length) {
      thumbCacheSet(vid, '__same__');
      nnThumbPending.delete(vid);
      nnThumbActive = Math.max(0, nnThumbActive - 1);
      pumpThumbProbeQueue();
      return;
    }
    const candidate = job.candidates[job.idx++];
    const probe = new Image();
    probe.referrerPolicy = 'no-referrer';
    probe.decoding = 'async';
    let settled = false;
    const finish = (ok) => {
      if (settled) return;
      settled = true;
      if (ok && probe.naturalWidth > job.baseWidth && probe.naturalWidth >= 480) {
        thumbCacheSet(vid, candidate);
        job.waiters.forEach((w) => {
          const el = w.img;
          if (!el || !el.isConnected || el.dataset.nnThumbVid !== vid) return;
          el.dataset.nnThumbDone = '1';
          el.dataset.nnThumbProbed = candidate;
          if (el.src !== candidate && el.currentSrc !== candidate) el.src = candidate;
        });
        nnThumbPending.delete(vid);
        nnThumbActive = Math.max(0, nnThumbActive - 1);
        pumpThumbProbeQueue();
      } else {
        runThumbProbeStep(vid, job);
      }
    };
    probe.onload = () => finish(true);
    probe.onerror = () => finish(false);
    probe.src = candidate;
  }

  function enqueueThumbProbe(vid, img, candidates, baseWidth) {
    if (!candidates.length) return;
    const existing = nnThumbPending.get(vid);
    if (existing) {
      if (!existing.waiters.some((w) => w.img === img)) existing.waiters.push({ img });
      return;
    }
    nnThumbPending.set(vid, { candidates, baseWidth, waiters: [{ img }], idx: 0 });
    nnThumbQueue.push(vid);
    pumpThumbProbeQueue();
  }

  document.addEventListener(
    'error',
    (e) => {
      const img = e.target;
      if (!img || img.tagName !== 'IMG') return;
      const curSrc = normalizeYtThumbUrl(img.currentSrc || img.getAttribute('src') || '');
      const m = curSrc ? NN_YT_THUMB_RE.exec(curSrc) : null;
      if (!m) return;
      const variant = m[2].toLowerCase();
      if (variant === 'maxresdefault' || variant === 'hq720' || variant === 'sddefault') {
        downgradeBrokenYtThumb(img, m[1], variant);
      }
    },
    true
  );

  document.addEventListener(
    'load',
    (e) => {
      const img = e.target;
      if (!img || img.tagName !== 'IMG') return;
      const curSrc = normalizeYtThumbUrl(img.currentSrc || img.src || '');
      const m = curSrc ? NN_YT_THUMB_RE.exec(curSrc) : null;
      if (!m) return;
      const vid = m[1];
      const variant = m[2].toLowerCase();
      if (NN_SKIP_THUMB_VARIANTS.has(variant)) return;
      const natW = img.naturalWidth || 0;
      img.dataset.nnThumbVid = vid;
      if (natW > 0 && natW <= 120 && (variant === 'maxresdefault' || variant === 'hq720' || variant === 'sddefault')) {
        downgradeBrokenYtThumb(img, vid, variant);
        return;
      }
      if (natW >= 720) {
        thumbCacheSet(vid, curSrc);
        img.dataset.nnThumbDone = '1';
        return;
      }
      if (img.dataset.nnThumbDone === '1' || img.dataset.nnThumbProbed === curSrc) return;
      if (natW <= 0 || natW > 640) return;
      const cached = thumbCacheGet(vid);
      if (cached === '__same__') {
        img.dataset.nnThumbDone = '1';
        return;
      }
      if (cached && cached !== curSrc) {
        img.dataset.nnThumbDone = '1';
        img.dataset.nnThumbProbed = cached;
        img.src = cached;
        return;
      }
      const names = natW <= 120 && variant === 'default'
        ? ['maxresdefault.jpg', 'hq720.jpg', 'sddefault.jpg', 'hqdefault.jpg']
        : natW >= 640
          ? ['maxresdefault.jpg', 'hq720.jpg']
          : ['maxresdefault.jpg', 'hq720.jpg', 'sddefault.jpg'];
      const cands = names.map((n) => `https://i.ytimg.com/vi/${vid}/${n}`).filter((u) => u !== curSrc);
      img.dataset.nnThumbProbed = curSrc;
      enqueueThumbProbe(vid, img, cands, natW);
    },
    true
  );

  const state = {
    user: null,
    tab: 'home',
    category: 'all',
    items: [],
    related: [],
    history: [],
    favorites: [],
    subs: [],
    queries: [],
    prefs: { quality: 'auto', manualQualityLock: false, speed: 1, autoplay: true },
    currentVideo: null,
    currentStream: null,
    hls: null,
    playerOpen: false,
    lastFocusedBeforePlayer: null,
    selfDeviceId: '',
    // TV Subtitles / Closed Captions — strictly OFF by default!
    ccEnabled: false,
    ccTrackId: '',
    ccTracks: [],
    ccCues: [],
    ccLoadedKey: '',
    ccLastText: '',
    // Android TV Age-Restricted Kids Smart Learning & Parental Control
    kids: {
      enabled: false,
      ageSource: 'ai_auto', // 'ai_auto' | 'google' | 'manual'
      selectedAge: 7,
      effectiveAge: 7,
      googleBirthYear: null,
      aiInferredAge: null,
      stageId: 'explorer',
      stageLabel: 'Khám phá & Tư duy (5–8 tuổi)',
      ageRangeLabel: '5–8 tuổi',
      ageReasonVi: 'AI tự cân chỉnh nội dung đa dạng, bổ ích và bảo vệ mắt theo độ tuổi.',
      childName: 'Bé Yêu',
      learningLanguage: 'en',
      learningLanguageLabel: 'Tiếng Anh',
      languageLevel: null,
      langFocus: 'all',
      languageFocuses: [],
      availableLanguages: [],
      dailyLimitMin: 0,
      hasPin: false,
      localPin: '',
      pillar: 'explore',
      curiosityPrompts: [],
      dayKey: '',
      watchedTodaySec: 0,
      extraBonusMin: 0,
      restLocked: false,
      verifiedPinCache: ''
    }
  };

  const els = {
    gate: $('tvGate'),
    gateForm: $('tvGateForm'),
    gateEmail: $('tvGateEmail'),
    gateNote: $('tvGateNote'),
    gateErr: $('tvGateErr'),
    gateSubmit: $('tvGateSubmit'),
    gatePending: $('tvGatePending'),
    gatePendingEmail: $('tvGatePendingEmail'),
    gatePendingMsg: $('tvGatePendingMsg'),
    gateRecheck: $('tvGateRecheck'),
    gateOther: $('tvGateOther'),
    gateVerify: $('tvGateGoogleVerify'),
    gateVerifyEmail: $('tvGateVerifyEmail'),
    gateQrBox: $('tvGateQrBox'),
    gateQrDigits: $('tvGateQrDigits'),
    gateQrShortUrl: $('tvGateQrShortUrl'),
    gateVerifyWarn: $('tvGateVerifyWarn'),
    gateQrStatus: $('tvGateQrStatus'),
    gateQrRefresh: $('tvGateQrRefresh'),
    gateVerifyOther: $('tvGateVerifyOther'),

    shell: $('tvShell'),
    sectionTitle: $('tvSectionTitle'),
    clock: $('tvClock'),
    kidsNavBtn: $('tvKidsNavBtn'),
    kidsNavLabel: $('tvKidsNavLabel'),
    searchNavLabel: $('tvSearchNavLabel'),
    libraryNavLabel: $('tvLibraryNavLabel'),
    kidsParentRailBtn: $('tvKidsParentRailBtn'),
    kidsTimerBadge: $('tvKidsTimerBadge'),
    kidsHero: $('tvKidsHero'),
    kidsStageText: $('tvKidsStageText'),
    kidsGreeting: $('tvKidsGreeting'),
    kidsReason: $('tvKidsReason'),
    kidsParentBtn: $('tvKidsParentBtn'),
    kidsPromptsRow: $('tvKidsPromptsRow'),
    kidsChips: $('tvKidsChips'),
    kidsLangChipLabel: $('tvKidsLangChipLabel'),
    kidsLangBar: $('tvKidsLangBar'),
    kidsLangLevelText: $('tvKidsLangLevelText'),
    kidsLangFocusRow: $('tvKidsLangFocusRow'),
    kidsRefreshBtn: $('tvKidsRefreshBtn'),
    kidsLoadMoreWrap: $('tvKidsLoadMoreWrap'),
    kidsLoadMoreBtn: $('tvKidsLoadMoreBtn'),
    kidsLoadMoreLabel: $('tvKidsLoadMoreLabel'),
    kidsModal: $('tvKidsModal'),
    kidsModalCard: $('tvKidsModalCard'),
    kidsRestOverlay: $('tvKidsRestOverlay'),
    kidsRestMsg: $('tvKidsRestMsg'),
    kidsRestUnlockBtn: $('tvKidsRestUnlockBtn'),
    chips: $('tvChips'),
    refreshBtn: $('tvRefreshBtn'),
    musicChips: $('tvMusicChips'),
    musicFavChip: $('tvMusicFavChip'),
    musicRefreshBtn: $('tvMusicRefreshBtn'),
    searchPanel: $('tvSearchPanel'),
    searchForm: $('tvSearchForm'),
    searchInput: $('tvSearchInput'),
    searchClear: $('tvSearchClear'),
    railVoiceBtn: $('tvRailVoiceBtn'),
    voiceSearchBtn: $('tvVoiceSearchBtn'),
    voiceOverlay: $('tvVoiceOverlay'),
    voiceStatus: $('tvVoiceStatus'),
    voiceTranscript: $('tvVoiceTranscript'),
    voiceDoneBtn: $('tvVoiceDoneBtn'),
    voiceCancelBtn: $('tvVoiceCancelBtn'),
    kbd: $('tvKbd'),
    quickQueries: $('tvQuickQueries'),
    accountPanel: $('tvAccountPanel'),
    accountNavLabel: $('tvAccountNavLabel'),
    grid: $('tvGrid'),

    player: $('tvPlayer'),
    video: $('tvVideo'),
    playerLoading: $('tvPlayerLoading'),
    playerLoadingBg: $('tvPlayerLoadingBg'),
    playerLoadingTitle: $('tvPlayerLoadingTitle'),
    playerLoadingSub: $('tvPlayerLoadingSub'),
    seekHud: $('tvSeekHud'),
    captionsLayer: $('tvCaptionsLayer'),
    captionText: $('tvCaptionText'),
    osd: $('tvOsd'),
    backBtn: $('tvBackBtn'),
    playerTitle: $('tvPlayerTitle'),
    playerSub: $('tvPlayerSub'),
    playerKidsBadge: $('tvPlayerKidsBadge'),
    playerTimerBadge: $('tvPlayerTimerBadge'),
    playerHint: $('tvPlayerHint'),
    qualityBadge: $('tvQualityBadge'),
    progBar: $('tvProgBar'),
    scrubPreview: $('tvScrubPreview'),
    scrubTime: $('tvScrubTime'),
    scrubDelta: $('tvScrubDelta'),
    progBuf: $('tvProgBuf'),
    progFill: $('tvProgFill'),
    progThumb: $('tvProgThumb'),
    prevBtn: $('tvPrevBtn'),
    playPauseBtn: $('tvPlayPauseBtn'),
    nextBtn: $('tvNextBtn'),
    ccBtn: $('tvCcBtn'),
    ccLabel: $('tvCcLabel'),
    settingsBtn: $('tvSettingsBtn'),
    upNextBtn: $('tvUpNextBtn'),
    timeCur: $('tvTimeCur'),
    timeDur: $('tvTimeDur'),
    upNextDrawer: $('tvUpNextDrawer'),
    upNextTitle: $('tvUpNextTitle'),
    upNextRow: $('tvUpNextRow'),
    settingsModal: $('tvSettingsModal'),
    settingsClose: $('tvSettingsClose'),
    qualityChips: $('tvQualityChips'),
    audioSection: $('tvAudioSection'),
    audioChips: $('tvAudioChips'),
    ccChips: $('tvCcChips'),
    speedChips: $('tvSpeedChips'),
    autoplayChips: $('tvAutoplayChips'),
    toast: $('tvToast')
  };

  let toastTimer = null;
  function showToast(msg, ms = 2600) {
    els.toast.textContent = msg;
    els.toast.classList.remove('hidden');
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => els.toast.classList.add('hidden'), ms);
  }

  function updateClock() {
    const now = new Date();
    els.clock.textContent = now.toLocaleTimeString('vi-VN', { hour: '2-digit', minute: '2-digit' });
  }
  updateClock();
  setInterval(updateClock, 20000);

  // ============================================================
  // 2D Spatial D-Pad Navigation Solver (TV Remote First!)
  // ============================================================
  function getActiveFocusRoot() {
    if (!els.gate.classList.contains('hidden')) return els.gate;
    if (els.kidsModal && !els.kidsModal.classList.contains('hidden')) return els.kidsModal;
    if (els.kidsRestOverlay && !els.kidsRestOverlay.classList.contains('hidden')) return els.kidsRestOverlay;
    if (!els.voiceOverlay.classList.contains('hidden')) return els.voiceOverlay;
    if (!els.settingsModal.classList.contains('hidden')) return els.settingsModal;
    if (!els.upNextDrawer.classList.contains('hidden')) return els.upNextDrawer;
    if (state.playerOpen) return els.osd;
    return els.shell;
  }

  function isElVisible(el) {
    if (!el || el.disabled || el.closest('.hidden')) return false;
    const r = el.getBoundingClientRect();
    return r.width > 0 && r.height > 0;
  }

  function getFocusableElements(root = getActiveFocusRoot()) {
    return [...root.querySelectorAll('.tv-focusable')].filter(isElVisible);
  }

  let lastMainStageFocusEl = null;

  function scrollContainerToReveal(el) {
    if (!el) return;
    const hStrip = el.closest('.tv-chips, .tv-upnext-row');
    if (hStrip) {
      const sr = hStrip.getBoundingClientRect();
      const er = el.getBoundingClientRect();
      const pad = 28;
      if (er.left < sr.left + pad) {
        hStrip.scrollLeft = Math.max(0, hStrip.scrollLeft - (sr.left + pad - er.left));
      } else if (er.right > sr.right - pad) {
        hStrip.scrollLeft += er.right - (sr.right - pad);
      }
    }
    const rail = el.closest('#tvRail');
    if (rail) {
      const rr = rail.getBoundingClientRect();
      const er = el.getBoundingClientRect();
      const pad = 16;
      if (er.top < rr.top + pad) {
        rail.scrollTop = Math.max(0, rail.scrollTop - (rr.top + pad - er.top));
      } else if (er.bottom > rr.bottom - pad) {
        rail.scrollTop += er.bottom - (rr.bottom - pad);
      }
      return;
    }
    const main = el.closest('#tvMain');
    if (main) {
      const mr = main.getBoundingClientRect();
      const er = el.getBoundingClientRect();
      const padTop = 36;
      const padBot = 36;
      if (er.top < mr.top + padTop) {
        main.scrollTop = Math.max(0, main.scrollTop - (mr.top + padTop - er.top));
      } else if (er.bottom > mr.bottom - padBot) {
        main.scrollTop += er.bottom - (mr.bottom - padBot);
      }
      return;
    }
    try {
      el.scrollIntoView({ behavior: 'auto', block: 'nearest', inline: 'nearest' });
    } catch {}
  }

  function focusElement(el) {
    if (!el) return;
    if (el.closest('#tvMain') && !el.closest('.hidden')) {
      lastMainStageFocusEl = el;
    }
    el.focus({ preventScroll: true });
    scrollContainerToReveal(el);
  }

  function getActiveRailBtn() {
    const rail = document.getElementById('tvRailNav');
    if (!rail) return null;
    const btns = [...rail.querySelectorAll('.tv-nav-btn.tv-focusable')].filter(isElVisible);
    return btns.find((b) => b.classList.contains('active')) || btns[0] || null;
  }

  function getGridRows(grid) {
    const cards = [...grid.querySelectorAll('.tv-card.tv-focusable')].filter(isElVisible);
    const rows = [];
    for (const c of cards) {
      const top = c.offsetTop;
      const last = rows[rows.length - 1];
      if (!last || Math.abs(top - last.top) > 28) {
        rows.push({ top, items: [c] });
      } else {
        last.items.push(c);
      }
    }
    rows.forEach((r) => r.items.sort((a, b) => a.offsetLeft - b.offsetLeft));
    return rows;
  }

  function pickHorizNearest(list, refCx) {
    if (!list.length) return null;
    let best = list[0];
    let bestDist = Infinity;
    for (const el of list) {
      const r = el.getBoundingClientRect();
      const d = Math.abs(r.left + r.width / 2 - refCx);
      if (d < bestDist) {
        bestDist = d;
        best = el;
      }
    }
    return best;
  }

  function getMainStageBands() {
    const raw = [
      document.getElementById('tvKidsHero'),
      document.getElementById('tvKidsChips'),
      document.getElementById('tvKidsLangBar'),
      document.getElementById('tvChips'),
      document.getElementById('tvMusicChips'),
      document.getElementById('tvSearchPanel'),
      document.getElementById('tvAccountPanel'),
      document.getElementById('tvGrid'),
      document.getElementById('tvKidsLoadMoreWrap')
    ];
    return raw.filter((el) => el && !el.classList.contains('hidden') && getFocusableElements(el).length > 0);
  }

  function enterMainStageFromRail() {
    if (
      lastMainStageFocusEl &&
      lastMainStageFocusEl.isConnected &&
      lastMainStageFocusEl.closest('#tvMain') &&
      isElVisible(lastMainStageFocusEl)
    ) {
      focusElement(lastMainStageFocusEl);
      return;
    }
    const grid = document.getElementById('tvGrid');
    const chips = [els.kidsChips, els.chips, els.musicChips].find((c) => c && !c.classList.contains('hidden'));
    const activeChip = chips ? [...chips.querySelectorAll('.tv-chip.active.tv-focusable')].find(isElVisible) : null;
    if (activeChip) {
      focusElement(activeChip);
      return;
    }
    const firstGrid = grid ? getFocusableElements(grid)[0] : null;
    if (firstGrid) {
      focusElement(firstGrid);
      return;
    }
    const firstMain = getFocusableElements(document.getElementById('tvMain') || els.shell)[0];
    if (firstMain) focusElement(firstMain);
  }

  function moveSpatialFocus(dir) {
    const root = getActiveFocusRoot();
    const candidates = getFocusableElements(root);
    if (!candidates.length) return;
    const cur = document.activeElement;
    if (!cur || !candidates.includes(cur)) {
      focusElement(candidates[0]);
      return;
    }

    // Zone-aware deterministic navigation on main TV shell (zero jumping on outer edges!)
    if (root === els.shell) {
      const railNav = document.getElementById('tvRailNav');
      if (railNav && railNav.contains(cur)) {
        const railBtns = [...railNav.querySelectorAll('.tv-nav-btn.tv-focusable')].filter(isElVisible);
        const idx = railBtns.indexOf(cur);
        if (dir === 'up') {
          if (idx > 0) focusElement(railBtns[idx - 1]);
          return;
        }
        if (dir === 'down') {
          if (idx >= 0 && idx < railBtns.length - 1) focusElement(railBtns[idx + 1]);
          return;
        }
        if (dir === 'left') return;
        if (dir === 'right') {
          enterMainStageFromRail();
          return;
        }
      }

      const hStrip = cur.closest('#tvChips, #tvKidsChips, #tvMusicChips, #tvKidsPromptsRow, #tvKidsLangFocusRow');
      if (hStrip) {
        const items = [...hStrip.querySelectorAll('.tv-focusable')].filter(isElVisible);
        const idx = items.indexOf(cur);
        if (dir === 'left') {
          if (idx > 0) focusElement(items[idx - 1]);
          else {
            const rb = getActiveRailBtn();
            if (rb) focusElement(rb);
          }
          return;
        }
        if (dir === 'right') {
          if (idx >= 0 && idx < items.length - 1) focusElement(items[idx + 1]);
          return;
        }
        if (hStrip.id === 'tvKidsPromptsRow' && dir === 'up' && isElVisible(els.kidsParentBtn)) {
          focusElement(els.kidsParentBtn);
          return;
        }
      }

      if (cur === els.kidsParentBtn) {
        if (dir === 'left') {
          const rb = getActiveRailBtn();
          if (rb) focusElement(rb);
          return;
        }
        if (dir === 'right' || dir === 'up') return;
        if (dir === 'down') {
          const pRow = document.getElementById('tvKidsPromptsRow');
          const pItems = pRow ? [...pRow.querySelectorAll('.tv-focusable')].filter(isElVisible) : [];
          if (pItems.length) {
            focusElement(pItems[0]);
            return;
          }
        }
      }

      const grid = document.getElementById('tvGrid');
      if (grid && grid.contains(cur)) {
        const rows = getGridRows(grid);
        let rIdx = -1;
        let cIdx = -1;
        for (let i = 0; i < rows.length; i++) {
          const j = rows[i].items.indexOf(cur);
          if (j >= 0) { rIdx = i; cIdx = j; break; }
        }
        if (rIdx >= 0) {
          if (dir === 'left') {
            if (cIdx > 0) focusElement(rows[rIdx].items[cIdx - 1]);
            else {
              const rb = getActiveRailBtn();
              if (rb) focusElement(rb);
            }
            return;
          }
          if (dir === 'right') {
            if (cIdx < rows[rIdx].items.length - 1) focusElement(rows[rIdx].items[cIdx + 1]);
            return;
          }
          if (dir === 'down') {
            if (rIdx < rows.length - 1) {
              const nextRow = rows[rIdx + 1].items;
              focusElement(nextRow[Math.min(cIdx, nextRow.length - 1)]);
              return;
            }
            const lmBtn = els.kidsLoadMoreBtn;
            if (lmBtn && !els.kidsLoadMoreWrap?.classList.contains('hidden') && isElVisible(lmBtn)) {
              focusElement(lmBtn);
            }
            return;
          }
          if (dir === 'up' && rIdx > 0) {
            const prevRow = rows[rIdx - 1].items;
            focusElement(prevRow[Math.min(cIdx, prevRow.length - 1)]);
            return;
          }
        }
      }

      if (els.kidsLoadMoreBtn && cur === els.kidsLoadMoreBtn) {
        if (dir === 'left') {
          const rb = getActiveRailBtn();
          if (rb) focusElement(rb);
          return;
        }
        if (dir === 'right' || dir === 'down') return;
        if (dir === 'up' && grid) {
          const rows = getGridRows(grid);
          if (rows.length) {
            const lastRow = rows[rows.length - 1].items;
            focusElement(lastRow[Math.floor(lastRow.length / 2)]);
          }
          return;
        }
      }

      // Vertical transition across main-stage bands (e.g., Row 0 <-> Chips <-> Kids Hero)
      if ((dir === 'up' || dir === 'down') && cur.closest('#tvMain')) {
        const bands = getMainStageBands();
        const bIdx = bands.findIndex((b) => b.contains(cur));
        if (bIdx >= 0) {
          const targetBand = dir === 'up' ? bands[bIdx - 1] : bands[bIdx + 1];
          if (!targetBand) return;
          const cr = cur.getBoundingClientRect();
          const cx = cr.left + cr.width / 2;
          if (targetBand.id === 'tvGrid') {
            const rows = getGridRows(targetBand);
            const rowItems = rows.length ? (dir === 'down' ? rows[0].items : rows[rows.length - 1].items) : [];
            const pick = pickHorizNearest(rowItems, cx);
            if (pick) focusElement(pick);
            return;
          }
          const bandItems = getFocusableElements(targetBand);
          const activeInBand = bandItems.find((el) => el.classList.contains('active'));
          const pick = (activeInBand && targetBand.classList.contains('tv-chips'))
            ? activeInBand
            : pickHorizNearest(bandItems, cx);
          if (pick) focusElement(pick);
          return;
        }
      }
    }

    // Strict horizontal strip navigation inside Up-Next drawer (never jump off edges)
    if (root === els.upNextDrawer && (dir === 'left' || dir === 'right')) {
      const items = [...els.upNextRow.querySelectorAll('.tv-focusable')].filter(isElVisible);
      const idx = items.indexOf(cur);
      if (dir === 'left' && idx > 0) focusElement(items[idx - 1]);
      if (dir === 'right' && idx >= 0 && idx < items.length - 1) focusElement(items[idx + 1]);
      return;
    }

    const cr = cur.getBoundingClientRect();
    const cx = cr.left + cr.width / 2;
    const cy = cr.top + cr.height / 2;

    let best = null;
    let bestScore = Infinity;

    for (const el of candidates) {
      if (el === cur) continue;
      const r = el.getBoundingClientRect();
      const ex = r.left + r.width / 2;
      const ey = r.top + r.height / 2;
      const dx = ex - cx;
      const dy = ey - cy;

      if (dir === 'left' && dx >= -6) continue;
      if (dir === 'right' && dx <= 6) continue;
      if (dir === 'up' && dy >= -6) continue;
      if (dir === 'down' && dy <= 6) continue;

      const primary = dir === 'left' || dir === 'right' ? Math.abs(dx) : Math.abs(dy);
      const ortho = dir === 'left' || dir === 'right' ? Math.abs(dy) : Math.abs(dx);
      const score = primary + ortho * 3.0;
      if (score < bestScore) {
        bestScore = score;
        best = el;
      }
    }

    if (best) focusElement(best);
  }

  // ============================================================
  // TV 2-Layer Access Gate (Email Activation + Matching Google QR)
  // ============================================================
  let tvGateQrPollTimer = null;
  let tvGateQrTickTimer = null;
  let tvGateQrSession = null;
  let tvGateEmailCurrent = '';

  function stopTvGateQrPolling() {
    if (tvGateQrPollTimer) {
      clearInterval(tvGateQrPollTimer);
      tvGateQrPollTimer = null;
    }
    if (tvGateQrTickTimer) {
      clearInterval(tvGateQrTickTimer);
      tvGateQrTickTimer = null;
    }
    tvGateQrSession = null;
  }

  function showTvGate(pendingEmail = '', msg = '') {
    try { window.__nnTvBootOk = true; } catch {}
    stopTvGateQrPolling();
    els.shell.classList.add('tv-locked');
    els.gate.classList.remove('hidden');
    els.gateErr.classList.add('hidden');
    if (els.gateVerify) els.gateVerify.classList.add('hidden');
    if (pendingEmail) {
      els.gateForm.classList.add('hidden');
      els.gatePending.classList.remove('hidden');
      els.gatePendingEmail.textContent = pendingEmail;
      if (msg) els.gatePendingMsg.textContent = msg;
      setTimeout(() => focusElement(els.gateRecheck), 60);
    } else {
      els.gatePending.classList.add('hidden');
      els.gateForm.classList.remove('hidden');
      setTimeout(() => focusElement(els.gateEmail), 60);
    }
  }

  function showTvGateBlocked(email, msg = '') {
    stopTvGateQrPolling();
    try {
      localStorage.removeItem(STORAGE.accessPass);
      localStorage.removeItem(STORAGE.pendingEmail);
    } catch {}
    showTvGate('');
    if (email) els.gateEmail.value = email;
    els.gateErr.textContent =
      msg ||
      `Email ${email || ''} đã bị khóa trên hệ thống do nhập sai Google quá 3 lần (lần thứ 4 bị khóa). Vui lòng nhập lại email để gửi yêu cầu mở khóa.`;
    els.gateErr.classList.remove('hidden');
  }

  function showTvGateGoogleVerify(email, attempts = 0, maxAttempts = 3) {
    try { window.__nnTvBootOk = true; } catch {}
    tvGateEmailCurrent = email || tvGateEmailCurrent || '';
    els.shell.classList.add('tv-locked');
    els.gate.classList.remove('hidden');
    els.gateForm.classList.add('hidden');
    els.gatePending.classList.add('hidden');
    els.gateErr.classList.add('hidden');
    if (els.gateVerify) els.gateVerify.classList.remove('hidden');
    if (els.gateVerifyEmail) els.gateVerifyEmail.textContent = tvGateEmailCurrent;
    if (els.gateVerifyWarn) {
      if (attempts > 0) {
        const rem = Math.max(0, maxAttempts - attempts);
        els.gateVerifyWarn.textContent = `Tài khoản Google không khớp! Sai lần ${attempts}/${maxAttempts} (còn ${rem} lần thử trước khi bị khóa).`;
        els.gateVerifyWarn.classList.remove('hidden');
      } else {
        els.gateVerifyWarn.classList.add('hidden');
      }
    }
    startTvGateQrVerify(tvGateEmailCurrent);
    setTimeout(() => focusElement(els.gateQrRefresh), 80);
  }

  async function startTvGateQrVerify(email) {
    stopTvGateQrPolling();
    if (els.gateQrBox) els.gateQrBox.innerHTML = '<div style="color:#111;font-size:14px;font-weight:700;">Đang tạo mã QR...</div>';
    if (els.gateQrDigits) els.gateQrDigits.textContent = '•••-•••';
    if (els.gateQrStatus) {
      els.gateQrStatus.classList.remove('expired');
      els.gateQrStatus.textContent = 'Đang kết nối máy chủ...';
    }
    try {
      let savedPass = '';
      try { savedPass = localStorage.getItem(STORAGE.accessPass) || ''; } catch {}
      const r = await fetch('/api/auth/tv-device/start', {
        method: 'POST',
        headers: savedPass ? { 'x-access-pass': savedPass } : {}
      });
      const d = await r.json();
      if (!r.ok || !d.code || !d.pollSecret) {
        throw new Error(d.error || 'Không tạo được mã QR xác thực TV');
      }
      const expiresAt = Date.now() + Number(d.expiresIn || 600) * 1000;
      tvGateQrSession = { code: d.code, secret: d.pollSecret, expiresAt };
      renderQrSvgInto(els.gateQrBox, d.verifyUrl || `https://sys.id.vn/tv-login?code=${d.code}`);
      if (els.gateQrDigits) els.gateQrDigits.textContent = d.displayCode || `${d.code.slice(0, 3)}-${d.code.slice(3)}`;
      if (els.gateQrShortUrl) els.gateQrShortUrl.textContent = d.shortUrl || 'sys.id.vn/tv-login';
      if (d.expectedEmail && els.gateVerifyEmail) els.gateVerifyEmail.textContent = d.expectedEmail;

      const updateTick = () => {
        if (!tvGateQrSession || !els.gateQrStatus) return;
        const left = Math.max(0, Math.ceil((tvGateQrSession.expiresAt - Date.now()) / 1000));
        if (left <= 0) {
          els.gateQrStatus.classList.add('expired');
          els.gateQrStatus.textContent = 'Mã đã hết hạn — bấm "Tạo mã QR mới"';
          stopTvGateQrPolling();
          return;
        }
        const m = Math.floor(left / 60);
        const s = String(left % 60).padStart(2, '0');
        els.gateQrStatus.classList.remove('expired');
        els.gateQrStatus.textContent = `● Đang chờ quét & đối chiếu trên điện thoại (${m}:${s})`;
      };
      updateTick();
      tvGateQrTickTimer = setInterval(updateTick, 1000);

      tvGateQrPollTimer = setInterval(async () => {
        if (!tvGateQrSession) {
          stopTvGateQrPolling();
          return;
        }
        try {
          const pr = await fetch(
            `/api/auth/tv-device/poll?code=${encodeURIComponent(tvGateQrSession.code)}&secret=${encodeURIComponent(tvGateQrSession.secret)}`,
            { cache: 'no-store' }
          );
          const pd = await pr.json();
          if (pd.status === 'approved') {
            stopTvGateQrPolling();
            if (window.NNTVBridge && typeof window.NNTVBridge.flushCookies === 'function') {
              try { window.NNTVBridge.flushCookies(); } catch {}
            }
            if (els.gateQrStatus) els.gateQrStatus.textContent = 'Đối chiếu thành công! Đang mở N&N TV...';
            await unlockTv({ email: pd.email || email });
            showToast('Đã xác thực Google thành công trên Smart TV!', 3600);
          } else if (pd.status === 'email_blocked') {
            showTvGateBlocked(pd.email || email);
          } else if (pd.status === 'pending' && pd.lastMismatch && els.gateVerifyWarn) {
            const att = Number(pd.lastMismatch.attempts || 0);
            const mx = Number(pd.lastMismatch.maxAttempts || 3);
            const wrong = pd.lastMismatch.wrongEmail || '';
            const rem = Math.max(0, mx - att);
            els.gateVerifyWarn.textContent =
              `Tài khoản Google (${wrong}) không khớp với ${tvGateEmailCurrent}! Sai lần ${att}/${mx} (còn ${rem} lần thử).`;
            els.gateVerifyWarn.classList.remove('hidden');
          } else if (pd.status === 'expired' || pd.status === 'invalid') {
            stopTvGateQrPolling();
            if (els.gateQrStatus) {
              els.gateQrStatus.classList.add('expired');
              els.gateQrStatus.textContent = 'Mã đã hết hạn — bấm "Tạo mã QR mới"';
            }
          }
        } catch {}
      }, 2500);
    } catch (err) {
      if (els.gateQrStatus) {
        els.gateQrStatus.classList.add('expired');
        els.gateQrStatus.textContent = err.message || 'Lỗi tạo mã QR';
      }
    }
  }

  let tvExternalLaunchHandled = false;
  let pendingExternalAction = null;

  async function runPendingExternalAction() {
    if (!pendingExternalAction || els.shell.classList.contains('tv-locked')) return;
    if (state.kids.enabled && state.kids.restLocked) {
      pendingExternalAction = null;
      showKidsRestOverlay();
      return;
    }
    const act = pendingExternalAction;
    pendingExternalAction = null;
    if (act.videoId) {
      openTvPlayer({ id: act.videoId, title: act.title || 'Đang tải video...' });
    } else if (act.query) {
      openSearchTab(false);
      await runTvSearch(act.query);
    }
  }

  function captureTvUrlParamsOnce() {
    if (tvExternalLaunchHandled) return;
    tvExternalLaunchHandled = true;
    try {
      const p = new URLSearchParams(window.location.search);
      const vid = (p.get('v') || '').trim();
      const q = (p.get('q') || '').trim();
      if (vid && /^[a-zA-Z0-9_-]{11}$/.test(vid)) {
        pendingExternalAction = { videoId: vid, title: q || '' };
      } else if (q) {
        pendingExternalAction = { query: q };
      }
    } catch {}
  }
  captureTvUrlParamsOnce();

  async function unlockTv(data) {
    try { window.__nnTvBootOk = true; } catch {}
    stopTvGateQrPolling();
    if (data.passToken) {
      try {
        localStorage.setItem(STORAGE.accessPass, data.passToken);
        localStorage.removeItem(STORAGE.pendingEmail);
      } catch {}
    }
    if (data.email) tvGateEmailCurrent = data.email;
    els.gate.classList.add('hidden');
    els.shell.classList.remove('tv-locked');
    await initAuth();
    await initKidsProfileState();
    if (pendingExternalAction) {
      await runPendingExternalAction();
    } else if (state.kids.enabled) {
      await loadTvKidsFeed(state.kids.pillar || 'explore', false);
      const firstKidsCard = els.grid.querySelector('.tv-focusable') || els.kidsChips?.querySelector('.tv-focusable');
      if (firstKidsCard) focusElement(firstKidsCard);
    } else {
      await loadTvFeed('all');
      const firstCard = els.grid.querySelector('.tv-focusable');
      if (firstCard) focusElement(firstCard);
    }
  }

  async function submitGate(email, note = '', checkOnly = false) {
    const clean = String(email || '').trim().toLowerCase();
    if (!clean || !clean.includes('@')) {
      els.gateErr.textContent = 'Vui lòng nhập Email hợp lệ.';
      els.gateErr.classList.remove('hidden');
      return;
    }
    els.gateErr.classList.add('hidden');
    try {
      const r = await fetch('/api/access/request', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ email: clean, note: note || 'Smart TV', checkOnly })
      });
      const d = await r.json();
      if (!r.ok) throw new Error(d.error || 'Lỗi kiểm tra Email');
      if (d.status === 'approved' && d.authorized) {
        if (d.passToken) {
          try {
            localStorage.setItem(STORAGE.accessPass, d.passToken);
            localStorage.removeItem(STORAGE.pendingEmail);
          } catch {}
        }
        if (d.googleVerified) {
          showToast('Mở khóa N&N TV thành công!');
          await unlockTv(d);
        } else {
          showTvGateGoogleVerify(d.email || clean, Number(d.mismatchAttempts || 0), Number(d.maxAttempts || 3));
        }
        return;
      }
      try { localStorage.setItem(STORAGE.pendingEmail, clean); } catch {}
      showTvGate(clean, d.message || '');
    } catch (err) {
      els.gateErr.textContent = err.message || 'Lỗi kết nối';
      els.gateErr.classList.remove('hidden');
    }
  }

  safeOn(els.gateForm, 'submit', (e) => {
    e.preventDefault();
    submitGate(els.gateEmail.value, els.gateNote.value, false);
  });
  safeOn(els.gateRecheck, 'click', () => {
    let savedPending = '';
    try { savedPending = localStorage.getItem(STORAGE.pendingEmail) || ''; } catch {}
    submitGate(els.gatePendingEmail.textContent || savedPending, '', true);
  });
  safeOn(els.gateOther, 'click', () => {
    try { localStorage.removeItem(STORAGE.pendingEmail); } catch {}
    showTvGate('');
  });
  if (els.gateQrRefresh) {
    safeOn(els.gateQrRefresh, 'click', () => startTvGateQrVerify(tvGateEmailCurrent));
  }
  if (els.gateVerifyOther) {
    safeOn(els.gateVerifyOther, 'click', async () => {
      stopTvGateQrPolling();
      try {
        localStorage.removeItem(STORAGE.accessPass);
        localStorage.removeItem(STORAGE.pendingEmail);
      } catch {}
      await fetch('/api/auth/logout?clear_pass=1', { method: 'POST' }).catch(() => {});
      if (window.NNTVBridge && typeof window.NNTVBridge.flushCookies === 'function') {
        try { window.NNTVBridge.flushCookies(); } catch {}
      }
      tvGateEmailCurrent = '';
      showTvGate('');
    });
  }

  async function initTvGate() {
    let savedPass = '';
    try { savedPass = localStorage.getItem(STORAGE.accessPass) || ''; } catch {}
    try {
      const r = await fetch('/api/access/status', { headers: savedPass ? { 'x-access-pass': savedPass } : {} });
      const d = await r.json();
      if (d.blocked) {
        showTvGateBlocked(d.blockedEmail || '');
        return;
      }
      if (d.revoked) {
        showTvGateBlocked(
          d.revokedEmail || '',
          'Thiết bị TV này đã bị quản trị viên đăng xuất. Vui lòng nhập lại Email và xác thực Google để sử dụng tiếp.'
        );
        return;
      }
      if (d.authorized && d.googleVerified) {
        await unlockTv(d);
        return;
      }
      if (d.authorized && !d.googleVerified) {
        if (d.passToken) {
          try { localStorage.setItem(STORAGE.accessPass, d.passToken); } catch {}
        }
        showTvGateGoogleVerify(d.email || '', Number(d.mismatchAttempts || 0), Number(d.maxAttempts || 3));
        return;
      }
    } catch {}
    let pending = '';
    try { pending = localStorage.getItem(STORAGE.pendingEmail) || ''; } catch {}
    if (pending) els.gateEmail.value = pending;
    showTvGate(pending);
  }

  // ============================================================
  // Auth & Feeds
  // ============================================================
  function resetKidsStateToDefaults() {
    state.kids.enabled = false;
    state.kids.ageSource = 'ai_auto';
    state.kids.selectedAge = 7;
    state.kids.effectiveAge = 7;
    state.kids.googleBirthYear = null;
    state.kids.aiInferredAge = null;
    state.kids.stageId = 'explorer';
    state.kids.stageLabel = 'Khám phá & Tư duy (5–8 tuổi)';
    state.kids.ageRangeLabel = '5–8 tuổi';
    state.kids.ageReasonVi = 'AI tự cân chỉnh nội dung đa dạng, bổ ích và bảo vệ mắt theo độ tuổi.';
    state.kids.childName = 'Bé Yêu';
    state.kids.learningLanguage = 'en';
    state.kids.learningLanguageLabel = 'Tiếng Anh';
    state.kids.languageLevel = null;
    state.kids.langFocus = 'all';
    state.kids.languageFocuses = [];
    state.kids.availableLanguages = [];
    state.kids.dailyLimitMin = 0;
    state.kids.hasPin = false;
    state.kids.localPin = '';
    state.kids.pillar = 'explore';
    state.kids.curiosityPrompts = [];
    state.kids.dayKey = getTodayKeyVn();
    state.kids.watchedTodaySec = 0;
    state.kids.extraBonusMin = 0;
    state.kids.restLocked = false;
    state.kids.verifiedPinCache = '';
    els.kidsModal?.classList.add('hidden');
    els.kidsRestOverlay?.classList.add('hidden');
    applyKidsModeShellUI(false);
  }

  function syncTvPrefsToAccount() {
    writeStore(STORAGE.prefs, state.prefs);
    if (!state.user) return;
    fetch('/api/user/sync', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ prefs: state.prefs }),
      keepalive: true
    }).catch(() => {});
  }

  function resetTvAccountState() {
    state.user = null;
    state.history = [];
    state.favorites = [];
    state.musicFavorites = [];
    state.musicHomeCache = null;
    state.musicChartsCache = {};
    state.subs = [];
    state.queries = [];
    state.items = [];
    state.related = [];
    state.prefs = { quality: 'auto', manualQualityLock: false, speed: 1, autoplay: true };
    writeStore(STORAGE.prefs, state.prefs);
    tvHistoryVersion = 0;
    resetKidsStateToDefaults();
  }

  async function initAuth() {
    try {
      const r = await fetch('/api/auth/me');
      const d = await r.json();
      if (d.loggedIn && d.user) {
        state.user = d.user;
        if (Number(d.historyVersion) > 0) tvHistoryVersion = Number(d.historyVersion);
        if (d.user.prefs && typeof d.user.prefs === 'object') {
          const savedQ = String(d.user.prefs.quality || 'auto').trim() || 'auto';
          const savedLock = typeof d.user.prefs.manualQualityLock === 'boolean'
            ? d.user.prefs.manualQualityLock
            : savedQ.toLowerCase() !== 'auto';
          state.prefs = {
            quality: 'auto',
            manualQualityLock: false,
            speed: 1,
            autoplay: true,
            ...d.user.prefs,
            quality: savedQ,
            manualQualityLock: savedLock
          };
          state.prefs.autoplay = d.user.prefs.autoplay !== false;
          writeStore(STORAGE.prefs, state.prefs);
        }
        state.history = Array.isArray(d.user.history) ? d.user.history : [];
        state.favorites = Array.isArray(d.user.favorites) ? d.user.favorites : [];
        state.musicFavorites = Array.isArray(d.user.musicFavorites) ? d.user.musicFavorites : [];
        if (els.musicFavChip) els.musicFavChip.textContent = `Yêu thích (${state.musicFavorites.length})`;
        state.subs = Array.isArray(d.user.subs) ? d.user.subs : [];
        state.queries = Array.isArray(d.user.recentQueries) ? d.user.recentQueries : [];
        writeStore(STORAGE.history, state.history);
        writeStore(STORAGE.favorites, state.favorites);
        writeStore(STORAGE.subs, state.subs);
        writeStore(STORAGE.queries, state.queries);
        els.accountNavLabel.textContent = d.user.displayName || 'Tài khoản';
        resetKidsStateToDefaults();
        if (d.user.kidsProfile && typeof d.user.kidsProfile === 'object') {
          ingestServerKidsProfile(d.user.kidsProfile);
        }
        connectTvRealtimeSync();
      } else {
        resetTvAccountState();
      }
    } catch {}
  }

  function renderCards(items, emptyMsg = 'Không có video nào.') {
    state.items = items || [];
    if (!state.items.length) {
      els.grid.innerHTML = `<div style="grid-column:1/-1;font-size:20px;color:#94a3b8;padding:30px 0;">${esc(emptyMsg)}</div>`;
      return;
    }
    const progMap = new Map();
    state.history.forEach((h) => {
      if (h?.id && Number(h.progressPct) > 0) {
        progMap.set(h.id, Math.min(100, Math.max(2, Math.round(Number(h.progressPct)))));
      }
    });
    els.grid.innerHTML = state.items
      .map(
        (v, idx) => {
          const pct = progMap.get(v.id) || 0;
          return `
      <button type="button" class="tv-card tv-focusable" data-vidx="${idx}" data-vid="${esc(v.id || '')}">
        <div class="tv-thumb">
          <img src="${esc(resolveBestThumbUrl(v.thumbnail, v.id))}" alt="${esc(v.title)}" loading="lazy" />
          ${v.learningTag ? `<span class="tv-card-learn-badge" data-pillar="${esc(v.learningPillar || '')}">${esc(v.learningTag)}</span>` : ''}
          ${v.duration ? `<span class="tv-dur">${esc(v.duration)}</span>` : ''}
          ${pct > 0 ? `<div class="tv-card-prog"><div class="tv-card-prog-fill" style="width:${pct}%"></div></div>` : ''}
        </div>
        <div class="tv-card-title">${esc(v.title)}</div>
        <div class="tv-card-meta">${esc(v.channel || 'N&N Media')}</div>
        <div class="tv-card-meta">${esc([v.views, v.published].filter(Boolean).join(' • '))}</div>
      </button>`;
        }
      )
      .join('');

    els.grid.querySelectorAll('.tv-card').forEach((btn, idx) => {
      btn.addEventListener('click', () => openTvPlayer(state.items[idx], btn));
    });
  }

  const TV_IMPRESSION_TTL_MS = 90 * 60 * 1000;

  function getTvRecentImpressions(limit = 40) {
    try {
      const raw = readStore(STORAGE.impressions, []);
      const now = Date.now();
      const fresh = Array.isArray(raw)
        ? raw.filter((x) => x && x.id && now - Number(x.ts || 0) < TV_IMPRESSION_TTL_MS)
        : [];
      return fresh.slice(-limit).map((x) => x.id);
    } catch {
      return [];
    }
  }

  function recordTvImpressions(ids, trimIfLow = false) {
    try {
      const now = Date.now();
      const raw = readStore(STORAGE.impressions, []);
      let list = Array.isArray(raw)
        ? raw.filter((x) => x && x.id && now - Number(x.ts || 0) < TV_IMPRESSION_TTL_MS)
        : [];
      if (trimIfLow && list.length > 14) {
        list = list.slice(Math.floor(list.length / 2));
      }
      const seen = new Set(list.map((x) => x.id));
      for (const id of ids || []) {
        if (id && !seen.has(id)) {
          seen.add(id);
          list.push({ id, ts: now });
        }
      }
      writeStore(STORAGE.impressions, list.slice(-64));
    } catch {}
  }

  let tvViewSeq = 0;

  async function loadTvFeed(category = 'all', refresh = false) {
    if (state.kids.enabled) {
      return loadTvKidsFeed(state.kids.pillar || 'explore', refresh);
    }
    const mySeq = ++tvViewSeq;
    state.category = category;
    els.kidsHero?.classList.add('hidden');
    els.kidsChips?.classList.add('hidden');
    els.kidsLangBar?.classList.add('hidden');
    els.kidsLoadMoreWrap?.classList.add('hidden');
    els.chips.classList.remove('hidden');
    els.musicChips?.classList.add('hidden');
    els.searchPanel.classList.add('hidden');
    els.accountPanel.classList.add('hidden');
    els.chips.querySelectorAll('.tv-chip[data-cat]').forEach((c) => {
      c.classList.toggle('active', c.dataset.cat === category);
    });
    const labels = {
      all: 'Trang chủ — Đề xuất cho bạn',
      foryou: 'Đề xuất riêng cho bạn',
      recent: 'Mới tải lên từ kênh đăng ký',
      music: 'Âm nhạc thịnh hành',
      entertainment: 'Giải trí & Vlog',
      gaming: 'Trò chơi & Esports',
      sports: 'Thể thao',
      tech: 'Công nghệ & AI',
      podcast: 'Podcast & Kiến thức',
      bolero: 'Nhạc Bolero',
      news: 'Tin tức hôm nay'
    };
    els.sectionTitle.textContent = labels[category] || 'N&N TV';
    renderTvLoadingSkeleton(8);

    try {
      const isSmart = category === 'all' || category === 'foryou';
      const watched = state.history.slice(0, 12).map((x) => x.id).filter(Boolean).join(',');
      const recentSeen = isSmart ? getTvRecentImpressions(40) : [];
      const params = new URLSearchParams({ category });
      if (refresh || recentSeen.length > 0) params.set('refresh', '1');
      if (recentSeen.length) params.set('exclude', recentSeen.join(','));
      if (watched) params.set('watched', watched);
      const r = await fetch(`/api/home?${params.toString()}`);
      const d = await r.json();
      if (mySeq !== tvViewSeq) return;
      if (r.status === 403 && d?.code === 'ACCESS_REQUIRED') {
        showTvGate();
        return;
      }
      const items = d.items || [];
      if (isSmart && items.length) {
        recordTvImpressions(items.slice(0, 12).map((v) => v.id), items.length < 16);
      }
      renderCards(items);
    } catch (err) {
      if (mySeq !== tvViewSeq) return;
      els.grid.innerHTML = `<div style="grid-column:1/-1;color:#fca5a5;">Lỗi tải dữ liệu: ${esc(err.message)}</div>`;
    }
  }

  async function loadTvShorts() {
    if (state.kids.enabled) {
      return loadTvKidsFeed('explore', false);
    }
    const mySeq = ++tvViewSeq;
    els.kidsHero?.classList.add('hidden');
    els.kidsChips?.classList.add('hidden');
    els.kidsLangBar?.classList.add('hidden');
    els.kidsLoadMoreWrap?.classList.add('hidden');
    els.chips.classList.add('hidden');
    els.musicChips?.classList.add('hidden');
    els.searchPanel.classList.add('hidden');
    els.accountPanel.classList.add('hidden');
    els.sectionTitle.textContent = 'Shorts trên TV';
    renderTvLoadingSkeleton(8);
    try {
      const r = await fetch('/api/shorts');
      const d = await r.json();
      if (mySeq !== tvViewSeq) return;
      renderCards(d.items || [], 'Chưa có Shorts.');
    } catch (err) {
      if (mySeq !== tvViewSeq) return;
      els.grid.innerHTML = `<div style="grid-column:1/-1;color:#fca5a5;">Không thể tải Shorts: ${esc(err?.message || 'Lỗi kết nối')}</div>`;
    }
  }

  async function runTvSearch(q) {
    const clean = String(q || '').trim();
    if (!clean) return;
    const mySeq = ++tvViewSeq;
    els.searchInput.value = clean;
    if (!state.kids.enabled) {
      state.queries = [clean, ...state.queries.filter((x) => x.toLowerCase() !== clean.toLowerCase())].slice(0, 12);
      writeStore(STORAGE.queries, state.queries);
    }
    renderQuickQueries();
    els.sectionTitle.textContent = state.kids.enabled ? `Tìm kiếm an toàn: "${clean}"` : `Kết quả: "${clean}"`;
    renderTvLoadingSkeleton(8);
    try {
      const kidsParam = state.kids.enabled ? `&kids_age=${encodeURIComponent(state.kids.effectiveAge || 7)}` : '';
      const r = await fetch(`/api/search?q=${encodeURIComponent(clean)}${kidsParam}`);
      const d = await r.json();
      if (mySeq !== tvViewSeq) return;
      if (d.blockedByKidsShield) {
        els.sectionTitle.textContent = 'Gợi ý học hỏi an toàn phù hợp độ tuổi của bé';
        showToast(d.shieldMessage || 'Từ khóa chưa phù hợp độ tuổi của bé — đây là các chủ đề khám phá bổ ích!', 4200);
      }
      const safeSearchItems = state.kids.enabled
        ? (d.items || []).filter((v) => isClientKidsItemSafe(v))
        : (d.items || []);
      renderCards(safeSearchItems, `Không tìm thấy video phù hợp cho "${clean}".`);
      const first = els.grid.querySelector('.tv-focusable');
      if (first) focusElement(first);
    } catch (err) {
      if (mySeq !== tvViewSeq) return;
      els.grid.innerHTML = `<div style="grid-column:1/-1;color:#fca5a5;">Lỗi tìm kiếm: ${esc(err?.message || 'Mất kết nối')}</div>`;
    }
  }

  function buildTvKeyboard() {
    const keys = [
      'A','B','C','D','E','F','G','H','I','J',
      'K','L','M','N','O','P','Q','R','S','T',
      'U','V','W','X','Y','Z','0','1','2','3',
      '4','5','6','7','8','9','SPACE','BKSP','SEARCH'
    ];
    els.kbd.innerHTML = keys
      .map((k) => {
        if (k === 'SPACE') return '<button type="button" class="tv-key wide tv-focusable" data-k=" ">Dấu cách</button>';
        if (k === 'BKSP') return '<button type="button" class="tv-key tv-focusable" data-k="BKSP">⌫</button>';
        if (k === 'SEARCH') return '<button type="button" class="tv-key wide tv-focusable" style="background:#f1f5f9;color:#09090b;font-weight:800;" data-k="GO">Tìm</button>';
        return `<button type="button" class="tv-key tv-focusable" data-k="${k}">${k}</button>`;
      })
      .join('');
    els.kbd.querySelectorAll('.tv-key').forEach((btn) => {
      btn.addEventListener('click', () => {
        const k = btn.dataset.k;
        if (k === 'BKSP') els.searchInput.value = els.searchInput.value.slice(0, -1);
        else if (k === 'GO') runTvSearch(els.searchInput.value);
        else els.searchInput.value += k.toLowerCase();
      });
    });
  }

  function renderQuickQueries() {
    if (state.kids.enabled) {
      const promptQueries = (state.kids.curiosityPrompts || []).map((p) => p?.label || p?.query).filter(Boolean);
      const kidsDefaults = [
        'khám phá hệ mặt trời',
        'thế giới khủng long',
        'truyện tiếng anh song ngữ',
        'vì sao có cầu vồng',
        'tập vẽ sáng tạo cho bé',
        'lịch sử việt nam hoạt hình',
        'thí nghiệm khoa học vui',
        'nhạc thiếu nhi vui nhộn'
      ];
      const mergedKids = [...new Set([...promptQueries, ...kidsDefaults])].slice(0, 8);
      els.quickQueries.innerHTML = mergedKids
        .map((q) => `<button type="button" class="tv-chip tv-focusable" data-qq="${esc(q)}">${esc(q)}</button>`)
        .join('');
      els.quickQueries.querySelectorAll('[data-qq]').forEach((b) => {
        b.addEventListener('click', () => runTvSearch(b.dataset.qq));
      });
      return;
    }
    const defaults = ['nhạc trẻ việt nam', 'bolero hải ngoại', 'tin tức hôm nay', 'highlights bóng đá', 'phim hài việt nam', 'nhạc chill 4k'];
    const merged = [...new Set([...state.queries, ...defaults])].slice(0, 8);
    els.quickQueries.innerHTML = merged
      .map((q) => `<button type="button" class="tv-chip tv-focusable" data-qq="${esc(q)}">${esc(q)}</button>`)
      .join('');
    els.quickQueries.querySelectorAll('[data-qq]').forEach((b) => {
      b.addEventListener('click', () => runTvSearch(b.dataset.qq));
    });
  }

  function renderTvSubs() {
    ++tvViewSeq;
    els.kidsHero?.classList.add('hidden');
    els.kidsChips?.classList.add('hidden');
    els.kidsLangBar?.classList.add('hidden');
    els.kidsLoadMoreWrap?.classList.add('hidden');
    els.chips.classList.add('hidden');
    els.musicChips?.classList.add('hidden');
    els.searchPanel.classList.add('hidden');
    els.accountPanel.classList.add('hidden');
    els.sectionTitle.textContent = `Kênh đăng ký (${state.subs.length})`;
    if (!state.subs.length) {
      els.grid.innerHTML = '<div style="grid-column:1/-1;font-size:19px;color:#94a3b8;">Đăng nhập Google ở mục Tài khoản để đồng bộ toàn bộ kênh của bạn lên TV.</div>';
      return;
    }
    els.grid.innerHTML = state.subs
      .map(
        (c, i) => `
      <button type="button" class="tv-card tv-focusable" data-sub-idx="${i}" style="align-items:center;text-align:center;padding:20px;">
        <img src="${esc(c.avatar || '/icons/icon-192.png?v=3')}" alt="" style="width:92px;height:92px;border-radius:50%;object-fit:cover;" />
        <div class="tv-card-title" style="margin-top:8px;">${esc(c.name)}</div>
      </button>`
      )
      .join('');
    els.grid.querySelectorAll('[data-sub-idx]').forEach((btn, i) => {
      btn.addEventListener('click', async () => {
        const ch = state.subs[i];
        if (!ch?.id) return;
        const mySeq = ++tvViewSeq;
        els.sectionTitle.textContent = `Kênh: ${ch.name}`;
        els.grid.innerHTML = '<div style="grid-column:1/-1;color:#94a3b8;">Đang tải video kênh...</div>';
        try {
          const r = await fetch(`/api/channel/${encodeURIComponent(ch.id)}`);
          const d = await r.json();
          if (mySeq !== tvViewSeq) return;
          renderCards(d.items || [], 'Kênh này chưa có video.');
        } catch (err) {
          if (mySeq !== tvViewSeq) return;
          els.grid.innerHTML = `<div style="grid-column:1/-1;color:#fca5a5;">Không thể tải kênh: ${esc(err?.message || 'Lỗi mạng')}</div>`;
        }
      });
    });
  }

  let tvHistoryVersion = 0;
  let tvEventSource = null;

  function updateTvCardProgress(videoId, pct) {
    if (!videoId || !(pct > 0)) return;
    const clamped = Math.min(100, Math.max(2, Math.round(pct)));
    document.querySelectorAll(`.tv-card[data-vid="${CSS.escape(videoId)}"] .tv-thumb`).forEach((thumb) => {
      let bar = thumb.querySelector('.tv-card-prog');
      if (!bar) {
        bar = document.createElement('div');
        bar.className = 'tv-card-prog';
        bar.innerHTML = '<div class="tv-card-prog-fill"></div>';
        thumb.appendChild(bar);
      }
      const fill = bar.querySelector('.tv-card-prog-fill');
      if (fill) fill.style.width = `${clamped}%`;
    });
  }

  function mergeTvHistoryItems(incoming) {
    const byId = new Map();
    const ingest = (it) => {
      if (!it?.id) return;
      const prev = byId.get(it.id);
      if (!prev || Number(it.watchedAt || 0) >= Number(prev.watchedAt || 0)) {
        byId.set(it.id, { ...prev, ...it });
      }
    };
    (incoming || []).forEach(ingest);
    state.history.forEach(ingest);
    state.history = [...byId.values()]
      .sort((a, b) => Number(b.watchedAt || 0) - Number(a.watchedAt || 0))
      .slice(0, 300);
    writeStore(STORAGE.history, state.history);
  }

  let tvSseHideTimer = null;
  function disconnectTvRealtimeSync() {
    if (tvSseHideTimer) {
      clearTimeout(tvSseHideTimer);
      tvSseHideTimer = null;
    }
    if (tvEventSource) {
      try { tvEventSource.close(); } catch {}
      tvEventSource = null;
    }
  }

  function connectTvRealtimeSync() {
    if (!state.user || document.hidden || typeof EventSource === 'undefined') return;
    if (tvSseHideTimer) {
      clearTimeout(tvSseHideTimer);
      tvSseHideTimer = null;
    }
    if (tvEventSource && tvEventSource.readyState !== EventSource.CLOSED) return;
    try {
      const es = new EventSource('/api/user/events');
      tvEventSource = es;
      es.addEventListener('hello', (evt) => {
        try {
          const d = JSON.parse(evt.data || '{}');
          if (d.deviceId) state.selfDeviceId = String(d.deviceId);
          if (Number(d.version) > 0 && Number(d.version) !== tvHistoryVersion) {
            pullTvCloudHistory();
          }
        } catch {}
      });
      es.addEventListener('sync', (evt) => {
        try {
          const d = JSON.parse(evt.data || '{}');
          if (Number(d.version) > tvHistoryVersion) tvHistoryVersion = Number(d.version);
          if (d.type === 'cast_command') {
            if (d.senderDeviceId && state.selfDeviceId && d.senderDeviceId === state.selfDeviceId) return;
            if (d.targetDeviceId && state.selfDeviceId && d.targetDeviceId !== state.selfDeviceId) return;
            if (d.action === 'play' && d.videoId) {
              if (state.kids.enabled && state.kids.restLocked) {
                showKidsRestOverlay();
                return;
              }
              if (state.kids.enabled && !isClientKidsItemSafe({ title: d.title || '', channel: d.channel || '' })) {
                showToast('Đã chặn truyền phát nội dung không phù hợp khi đang bật Chế độ Bé', 3600);
                return;
              }
              const startAt = Math.max(0, Number(d.positionSec) || 0);
              showToast(`Đang phát từ ${d.senderName || 'Điện thoại'}`, 3200);
              openTvPlayer(
                { id: d.videoId, title: d.title || '', channel: d.channel || '', thumbnail: d.thumbnail || '' },
                null,
                { startSec: startAt }
              ).then(() => {
                if (d.ccEnabled) loadAndActivateTvCaptions(d.videoId, d.ccLang || '', true);
                else if (state.ccEnabled) disableTvCaptions(true);
              });
            } else if (d.action === 'pause' && state.playerOpen) {
              els.video.pause();
              showOsd(true);
            } else if (d.action === 'resume' && state.playerOpen) {
              els.video.play().catch(() => {});
              showOsd(true);
            } else if (d.action === 'seek' && state.playerOpen) {
              const delta = Number(d.deltaSec) || 0;
              if (delta !== 0) {
                seekBy(delta);
              } else {
                const target = Math.max(0, Number(d.positionSec) || 0);
                els.video.currentTime = target;
                showSeekHud(formatSec(target));
              }
            } else if (d.action === 'stop') {
              if (state.playerOpen) closeTvPlayer();
              showToast('Đã ngắt truyền phát từ thiết bị điều khiển');
            } else if (d.action === 'cc' && state.playerOpen && state.currentVideo?.id) {
              if (d.ccEnabled) loadAndActivateTvCaptions(state.currentVideo.id, d.ccLang || '', true);
              else disableTvCaptions(true);
            }
            return;
          }
          if (d.type === 'history_ping' && d.item?.id) {
            mergeTvHistoryItems([d.item]);
            updateTvCardProgress(d.item.id, Number(d.item.progressPct || 0));
          } else if (d.type === 'history_remove') {
            if (d.clearAll) {
              state.history = [];
              document.querySelectorAll('.tv-card-prog').forEach((el) => el.remove());
            } else if (d.id) {
              state.history = state.history.filter((x) => x.id !== d.id);
              document
                .querySelectorAll(`.tv-card[data-vid="${CSS.escape(d.id)}"] .tv-card-prog`)
                .forEach((el) => el.remove());
            }
            writeStore(STORAGE.history, state.history);
            if (state.tab === 'library') renderTvLibrary();
          } else if (d.type === 'state_sync' || d.type === 'resync') {
            pullTvCloudHistory(true);
          }
        } catch {}
      });
      es.onerror = () => {
        if (es.readyState === EventSource.CLOSED && tvEventSource === es) tvEventSource = null;
      };
    } catch {}
  }

  async function pullTvCloudHistory(force = false) {
    if (!state.user) return;
    try {
      const since = force ? 0 : tvHistoryVersion;
      const url = since > 0 ? `/api/user/history?since=${since}` : '/api/user/history';
      const r = await fetch(url, { cache: 'no-store' });
      if (!r.ok) return;
      const d = await r.json();
      if (Number(d.version) > tvHistoryVersion) tvHistoryVersion = Number(d.version);
      if (d.unchanged) return;
      if (Array.isArray(d.history)) {
        // Server list is authoritative when logged in so deletions on other devices NEVER resurrect!
        state.history = d.history
          .slice(0, 300)
          .sort((a, b) => Number(b.watchedAt || 0) - Number(a.watchedAt || 0));
        writeStore(STORAGE.history, state.history);
        if (state.tab === 'library') renderTvLibrary();
      }
    } catch {}
  }

  let tvLastPingMs = 0;
  function recordTvHistory(item, { progressSec, durationSec, preferBeacon = false } = {}) {
    if (!item?.id) return;
    const prev = state.history.find((x) => x.id === item.id);
    const now = Date.now();
    const sec = Number.isFinite(progressSec) ? Math.max(0, Math.floor(progressSec)) : Number(prev?.progressSec || 0);
    const dur = Number.isFinite(durationSec) && durationSec > 0 ? Math.floor(durationSec) : Number(prev?.durationSec || 0);
    const pct = dur > 0 ? Math.min(100, Math.max(1, Math.round((sec / dur) * 100))) : Number(prev?.progressPct || 0);
    const entry = {
      ...prev,
      ...item,
      watchedAt: now,
      progressSec: sec,
      durationSec: dur,
      progressPct: pct
    };
    state.history = [entry, ...state.history.filter((x) => x.id !== item.id)].slice(0, 300);
    writeStore(STORAGE.history, state.history);
    updateTvCardProgress(item.id, pct);
    if (state.user) {
      tvLastPingMs = now;
      const payload = JSON.stringify(entry);
      if (preferBeacon && typeof navigator.sendBeacon === 'function') {
        try {
          const blob = new Blob([payload], { type: 'application/json' });
          if (navigator.sendBeacon('/api/user/history/ping', blob)) return;
        } catch {}
      }
      fetch('/api/user/history/ping', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: payload,
        keepalive: true
      })
        .then((r) => (r.ok ? r.json() : null))
        .then((d) => {
          if (d && Number(d.version) > tvHistoryVersion) tvHistoryVersion = Number(d.version);
        })
        .catch(() => {});
    }
  }

  function flushTvProgress(preferBeacon = false) {
    if (!state.playerOpen || !state.currentVideo?.id || state.currentStream?.isLive) return;
    const v = els.video;
    if (!v || !Number.isFinite(v.currentTime) || v.currentTime < 1) return;
    const dur = Number.isFinite(v.duration) && v.duration > 0 ? v.duration : Number(state.currentStream?.durationSeconds || 0);
    recordTvHistory(state.currentVideo, { progressSec: v.currentTime, durationSec: dur, preferBeacon });
  }

  window.nnTvFlushState = () => flushTvProgress(true);

  let tvSeekPingTimer = null;
  setInterval(() => {
    if (state.playerOpen && state.currentVideo?.id && !els.video.paused && Date.now() - tvLastPingMs >= 10000) {
      flushTvProgress(false);
    }
  }, 4000);
  // Instant SSE cross-device sync + lightweight 3-min conditional fallback & 10-min Google sync
  let tvLastYtSync = Date.now();
  setInterval(() => {
    if (!document.hidden && state.user) {
      connectTvRealtimeSync();
      pullTvCloudHistory();
      if (Date.now() - tvLastYtSync >= 10 * 60 * 1000) {
        tvLastYtSync = Date.now();
        fetch('/api/auth/google/sync', { method: 'POST' })
          .then(() => initAuth())
          .catch(() => {});
      }
    }
  }, 180 * 1000);
  safeOn(els.video, 'seeked', () => {
    clearTimeout(tvSeekPingTimer);
    tvSeekPingTimer = setTimeout(() => flushTvProgress(false), 500);
  });
  window.addEventListener('beforeunload', () => flushTvProgress(true));
  window.addEventListener('pagehide', () => flushTvProgress(true));
  document.addEventListener('visibilitychange', () => {
    if (document.hidden) {
      flushTvProgress(true);
      if (tvEventSource && !tvSseHideTimer) {
        tvSseHideTimer = setTimeout(() => disconnectTvRealtimeSync(), 45_000);
      }
    } else {
      if (state.playerOpen && !els.video.paused) requestTvWakeLock();
      if (state.user) {
        connectTvRealtimeSync();
        pullTvCloudHistory();
      }
    }
  });

  async function renderTvLibrary() {
    els.kidsHero?.classList.add('hidden');
    els.kidsChips?.classList.add('hidden');
    els.kidsLangBar?.classList.add('hidden');
    els.kidsLoadMoreWrap?.classList.add('hidden');
    els.chips.classList.add('hidden');
    els.musicChips?.classList.add('hidden');
    els.searchPanel.classList.add('hidden');
    els.accountPanel.classList.add('hidden');
    els.sectionTitle.textContent = state.kids.enabled ? 'Đã xem của bé — Video an toàn gần đây' : 'Thư viện — Đã xem & Yêu thích';
    await pullTvCloudHistory();
    const seen = new Set();
    const merged = [...state.history, ...(state.kids.enabled ? [] : state.favorites)].filter((v) => {
      if (!v?.id || seen.has(v.id)) return false;
      if (state.kids.enabled && !isClientKidsItemSafe(v)) return false;
      seen.add(v.id);
      return true;
    });
    renderCards(merged, state.kids.enabled ? 'Bé chưa xem video nào trong mục này.' : 'Chưa có lịch sử hoặc video yêu thích.');
  }

  let tvQrPollTimer = null;
  let tvQrTickTimer = null;
  let tvQrSession = null;

  function stopTvQrPolling() {
    if (tvQrPollTimer) {
      clearInterval(tvQrPollTimer);
      tvQrPollTimer = null;
    }
    if (tvQrTickTimer) {
      clearInterval(tvQrTickTimer);
      tvQrTickTimer = null;
    }
    tvQrSession = null;
  }

  function renderQrSvgInto(container, text) {
    if (!container) return;
    if (typeof window.qrcode === 'function') {
      try {
        const qr = window.qrcode(0, 'M');
        qr.addData(text);
        qr.make();
        container.innerHTML = qr.createSvgTag({ cellSize: 5, margin: 1, scalable: true });
        return;
      } catch {}
    }
    container.innerHTML = '<div style="color:#111;font-size:14px;font-weight:700;padding:12px;text-align:center;">Vui lòng mở sys.id.vn/tv-login trên điện thoại và nhập mã bên cạnh</div>';
  }

  let tvQrSeq = 0;

  async function startTvQrLogin() {
    const myQrSeq = ++tvQrSeq;
    stopTvQrPolling();
    const qrBox = $('tvQrBox');
    const codeEl = $('tvQrDigits');
    const urlEl = $('tvQrShortUrl');
    const statusEl = $('tvQrStatus');
    if (qrBox) qrBox.innerHTML = '<div style="color:#111;font-size:14px;font-weight:700;">Đang tạo mã QR...</div>';
    if (codeEl) codeEl.textContent = '•••-•••';
    if (statusEl) {
      statusEl.classList.remove('expired');
      statusEl.textContent = 'Đang kết nối máy chủ...';
    }

    try {
      const r = await fetch('/api/auth/tv-device/start', { method: 'POST' });
      const d = await r.json();
      if (myQrSeq !== tvQrSeq) return;
      if (!r.ok || !d.code || !d.pollSecret) {
        throw new Error(d.error || 'Không tạo được mã đăng nhập TV');
      }
      if (state.tab !== 'account' || state.user) return;

      stopTvQrPolling();
      const expiresAt = Date.now() + Number(d.expiresIn || 600) * 1000;
      tvQrSession = { code: d.code, secret: d.pollSecret, expiresAt };
      renderQrSvgInto(qrBox, d.verifyUrl || `https://sys.id.vn/tv-login?code=${d.code}`);
      if (codeEl) codeEl.textContent = d.displayCode || `${d.code.slice(0, 3)}-${d.code.slice(3)}`;
      if (urlEl) urlEl.textContent = d.shortUrl || 'sys.id.vn/tv-login';

      const updateCountdown = () => {
        if (!tvQrSession || !statusEl) return;
        const left = Math.max(0, Math.ceil((tvQrSession.expiresAt - Date.now()) / 1000));
        if (left <= 0) {
          statusEl.classList.add('expired');
          statusEl.textContent = 'Mã đã hết hạn — bấm "Tạo mã QR mới"';
          stopTvQrPolling();
          return;
        }
        const m = Math.floor(left / 60);
        const s = String(left % 60).padStart(2, '0');
        statusEl.classList.remove('expired');
        statusEl.textContent = `● Đang chờ quét từ điện thoại (${m}:${s})`;
      };
      updateCountdown();
      tvQrTickTimer = setInterval(updateCountdown, 1000);

      tvQrPollTimer = setInterval(async () => {
        if (!tvQrSession || state.tab !== 'account' || state.user) {
          stopTvQrPolling();
          return;
        }
        try {
          const pr = await fetch(
            `/api/auth/tv-device/poll?code=${encodeURIComponent(tvQrSession.code)}&secret=${encodeURIComponent(tvQrSession.secret)}`,
            { cache: 'no-store' }
          );
          const pd = await pr.json();
          if (pd.status === 'approved') {
            stopTvQrPolling();
            if (window.NNTVBridge && typeof window.NNTVBridge.flushCookies === 'function') {
              try { window.NNTVBridge.flushCookies(); } catch {}
            }
            if (statusEl) statusEl.textContent = 'Đã xác nhận! Đang đồng bộ dữ liệu...';
            await initAuth();
            showToast('Đã đăng nhập Google thành công trên Smart TV!', 3800);
            renderTvAccount();
          } else if (pd.status === 'expired' || pd.status === 'invalid') {
            stopTvQrPolling();
            if (statusEl) {
              statusEl.classList.add('expired');
              statusEl.textContent = 'Mã đã hết hạn — bấm "Tạo mã QR mới"';
            }
          }
        } catch {}
      }, 2500);
    } catch (err) {
      if (statusEl) {
        statusEl.classList.add('expired');
        statusEl.textContent = err.message || 'Lỗi tạo mã QR';
      }
    }
  }

  async function triggerTvAppUpdate() {
    showToast('Đang kiểm tra bản cập nhật N&N TV mới nhất...');
    try {
      const r = await fetch('/api/app/version', { cache: 'no-store' });
      const info = r.ok ? await r.json() : null;
      const ver = info?.version || '5.3.0';
      const relUrl = info?.androidTv?.url || '/download/NN-MEDIA-TV.apk';
      const fullUrl = new URL(relUrl, location.origin).href;
      if (window.NNTVBridge && typeof window.NNTVBridge.triggerAppUpdate === 'function') {
        window.NNTVBridge.triggerAppUpdate(fullUrl, ver);
        return;
      }
      showToast('Phiên bản N&N TV hiện tại chưa hỗ trợ tự cập nhật — vui lòng tải NN-MEDIA-TV.apk v' + ver);
    } catch {
      showToast('Không kiểm tra được phiên bản mới. Vui lòng thử lại.');
    }
  }

  function renderTvAccount() {
    ++tvViewSeq;
    ++tvQrSeq;
    stopTvQrPolling();
    els.kidsHero?.classList.add('hidden');
    els.kidsChips?.classList.add('hidden');
    els.kidsLangBar?.classList.add('hidden');
    els.kidsLoadMoreWrap?.classList.add('hidden');
    els.chips.classList.add('hidden');
    els.musicChips?.classList.add('hidden');
    els.searchPanel.classList.add('hidden');
    els.grid.innerHTML = '';
    els.sectionTitle.textContent = 'Tài khoản & Đồng bộ';
    els.accountPanel.classList.remove('hidden');
    const inNativeTvApk = Boolean(window.NNTVBridge);
    if (state.user) {
      els.accountPanel.innerHTML = `
        <div style="display:flex;align-items:center;gap:18px;margin-bottom:20px;">
          <img src="${esc(state.user.avatar || '/icons/icon-192.png?v=3')}" style="width:74px;height:74px;border-radius:50%;" />
          <div>
            <div style="font-size:24px;font-weight:800;">${esc(state.user.displayName)}</div>
            <div style="font-size:16px;color:#94a3b8;">${esc(state.user.email || '')} • ${state.subs.length} kênh đăng ký • ${state.favorites.length} video thích</div>
          </div>
        </div>
        <div style="display:flex;gap:14px;flex-wrap:wrap;">
          <button class="tv-btn primary tv-focusable" id="tvSyncNowBtn" style="display:inline-flex;align-items:center;gap:8px;"><svg viewBox="0 0 24 24" width="18" height="18" fill="none" aria-hidden="true"><path d="M20 12a8 8 0 1 1-2.34-5.66L20 8.5M20 4v4.5h-4.5" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/></svg><span>Đồng bộ ngay</span></button>
          <button class="tv-btn ghost tv-focusable" id="tvAcctKidsSetupBtn" style="display:inline-flex;align-items:center;gap:8px;color:#7dd3fc;"><svg viewBox="0 0 24 24" width="18" height="18" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><path d="M12 22s8-4 8-10V5l-8-3-8 3v7c0 6 8 10 8 10z"/><path d="M9 12l2 2 4-4"/></svg><span>Chế độ Bé &amp; Giới hạn độ tuổi (AI)</span></button>
          ${inNativeTvApk ? '<button class="tv-btn ghost tv-focusable" id="tvAppUpdateBtn" style="display:inline-flex;align-items:center;gap:8px;color:#6ee7b7;"><svg viewBox="0 0 24 24" width="18" height="18" fill="none" aria-hidden="true"><rect x="3" y="3" width="18" height="18" rx="5.5" fill="currentColor" fill-opacity="0.14" stroke="currentColor" stroke-width="1.7"/><path d="M12 7.5v7.2m0 0-3-3m3 3 3-3M8.5 17h7" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"/></svg><span>Cập nhật ứng dụng</span></button>' : '<a class="tv-btn ghost tv-focusable" href="/" style="display:inline-flex;align-items:center;text-decoration:none;">Chuyển giao diện Web thường</a>'}
          <button class="tv-btn ghost tv-focusable" id="tvLogoutBtn" style="color:#fca5a5;">Đăng xuất Google</button>
        </div>`;
      $('tvSyncNowBtn').onclick = async () => {
        showToast('Đang đồng bộ dữ liệu...');
        await fetch('/api/auth/google/sync', { method: 'POST' }).catch(() => {});
        await initAuth();
        await initKidsProfileState();
        showToast('Đã đồng bộ xong!');
        renderTvAccount();
      };
      const acctKidsBtn = $('tvAcctKidsSetupBtn');
      if (acctKidsBtn) acctKidsBtn.onclick = () => openKidsParentModal({ quickStart: false });
      const tvUpdBtn = $('tvAppUpdateBtn');
      if (tvUpdBtn) {
        tvUpdBtn.onclick = () => triggerTvAppUpdate();
      }
      $('tvLogoutBtn').onclick = async () => {
        disconnectTvRealtimeSync();
        await fetch('/api/auth/logout', { method: 'POST' }).catch(() => {});
        if (window.NNTVBridge && typeof window.NNTVBridge.flushCookies === 'function') {
          try { window.NNTVBridge.flushCookies(); } catch {}
        }
        resetTvAccountState();
        els.accountNavLabel.textContent = 'Tài khoản';
        if (tvGateEmailCurrent) {
          showTvGateGoogleVerify(tvGateEmailCurrent, 0, 3);
        } else {
          showTvGate('');
        }
      };
    } else {
      const inNativeTvApk = Boolean(window.NNTVBridge);
      els.accountPanel.innerHTML = `
        <div class="tv-qr-layout">
          <div class="tv-qr-col">
            <div class="tv-qr-box" id="tvQrBox"></div>
            <div class="tv-qr-status" id="tvQrStatus">Đang tạo mã QR...</div>
          </div>
          <div class="tv-qr-info">
            <h2>Đăng nhập Google bằng điện thoại</h2>
            <ol class="tv-qr-steps">
              <li>Mở <b>Camera</b> trên điện thoại quét mã QR bên trái, hoặc truy cập <span class="tv-qr-url" id="tvQrShortUrl">sys.id.vn/tv-login</span></li>
              <li>Nhập mã 6 số hiển thị bên dưới và xác nhận tài khoản <b>Google</b> của bạn.</li>
              <li>TV sẽ tự động đăng nhập &amp; đồng bộ Kênh đăng ký, Video đã thích ngay lập tức (không cần nhập mật khẩu trên TV).</li>
            </ol>
            <div class="tv-qr-code-wrap">
              <span class="tv-qr-code-label">Mã TV</span>
              <span class="tv-qr-code-digits" id="tvQrDigits">•••-•••</span>
            </div>
            <div class="tv-qr-actions">
              <button type="button" class="tv-btn primary tv-focusable" id="tvQrRefreshBtn" style="display:inline-flex;align-items:center;gap:8px;"><svg viewBox="0 0 24 24" width="18" height="18" fill="none" aria-hidden="true"><path d="M20 12a8 8 0 1 1-2.34-5.66L20 8.5M20 4v4.5h-4.5" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/></svg><span>Tạo mã QR mới</span></button>
              <button type="button" class="tv-btn ghost tv-focusable" id="tvAcctKidsSetupBtn" style="display:inline-flex;align-items:center;gap:8px;color:#7dd3fc;"><svg viewBox="0 0 24 24" width="18" height="18" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><path d="M12 22s8-4 8-10V5l-8-3-8 3v7c0 6 8 10 8 10z"/><path d="M9 12l2 2 4-4"/></svg><span>Chế độ Bé &amp; Giới hạn độ tuổi (AI)</span></button>
              ${inNativeTvApk ? '<button type="button" class="tv-btn ghost tv-focusable" id="tvAppUpdateBtn" style="display:inline-flex;align-items:center;gap:8px;color:#6ee7b7;"><svg viewBox="0 0 24 24" width="18" height="18" fill="none" aria-hidden="true"><rect x="3" y="3" width="18" height="18" rx="5.5" fill="currentColor" fill-opacity="0.14" stroke="currentColor" stroke-width="1.7"/><path d="M12 7.5v7.2m0 0-3-3m3 3 3-3M8.5 17h7" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"/></svg><span>Cập nhật ứng dụng</span></button>' : '<a class="tv-btn ghost tv-focusable" href="/" style="display:inline-flex;align-items:center;text-decoration:none;">Chuyển giao diện Web thường</a>'}
            </div>
          </div>
        </div>`;
      const acctKidsBtn2 = $('tvAcctKidsSetupBtn');
      if (acctKidsBtn2) acctKidsBtn2.onclick = () => openKidsParentModal({ quickStart: false });
      const tvUpdBtn2 = $('tvAppUpdateBtn');
      if (tvUpdBtn2) {
        tvUpdBtn2.onclick = () => triggerTvAppUpdate();
      }
      const refreshBtn = $('tvQrRefreshBtn');
      if (refreshBtn) {
        refreshBtn.onclick = () => startTvQrLogin();
        focusElement(refreshBtn);
      }
      startTvQrLogin();
    }
  }

  // ============================================================
  // Fullscreen 4K/1080p TV Player + Remote OSD + Up-Next Strip
  // ============================================================
  let osdTimer = null;
  let seekHudTimer = null;

  // Visual Smart-TV Timeline Scrubbing (smooth 0ms preview + adaptive step + auto/OK commit)
  let scrubActive = false;
  let scrubBaseSec = 0;
  let scrubTargetSec = 0;
  let scrubStreak = 0;
  let scrubLastDir = 0;
  let scrubLastKeyAt = 0;
  let scrubCommitTimer = null;

  function getActiveVideoDuration() {
    if (Number.isFinite(els.video?.duration) && els.video.duration > 0) return els.video.duration;
    return Number(state.currentStream?.durationSeconds) || 0;
  }

  function renderTimelineAt(sec, dur) {
    if (els.timeCur) els.timeCur.textContent = formatSec(sec);
    if (dur > 0) {
      const pct = Math.max(0, Math.min(100, (sec / dur) * 100));
      if (els.progFill) els.progFill.style.width = `${pct}%`;
      if (els.progThumb) els.progThumb.style.left = `${pct}%`;
      if (els.scrubPreview) {
        const clampedPct = Math.max(7, Math.min(93, pct));
        els.scrubPreview.style.left = `${clampedPct}%`;
      }
    }
  }

  function cancelTimelineScrub(restoreVisual = true) {
    clearTimeout(scrubCommitTimer);
    scrubCommitTimer = null;
    if (!scrubActive) return;
    scrubActive = false;
    scrubStreak = 0;
    scrubLastDir = 0;
    els.progBar?.classList.remove('scrubbing');
    els.scrubPreview?.classList.add('hidden');
    if (restoreVisual) {
      renderTimelineAt(els.video?.currentTime || 0, getActiveVideoDuration());
    }
  }

  function commitTimelineScrub() {
    clearTimeout(scrubCommitTimer);
    scrubCommitTimer = null;
    if (!scrubActive) return;
    const dur = getActiveVideoDuration();
    const target = Math.max(0, dur > 0 ? Math.min(dur - 0.4, scrubTargetSec) : scrubTargetSec);
    const delta = Math.round(target - scrubBaseSec);
    scrubActive = false;
    scrubStreak = 0;
    scrubLastDir = 0;
    els.progBar?.classList.remove('scrubbing');
    els.scrubPreview?.classList.add('hidden');
    if (els.video) els.video.currentTime = target;
    renderTimelineAt(target, dur);
    if (Math.abs(delta) >= 1) {
      showSeekHud(`${formatSec(target)} (${delta > 0 ? '+' : ''}${delta}s)`);
    }
    showOsd(true);
  }

  function stepTimelineScrub(dir) {
    const dur = getActiveVideoDuration();
    if (dur <= 0) {
      seekBy(dir * 10);
      return;
    }
    const now = Date.now();
    if (!scrubActive) {
      scrubActive = true;
      scrubBaseSec = Number(els.video?.currentTime) || 0;
      scrubTargetSec = scrubBaseSec;
      scrubStreak = 0;
      scrubLastDir = 0;
    }
    if (dir === scrubLastDir && now - scrubLastKeyAt < 520) {
      scrubStreak += 1;
    } else {
      scrubStreak = 1;
      scrubLastDir = dir;
    }
    scrubLastKeyAt = now;

    // Adaptive acceleration: crisp 10s steps on single taps -> 15s -> 30s -> 60s when holding/tapping rapidly!
    let step = 10;
    if (dur >= 900 && scrubStreak >= 10) step = 60;
    else if (dur >= 360 && scrubStreak >= 6) step = 30;
    else if (scrubStreak >= 3) step = 15;

    scrubTargetSec = Math.max(0, Math.min(dur - 0.5, scrubTargetSec + dir * step));
    const delta = Math.round(scrubTargetSec - scrubBaseSec);

    els.progBar?.classList.add('scrubbing');
    els.scrubPreview?.classList.remove('hidden');
    if (els.scrubTime) els.scrubTime.textContent = formatSec(scrubTargetSec);
    if (els.scrubDelta) {
      els.scrubDelta.textContent = delta === 0 ? '' : `${delta > 0 ? '+' : ''}${delta}s`;
    }
    renderTimelineAt(scrubTargetSec, dur);
    showOsd(true);

    clearTimeout(scrubCommitTimer);
    scrubCommitTimer = setTimeout(() => {
      if (scrubActive) commitTimelineScrub();
    }, 950);
  }

  function showOsd(autoHide = true) {
    els.osd.classList.add('visible');
    clearTimeout(osdTimer);
    if (autoHide && !els.video.paused && els.settingsModal.classList.contains('hidden') && els.upNextDrawer.classList.contains('hidden')) {
      osdTimer = setTimeout(() => els.osd.classList.remove('visible'), 4200);
    }
  }

  function hideOsd() {
    clearTimeout(osdTimer);
    els.osd.classList.remove('visible');
  }

  function showSeekHud(txt) {
    els.seekHud.textContent = txt;
    els.seekHud.classList.remove('hidden');
    clearTimeout(seekHudTimer);
    seekHudTimer = setTimeout(() => els.seekHud.classList.add('hidden'), 900);
  }

  let tvWakeLock = null;
  async function requestTvWakeLock() {
    if (document.visibilityState !== 'visible' || !('wakeLock' in navigator)) return;
    if (tvWakeLock && !tvWakeLock.released) return;
    try {
      tvWakeLock = await navigator.wakeLock.request('screen');
      tvWakeLock.addEventListener('release', () => { tvWakeLock = null; });
    } catch {}
  }
  async function releaseTvWakeLock() {
    if (!tvWakeLock) return;
    const s = tvWakeLock;
    tvWakeLock = null;
    try { await s.release(); } catch {}
  }

  function renderTvLoadingSkeleton(count = 8) {
    let html = '';
    for (let i = 0; i < count; i++) {
      html += '<div class="tv-skel-card" aria-hidden="true"><div class="tv-skel-thumb"></div><div class="tv-skel-line"></div><div class="tv-skel-line short"></div></div>';
    }
    els.grid.innerHTML = html;
  }

  function destroyHls() {
    if (tvDualAudioEl) {
      try { tvDualAudioEl.pause(); tvDualAudioEl.removeAttribute('src'); } catch {}
    }
    if (els.video) {
      els.video.muted = false;
      els.video.onerror = null;
      els.video.onloadedmetadata = null;
      els.video.oncanplay = null;
    }
    if (state.hls) {
      try { state.hls.destroy(); } catch {}
      state.hls = null;
    }
  }

  let tvDualAudioEl = null;
  function getTvDualAudioEl() {
    if (!tvDualAudioEl) {
      tvDualAudioEl = document.createElement('audio');
      tvDualAudioEl.preload = 'auto';
      tvDualAudioEl.style.display = 'none';
      document.body.appendChild(tvDualAudioEl);
    }
    return tvDualAudioEl;
  }

  function showTvPlayerLoading(initial = false, item = null) {
    if (!els.playerLoading) return;
    els.playerLoading.classList.toggle('initial-load', Boolean(initial));
    if (initial && item) {
      const thumb = resolveBestThumbUrl(item.thumbnail, item.id);
      if (els.playerLoadingBg) {
        if (thumb && /^https?:\/\//i.test(thumb)) {
          els.playerLoadingBg.style.backgroundImage = `url("${thumb.replace(/"/g, '%22')}")`;
          els.playerLoadingBg.classList.add('has-art');
        } else {
          els.playerLoadingBg.style.backgroundImage = '';
          els.playerLoadingBg.classList.remove('has-art');
        }
      }
      if (els.playerLoadingTitle) els.playerLoadingTitle.textContent = item.title || 'Đang mở video...';
      if (els.playerLoadingSub) els.playerLoadingSub.textContent = state.kids.enabled ? 'Đang chuẩn bị bài học & video an toàn...' : 'Đang chuẩn bị luồng phát sắc nét...';
    }
    els.playerLoading.classList.remove('hidden');
  }

  function getTvMaxQualityHeight() {
    // Auto mode caps strictly at 1080p for instant startup; 1440p (2K) / 2160p (4K) are manual-only!
    return 1080;
  }

  function getTvBandwidthEstimate() {
    try {
      const saved = Number(sessionStorage.getItem('nn_bw_est_bps_v2') || 0);
      if (saved >= 2000000 && saved <= 60000000) return saved;
    } catch {}
    return 22000000; // Smart TV default 22 Mbps -> crisp 1080p/1440p/4K immediately, drops only on weak Wi-Fi
  }

  function pickTvPreferredStream(data) {
    const streams = data?.videoStreams || [];
    const prefQ = state.prefs.manualQualityLock ? String(state.prefs.quality || 'auto') : 'auto';
    if (prefQ === 'auto' || !streams.length) return null;
    const exact = streams.find((s) => s.quality === prefQ);
    if (exact) return exact;
    const prefH = parseInt(prefQ, 10);
    if (Number.isFinite(prefH) && prefH > 0) {
      const hlsPool = streams.filter((s) => s.type === 'hls');
      const pool = hlsPool.length ? hlsPool : streams;
      const byExactH = pool.find((s) => Number(s.height) === prefH);
      if (byExactH) return byExactH;
      const below = pool
        .filter((s) => Number(s.height) > 0 && Number(s.height) <= prefH)
        .sort((a, b) => Number(b.height) - Number(a.height));
      if (below[0]) return below[0];
      const lowest = [...pool].sort((a, b) => Number(a.height || 0) - Number(b.height || 0))[0];
      if (lowest) return lowest;
    }
    return null;
  }

  function applyTvSource(url, startTime = 0, retryState = null) {
    destroyHls();
    const v = els.video;
    const mySeq = tvWatchSeq;
    const fb = retryState || { refreshed: false, mp4Tried: false };
    const isHls = url.includes('/api/hls');
    const isAutoMaster = url.includes('/api/hls-master/') && !url.includes('height=');
    els.playerLoading.classList.remove('hidden');

    const tryPlaybackRecovery = async (resumeAt) => {
      if (mySeq !== tvWatchSeq || !state.playerOpen || !state.currentVideo?.id) return false;
      // 1) Refresh signed stream URLs once (backend also clears stale hls_playlist_cache!)
      if (!fb.refreshed) {
        try {
          const kidsAge = state.kids.enabled ? `&kids_age=${encodeURIComponent(state.kids.effectiveAge || 7)}` : '';
          const rr = await fetch(`/api/video/${encodeURIComponent(state.currentVideo.id)}?refresh=1${kidsAge}`);
          if (mySeq !== tvWatchSeq || !state.playerOpen) return true;
          if (rr.status === 403) {
            const errBody = await rr.json().catch(() => ({}));
            if (errBody?.code === 'KIDS_SHIELD_BLOCKED') {
              closeTvPlayer();
              showToast(errBody.error || 'Video này không nằm trong độ tuổi cho phép của bé.', 3800);
              return true;
            }
          }
          if (rr.ok) {
            const fresh = await rr.json();
            state.currentStream = fresh;
            const prefS = pickTvPreferredStream(fresh);
            const nextUrl = prefS?.proxyUrl || fresh.masterHlsProxyUrl || fresh.videoStreams?.[0]?.proxyUrl;
            if (nextUrl) {
              applyTvSource(nextUrl, resumeAt, { refreshed: true, mp4Tried: fb.mp4Tried });
              return true;
            }
          }
        } catch {}
      }
      // 2) Fallback to progressive MP4 if HLS failed on this TV WebView / network
      if (!fb.mp4Tried) {
        const prog = (state.currentStream?.videoStreams || []).find((s) => s.type === 'progressive' && s.proxyUrl);
        if (prog && prog.proxyUrl !== url) {
          els.qualityBadge.textContent = prog.quality || 'MP4';
          applyTvSource(prog.proxyUrl, resumeAt, { refreshed: true, mp4Tried: true });
          return true;
        }
      }
      return false;
    };

    const isDual = url.includes('/api/stream') && Boolean(state.currentStream?.videoStreams?.some((s) => s.proxyUrl === url && s.type === 'dual')) && Boolean(state.currentStream?.audioStream?.proxyUrl);
    if (isDual) {
      const aud = getTvDualAudioEl();
      const audUrl = state.currentStream.audioStream.proxyUrl;
      v.muted = true;
      v.onerror = () => {
        if (mySeq !== tvWatchSeq || !state.playerOpen) return;
        const resumeAt = Number.isFinite(v.currentTime) && v.currentTime > 1 ? v.currentTime : startTime;
        tryPlaybackRecovery(resumeAt).then((recovered) => {
          if (!recovered && mySeq === tvWatchSeq && state.playerOpen) {
            els.playerLoading.classList.add('hidden');
            showToast('Không thể phát luồng video này, hãy thử mở lại', 3500);
          }
        });
      };
      aud.src = audUrl;
      v.src = url;
      const syncAud = () => {
        try {
          aud.playbackRate = Number(state.prefs.speed) || 1;
          if (Math.abs((aud.currentTime || 0) - (v.currentTime || 0)) > 0.35) {
            aud.currentTime = v.currentTime || 0;
          }
          if (!v.paused && aud.paused) aud.play().catch(() => {});
        } catch {}
      };
      v.onloadedmetadata = () => {
        if (startTime > 0) { v.currentTime = startTime; aud.currentTime = startTime; }
        v.playbackRate = Number(state.prefs.speed) || 1;
        aud.playbackRate = v.playbackRate;
        v.play().catch(() => {});
        aud.play().catch(() => {});
      };
      v.oncanplay = syncAud;
      return;
    }

    if (isHls && window.Hls && window.Hls.isSupported()) {
      const isLiveTv = Boolean(state.currentStream?.isLive || state.currentVideo?.isLive);
      const hlsCfg = {
        enableWorker: true,
        progressive: true,
        testBandwidth: false,
        autoStartLoad: false,
        lowLatencyMode: isLiveTv,
        startFragPrefetch: true,
        capLevelToPlayerSize: false,
        startLevel: isAutoMaster ? -1 : undefined,
        abrEwmaDefaultEstimate: getTvBandwidthEstimate(),
        abrBandWidthFactor: 0.90,
        abrBandWidthUpFactor: 0.85,
        abrEwmaFastVoD: 1.8,
        abrEwmaSlowVoD: 4.5,
        maxBufferLength: isLiveTv ? 10 : 24,
        maxMaxBufferLength: isLiveTv ? 20 : 45,
        maxBufferSize: isLiveTv ? 24 * 1000 * 1000 : 48 * 1000 * 1000,
        backBufferLength: isLiveTv ? 8 : 30,
        fragLoadingMaxRetry: 4,
        levelLoadingMaxRetry: 3
      };
      if (isLiveTv) {
        hlsCfg.liveSyncDurationCount = 1.5;
        hlsCfg.liveMaxLatencyDurationCount = 4;
        hlsCfg.maxLiveSyncPlaybackRate = 1.15;
        hlsCfg.liveDurationInfinity = true;
      }
      const hls = new window.Hls(hlsCfg);
      state.hls = hls;
      let recoveries = 0;
      let tvFrags = 0;
      let tvAbrReleased = !isAutoMaster;
      let tvStartSeekDone = !(startTime > 1);
      let tvStartedPlayback = false;
      const applyTvStartSeek = () => {
        if (tvStartSeekDone || !(startTime > 1)) return;
        try {
          if (v.readyState >= 1) {
            const target = Number.isFinite(v.duration) && v.duration > 5
              ? Math.min(startTime, Math.max(0, v.duration - 2))
              : startTime;
            if (Math.abs((v.currentTime || 0) - target) > 1.2) v.currentTime = target;
            tvStartSeekDone = true;
          }
        } catch {}
      };
      const hlsUrl =
        url.includes('/api/hls-master/') && !url.includes('multi_audio=')
          ? `${url}${url.includes('?') ? '&' : '?'}multi_audio=1`
          : url;
      hls.loadSource(hlsUrl);
      hls.attachMedia(v);
      hls.on(window.Hls.Events.MANIFEST_PARSED, (_, parsed) => {
        if (isAutoMaster && parsed?.levels?.length) {
          const maxH = getTvMaxQualityHeight();
          const est = getTvBandwidthEstimate();
          const indexed = parsed.levels.map((lv, idx) => ({
            idx,
            q: Math.min(lv.width || lv.height || 0, lv.height || lv.width || 0) || lv.height || 0,
            bw: Number(lv.averageBitrate) || Number(lv.bitrate) || 0
          }));
          const within = indexed.filter((x) => x.q > 0 && x.q <= maxH);
          const pool = within.length ? within : indexed;
          const cap = pool.reduce((b, c) => (c.q > b.q || (c.q === b.q && c.bw > b.bw) ? c : b), pool[0]);
          const fit = pool.filter((x) => x.bw <= est * 1.35);
          const start = fit.length
            ? fit.reduce((b, c) => (c.q > b.q || (c.q === b.q && c.bw > b.bw) ? c : b), fit[0])
            : pool.reduce((l, c) => (c.bw < l.bw ? c : l), pool[0]);
          hls.autoLevelCapping = cap.idx;
          hls.startLevel = start.idx;
          hls.nextLoadLevel = start.idx;
          hls.loadLevel = start.idx;
          if (start.q) els.qualityBadge.textContent = `Auto ${start.q}p`;
        }
        // Restore selected audio track across quality switches
        if (state.activeAudioId && hls.audioTracks?.length > 1) {
          const apiTracks = state.currentStream?.audioTracks || [];
          const wantIdx = apiTracks.findIndex((t, i) => t.id === state.activeAudioId || String(i) === state.activeAudioId);
          if (wantIdx >= 0 && wantIdx < hls.audioTracks.length) hls.audioTrack = wantIdx;
        }
        hls.startLoad(startTime > 1 ? startTime : -1);
        v.onloadedmetadata = () => applyTvStartSeek();
        v.oncanplay = () => applyTvStartSeek();
        v.playbackRate = Number(state.prefs.speed) || 1;
        tvStartedPlayback = true;
        v.play().catch(() => {});
      });
      hls.on(window.Hls.Events.FRAG_BUFFERED, (_, bData) => {
        if (bData?.frag?.type === 'main') {
          applyTvStartSeek();
          if (!tvStartedPlayback && v.paused) {
            tvStartedPlayback = true;
            v.play().catch(() => {});
          }
        }
      });
      hls.on(window.Hls.Events.LEVEL_SWITCHED, (_, lvData) => {
        if (isAutoMaster && hls.levels?.[lvData.level]) {
          const lv = hls.levels[lvData.level];
          const q = Math.min(lv.width || lv.height || 0, lv.height || lv.width || 0) || lv.height;
          if (q) els.qualityBadge.textContent = `Auto ${q}p`;
        }
      });
      hls.on(window.Hls.Events.FRAG_LOADED, (_, fragData) => {
        const bytes = fragData?.frag?.stats?.total || 0;
        if (fragData?.frag?.type === 'main' && bytes >= 200000 && hls.bandwidthEstimate > 800000) {
          try { sessionStorage.setItem('nn_bw_est_bps_v2', String(Math.round(hls.bandwidthEstimate))); } catch {}
        }
        if (!tvAbrReleased && fragData?.frag?.type === 'main') {
          tvFrags += 1;
          if (tvFrags >= 2) {
            tvAbrReleased = true;
            // Use nextLevel (never currentLevel) so already-buffered MSE segments are never flushed mid-playback!
            hls.nextLevel = -1;
          }
        }
      });
      hls.on(window.Hls.Events.ERROR, (_, err) => {
        if (!tvAbrReleased && err.details === window.Hls.ErrorDetails.BUFFER_STALLED_ERROR) {
          tvAbrReleased = true;
          hls.nextLevel = -1;
        }
        if (err.fatal) {
          if (err.type === window.Hls.ErrorTypes.NETWORK_ERROR && recoveries < 3) {
            recoveries += 1;
            hls.startLoad();
          } else if (err.type === window.Hls.ErrorTypes.MEDIA_ERROR && recoveries < 2) {
            recoveries += 1;
            hls.recoverMediaError();
          } else {
            const resumeAt = Number.isFinite(v.currentTime) && v.currentTime > 1 ? v.currentTime : startTime;
            tryPlaybackRecovery(resumeAt).then((recovered) => {
              if (!recovered && mySeq === tvWatchSeq && state.playerOpen) {
                els.playerLoading.classList.add('hidden');
                showToast('Kết nối phát video bị gián đoạn, hãy thử mở lại', 3500);
              }
            });
          }
        }
      });
    } else {
      v.onerror = () => {
        if (mySeq !== tvWatchSeq || !state.playerOpen) return;
        const resumeAt = Number.isFinite(v.currentTime) && v.currentTime > 1 ? v.currentTime : startTime;
        tryPlaybackRecovery(resumeAt).then((recovered) => {
          if (!recovered && mySeq === tvWatchSeq && state.playerOpen) {
            els.playerLoading.classList.add('hidden');
            showToast('Không thể phát luồng video này, hãy thử mở lại', 3500);
          }
        });
      };
      v.src = url;
      v.onloadedmetadata = () => {
        if (startTime > 0) v.currentTime = startTime;
        v.playbackRate = Number(state.prefs.speed) || 1;
        v.play().catch(() => {});
      };
    }
  }

  let tvWatchSeq = 0;
  let tvKidsSignalSentId = '';
  const tvBackStack = [];

  async function openTvPlayer(item, triggerEl = null, { fromBackStack = false, startSec = null } = {}) {
    if (!item?.id) return;
    if (state.kids.enabled && state.kids.restLocked) {
      showKidsRestOverlay();
      return;
    }
    if (state.kids.enabled && !isClientKidsItemSafe(item)) {
      showToast('Nội dung này đã được ẩn để bảo vệ độ tuổi của bé.', 3400);
      return;
    }
    const mySeq = ++tvWatchSeq;
    tvKidsSignalSentId = '';
    if (state.kids.enabled && Number(state.prefs.speed) > 1) {
      state.prefs.speed = 1;
    }
    // Flush previous TV video progress before switching to a new video
    if (state.playerOpen && state.currentVideo?.id && state.currentVideo.id !== item.id) {
      flushTvProgress();
      if (!fromBackStack) {
        tvBackStack.push({ ...state.currentVideo });
        if (tvBackStack.length > 30) tvBackStack.shift();
      }
    }
    // Immediately stop old video stream to prevent stale audio/ended events during async fetch
    destroyHls();
    els.video.pause();
    if (triggerEl) state.lastFocusedBeforePlayer = triggerEl;
    state.playerOpen = true;
    state.activeAudioId = null;
    state.currentVideo = item;
    state.currentStream = null;
    state.related = [];
    state.relatedPage = 0;
    state.relatedLoadingMore = false;
    state.relatedKidsCycleIdx = 0;
    resetTvCaptionsForNewVideo();
    cancelTimelineScrub(false);
    els.player.classList.remove('hidden');
    els.upNextDrawer.classList.add('hidden');
    els.settingsModal.classList.add('hidden');
    els.playerTitle.textContent = item.title || 'Đang tải...';
    els.playerSub.textContent = [item.channel, item.views].filter(Boolean).join(' • ');
    updatePlayerKidsMeta(item);
    els.qualityBadge.textContent = 'Auto';
    if (els.progFill) els.progFill.style.width = '0%';
    if (els.progBuf) els.progBuf.style.width = '0%';
    if (els.progThumb) els.progThumb.style.left = '0%';
    if (els.timeCur) els.timeCur.textContent = '0:00';
    if (els.timeDur) els.timeDur.textContent = '0:00';
    setPlayPauseBtnState(true);
    showTvPlayerLoading(true, item);
    showOsd(true);
    focusElement(els.playPauseBtn);

    // Record realtime cross-device history & check explicit Cast startSec or synced resume timestamp
    const prevTvHist = state.history.find((x) => x.id === item.id);
    const hasExplicitStart = startSec !== null && startSec !== undefined && Number.isFinite(Number(startSec));
    const resumeTvSec = hasExplicitStart
      ? Math.max(0, Math.floor(Number(startSec)))
      : !item.isLive && prevTvHist && Number(prevTvHist.progressSec) >= 5 && Number(prevTvHist.progressPct || 0) < 95
        ? Math.floor(Number(prevTvHist.progressSec))
        : 0;
    recordTvHistory(item, { progressSec: resumeTvSec > 0 ? resumeTvSec : undefined });

    // Load related videos & caption tracks in parallel (guarded by tvWatchSeq + anti-ping-pong exclude!)
    const excludeRecent = [item.id, ...tvBackStack.slice(-8).map((x) => x.id)].filter(Boolean).join(',');
    const relParams = new URLSearchParams();
    if (state.kids.enabled) relParams.set('kids_age', String(state.kids.effectiveAge || 7));
    if (excludeRecent) relParams.set('exclude', excludeRecent);
    const relQs = relParams.toString() ? `?${relParams.toString()}` : '';
    const kidsQuerySuffix = state.kids.enabled ? `?kids_age=${encodeURIComponent(state.kids.effectiveAge || 7)}` : '';
    fetchTvCaptionTracks(item.id);
    fetch(`/api/related/${encodeURIComponent(item.id)}${relQs}`)
      .then((r) => r.json())
      .then((d) => {
        if (mySeq !== tvWatchSeq || !state.playerOpen) return;
        state.related = state.kids.enabled
          ? (d.items || []).filter((v) => isClientKidsItemSafe(v))
          : (d.items || []);
        renderUpNextRow();
      })
      .catch(() => {});

    try {
      let r = await fetch(`/api/video/${encodeURIComponent(item.id)}${kidsQuerySuffix}`);
      let data = await r.json().catch(() => ({}));
      if (mySeq !== tvWatchSeq || !state.playerOpen) return;
      if (!r.ok && r.status !== 403) {
        const refSep = kidsQuerySuffix ? '&' : '?';
        r = await fetch(`/api/video/${encodeURIComponent(item.id)}${kidsQuerySuffix}${refSep}refresh=1`);
        data = await r.json().catch(() => ({}));
        if (mySeq !== tvWatchSeq || !state.playerOpen) return;
      }
      if (!r.ok) {
        if (r.status === 403 && data?.code === 'KIDS_SHIELD_BLOCKED') {
          closeTvPlayer();
          showToast(data.error || 'Video này không nằm trong độ tuổi cho phép của bé.', 3800);
          return;
        }
        throw new Error(data.error || 'Không thể phát video');
      }
      // TOCTOU defense: re-verify real fetched title/channel when external deep-link / Cast omitted metadata
      if (state.kids.enabled && !isClientKidsItemSafe(data)) {
        closeTvPlayer();
        showToast('Nội dung này đã được ẩn để bảo vệ độ tuổi của bé.', 3400);
        return;
      }
      state.currentStream = data;
      els.playerTitle.textContent = data.title || item.title;
      els.playerSub.textContent = [data.channel, data.views].filter(Boolean).join(' • ');
      updatePlayerKidsMeta({ ...item, ...data, learningPillar: item.learningPillar, learningTag: item.learningTag, ageBadge: item.ageBadge });

      const preferredStream = pickTvPreferredStream(data);
      let url = preferredStream?.proxyUrl || data.masterHlsProxyUrl || data.videoStreams?.[0]?.proxyUrl;
      if (!url) {
        const refSep = kidsQuerySuffix ? '&' : '?';
        const rr = await fetch(`/api/video/${encodeURIComponent(item.id)}${kidsQuerySuffix}${refSep}refresh=1`);
        if (mySeq !== tvWatchSeq || !state.playerOpen) return;
        if (rr.ok) {
          const fresh = await rr.json().catch(() => null);
          if (fresh) {
            data = fresh;
            state.currentStream = fresh;
            const pref2 = pickTvPreferredStream(fresh);
            url = pref2?.proxyUrl || fresh.masterHlsProxyUrl || fresh.videoStreams?.[0]?.proxyUrl;
          }
        }
      }
      if (!url) throw new Error('Không tìm thấy luồng phát');
      els.qualityBadge.textContent = preferredStream
        ? preferredStream.quality
        : data.masterHlsProxyUrl
          ? 'Auto HD'
          : (data.videoStreams?.[0]?.quality || 'HD');
      if (resumeTvSec >= 5 && !data.isLive) {
        showToast(`Tiếp tục xem từ ${formatSec(resumeTvSec)}`, 2800);
      }
      applyTvSource(url, data.isLive ? 0 : resumeTvSec);
    } catch (err) {
      if (mySeq !== tvWatchSeq) return;
      els.playerLoading.classList.add('hidden');
      showToast(err.message || 'Lỗi phát video', 3200);
    }
  }

  function closeTvPlayer() {
    cancelTimelineScrub(false);
    flushTvProgress();
    releaseTvWakeLock();
    destroyHls();
    els.video.pause();
    els.video.removeAttribute('src');
    els.video.load();
    state.playerOpen = false;
    els.player.classList.add('hidden');
    els.upNextDrawer.classList.add('hidden');
    els.settingsModal.classList.add('hidden');
    if (state.lastFocusedBeforePlayer) focusElement(state.lastFocusedBeforePlayer);
  }

  function setPlayPauseBtnState(isPlaying) {
    if (!els.playPauseBtn) return;
    const iconSvg = isPlaying
      ? '<svg viewBox="0 0 24 24" width="22" height="22" fill="currentColor" stroke="none"><rect x="6.5" y="5" width="4" height="14" rx="1.2"/><rect x="13.5" y="5" width="4" height="14" rx="1.2"/></svg>'
      : '<svg viewBox="0 0 24 24" width="22" height="22" fill="currentColor" stroke="none"><polygon points="7.5,5 19.5,12 7.5,19"/></svg>';
    const label = isPlaying ? 'Tạm dừng' : 'Phát tiếp';
    els.playPauseBtn.innerHTML = `${iconSvg}<span>${label}</span>`;
  }

  function updatePlayerKidsMeta(item) {
    const kidsOn = Boolean(state.kids.enabled);
    if (els.playerHint) els.playerHint.classList.toggle('hidden', !kidsOn);
    if (els.upNextTitle) {
      els.upNextTitle.textContent = kidsOn
        ? 'Bài học & Video tiếp theo cho bé (Bấm OK để xem · Back để ẩn)'
        : 'Video tiếp theo (Bấm OK để phát · Back để ẩn)';
    }
    if (els.playerKidsBadge) {
      if (kidsOn) {
        const tag = item?.learningTag || (state.kids.pillar === 'english' ? `${state.kids.learningLanguageLabel || 'Tiếng Anh'}` : state.kids.stageLabel || 'Không gian Bé');
        const ageTxt = item?.ageBadge || state.kids.ageRangeLabel || `${state.kids.effectiveAge || 7} tuổi`;
        els.playerKidsBadge.dataset.pillar = item?.learningPillar || state.kids.pillar || 'explore';
        els.playerKidsBadge.textContent = `${tag} • ${ageTxt}`;
        els.playerKidsBadge.classList.remove('hidden');
      } else {
        els.playerKidsBadge.classList.add('hidden');
        els.playerKidsBadge.textContent = '';
      }
    }
    updateKidsTimerUi();
  }

  function buildUpNextCardHtml(v, i, kidsOn) {
    return `
      <button type="button" class="tv-card tv-focusable" data-up-idx="${i}">
        <div class="tv-thumb">
          <img src="${esc(resolveBestThumbUrl(v.thumbnail, v.id))}" alt="" loading="lazy" />
          ${kidsOn && v.learningTag ? `<span class="tv-card-learn-badge" data-pillar="${esc(v.learningPillar || '')}">${esc(v.learningTag)}</span>` : ''}
          ${v.duration ? `<span class="tv-dur">${esc(v.duration)}</span>` : ''}
        </div>
        <div class="tv-card-title">${esc(v.title)}</div>
        <div class="tv-card-meta">${esc(v.channel || 'N&N Media')}</div>
      </button>`;
  }

  function ensureUpNextMoreTile() {
    if (!els.upNextRow) return;
    let moreBtn = els.upNextRow.querySelector('.tv-upnext-more-card');
    if (!moreBtn) {
      moreBtn = document.createElement('button');
      moreBtn.type = 'button';
      moreBtn.className = 'tv-upnext-more-card tv-focusable';
      moreBtn.innerHTML = '<svg viewBox="0 0 24 24" width="24" height="24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M12 5v14M5 12h14"/></svg><span>Tải thêm</span>';
      moreBtn.addEventListener('click', () => loadMoreUpNext(true));
      els.upNextRow.appendChild(moreBtn);
    } else {
      els.upNextRow.appendChild(moreBtn);
    }
    const lbl = moreBtn.querySelector('span');
    if (lbl) lbl.textContent = state.relatedLoadingMore ? 'Đang tải...' : 'Tải thêm';
  }

  function bindUpNextCardBehavior(btn, idx) {
    btn.addEventListener('click', () => openTvPlayer(state.related[idx]));
    btn.addEventListener('focus', () => {
      if (state.related.length - idx <= 4) {
        loadMoreUpNext(false);
      }
    });
  }

  function renderUpNextRow() {
    const kidsOn = Boolean(state.kids.enabled);
    els.upNextRow.innerHTML = (state.related || [])
      .map((v, i) => buildUpNextCardHtml(v, i, kidsOn))
      .join('');
    els.upNextRow.querySelectorAll('[data-up-idx]').forEach((btn, i) => {
      bindUpNextCardBehavior(btn, i);
    });
    if ((state.related || []).length > 0) ensureUpNextMoreTile();
  }

  async function loadMoreUpNext(manual = false) {
    if (state.relatedLoadingMore || !state.playerOpen || !state.currentVideo?.id) return;
    if (state.kids.enabled && state.kids.restLocked) return;
    state.relatedLoadingMore = true;
    ensureUpNextMoreTile();
    const mySeq = tvWatchSeq;
    const kidsOn = Boolean(state.kids.enabled);
    const existingIds = new Set(
      [state.currentVideo.id, ...(state.related || []).map((x) => x?.id), ...tvBackStack.map((x) => x?.id)].filter(Boolean)
    );
    const excludeParam = [...existingIds].slice(-60).join(',');
    let fresh = [];

    try {
      const nextPage = (Number(state.relatedPage) || 0) + 1;
      state.relatedPage = nextPage;
      const shouldTryRelated = !kidsOn || nextPage <= 5;

      if (shouldTryRelated) {
        const rp = new URLSearchParams({ page: String(nextPage) });
        if (kidsOn) rp.set('kids_age', String(state.kids.effectiveAge || 7));
        if (excludeParam) rp.set('exclude', excludeParam);
        const r = await fetch(`/api/related/${encodeURIComponent(state.currentVideo.id)}?${rp.toString()}`, {
          headers: buildKidsAuthHeaders()
        });
        if (r.ok) {
          const d = await r.json();
          if (mySeq !== tvWatchSeq || !state.playerOpen) return;
          fresh = (d.items || []).filter((v) => v?.id && !existingIds.has(v.id) && (!kidsOn || isClientKidsItemSafe(v)));
        }
      }

      // Seamless infinite fallback in Kids Mode: cycle across all educational & foreign language pillars!
      if (kidsOn && fresh.length < 6) {
        const cycle = ['explore', 'english', 'science', 'creative', 'stories', 'cartoons'];
        const pickPillar = cycle[(Number(state.relatedKidsCycleIdx) || 0) % cycle.length];
        state.relatedKidsCycleIdx = (Number(state.relatedKidsCycleIdx) || 0) + 1;
        const kp = new URLSearchParams({
          pillar: pickPillar,
          age: String(state.kids.effectiveAge || 7),
          lang: state.kids.learningLanguage || 'en',
          refresh: '1',
          exclude: excludeParam
        });
        const kr = await fetch(`/api/kids/feed?${kp.toString()}`, {
          headers: buildKidsAuthHeaders()
        });
        if (kr.ok) {
          const kd = await kr.json();
          if (mySeq !== tvWatchSeq || !state.playerOpen) return;
          const extraSeen = new Set([...existingIds, ...fresh.map((x) => x.id)]);
          const kItems = (Array.isArray(kd.items) ? kd.items : []).filter(
            (v) => v?.id && !extraSeen.has(v.id) && isClientKidsItemSafe(v)
          );
          fresh = [...fresh, ...kItems];
        }
      }

      if (mySeq !== tvWatchSeq || !state.playerOpen) return;
      if (fresh.length > 0) {
        const startIdx = state.related.length;
        state.related = [...state.related, ...fresh];
        const frag = document.createElement('div');
        frag.innerHTML = fresh.map((v, off) => buildUpNextCardHtml(v, startIdx + off, kidsOn)).join('');
        const moreBtn = els.upNextRow.querySelector('.tv-upnext-more-card');
        let firstNew = null;
        Array.from(frag.children).forEach((btn, off) => {
          bindUpNextCardBehavior(btn, startIdx + off);
          if (moreBtn) els.upNextRow.insertBefore(btn, moreBtn);
          else els.upNextRow.appendChild(btn);
          if (!firstNew) firstNew = btn;
        });
        if (manual && firstNew) focusElement(firstNew);
      } else if (manual) {
        showToast('Đang làm mới thêm video gợi ý mới...');
      }
    } catch {
      if (manual) showToast('Chưa tải thêm được gợi ý — thử lại nhé.');
    } finally {
      state.relatedLoadingMore = false;
      ensureUpNextMoreTile();
    }
  }

  function openTvSettings() {
    const streams = state.currentStream?.videoStreams || [];
    const lockedMatch = state.prefs.manualQualityLock ? pickTvPreferredStream(state.currentStream) : null;
    const isAutoActive = !state.prefs.manualQualityLock || (state.prefs.quality || 'auto') === 'auto';
    els.qualityChips.innerHTML = [
      state.currentStream?.masterHlsProxyUrl
        ? `<button type="button" class="tv-chip tv-focusable ${isAutoActive ? 'active' : ''}" data-q="auto">Tự động (tối đa 1080p)</button>`
        : '',
      ...streams.map(
        (s) => `<button type="button" class="tv-chip tv-focusable ${!isAutoActive && lockedMatch?.quality === s.quality ? 'active' : ''}" data-q="${esc(s.quality)}">${esc(s.quality)}</button>`
      )
    ].join('');
    const speeds = state.kids.enabled ? [0.75, 1] : [0.5, 0.75, 1, 1.25, 1.5, 2];
    els.speedChips.innerHTML = speeds
      .map((sp) => {
        const lbl = state.kids.enabled && sp === 0.75 ? '0.75x (Nghe chậm)' : `${sp}x`;
        return `<button type="button" class="tv-chip tv-focusable ${Number(state.prefs.speed) === sp ? 'active' : ''}" data-sp="${sp}">${lbl}</button>`;
      })
      .join('');

    // Multi-language Original / AI-Dubbed Audio Track Selector (Zero Speed Penalty!)
    const hlsTracks = state.hls?.audioTracks || [];
    const apiTracks = state.currentStream?.audioTracks || [];
    const trackList = hlsTracks.length > 1
      ? hlsTracks.map((t, i) => ({ idx: i, id: apiTracks[i]?.id || String(i), label: t.name || apiTracks[i]?.label || t.lang || `Kênh ${i + 1}`, active: state.hls.audioTrack === i }))
      : apiTracks.length > 1
        ? apiTracks.map((t, i) => ({ idx: i, id: t.id, label: t.label, active: (state.activeAudioId ? state.activeAudioId === t.id : i === 0) }))
        : [];
    if (els.audioSection && els.audioChips) {
      if (trackList.length > 1) {
        els.audioSection.classList.remove('hidden');
        els.audioChips.innerHTML = trackList
          .map((t) => `<button type="button" class="tv-chip tv-focusable ${t.active ? 'active' : ''}" data-aidx="${t.idx}" data-aid="${esc(t.id || '')}">${esc(t.label)}</button>`)
          .join('');
        els.audioChips.querySelectorAll('[data-aidx]').forEach((b) => {
          b.addEventListener('click', () => {
            const aIdx = Number(b.dataset.aidx);
            const aId = b.dataset.aid;
            const lbl = b.textContent.trim();
            if (state.hls && state.hls.audioTracks?.length > aIdx) {
              state.hls.audioTrack = aIdx;
              state.activeAudioId = aId || String(aIdx);
            } else if (aId && state.currentStream?.masterHlsProxyUrl) {
              state.activeAudioId = aId;
              const sep = state.currentStream.masterHlsProxyUrl.includes('?') ? '&' : '?';
              applyTvSource(`${state.currentStream.masterHlsProxyUrl}${sep}audio=${encodeURIComponent(aId)}`, els.video.currentTime || 0);
            }
            closeTvSettings();
            showToast(`Âm thanh: ${lbl}`);
          });
        });
      } else {
        els.audioSection.classList.add('hidden');
        els.audioChips.innerHTML = '';
      }
    }

    if (els.ccChips) {
      const renderTvCcChips = (tracks) => {
        els.ccChips.innerHTML = [
          `<button type="button" class="tv-chip tv-focusable ${!state.ccEnabled ? 'active' : ''}" data-tv-cc="__off__">Tắt (Mặc định)</button>`,
          ...tracks.map(
            (tr) =>
              `<button type="button" class="tv-chip tv-focusable ${state.ccEnabled && state.ccTrackId === tr.id ? 'active' : ''}" data-tv-cc="${esc(tr.id)}">${esc(tr.label)}</button>`
          )
        ].join('');
        els.ccChips.querySelectorAll('[data-tv-cc]').forEach((b) => {
          b.addEventListener('click', async () => {
            const cid = b.dataset.tvCc || '__off__';
            closeTvSettings();
            if (cid === '__off__') disableTvCaptions(false);
            else if (state.currentVideo?.id) await loadAndActivateTvCaptions(state.currentVideo.id, cid, false);
          });
        });
      };
      renderTvCcChips(state.ccTracks || []);
      if (!state.ccTracks.length && state.currentVideo?.id) {
        fetchTvCaptionTracks(state.currentVideo.id).then((tracks) => {
          if (!els.settingsModal.classList.contains('hidden')) renderTvCcChips(tracks);
        });
      }
    }

    els.qualityChips.querySelectorAll('[data-q]').forEach((b) => {
      b.addEventListener('click', () => {
        const q = b.dataset.q;
        const curT = els.video.currentTime || 0;
        state.prefs.quality = q;
        state.prefs.manualQualityLock = q !== 'auto';
        syncTvPrefsToAccount();
        if (q === 'auto' && state.currentStream?.masterHlsProxyUrl) {
          els.qualityBadge.textContent = 'Auto HD';
          const mUrl = state.currentStream.masterHlsProxyUrl;
          const sep = mUrl.includes('?') ? '&' : '?';
          const targetUrl = state.activeAudioId
            ? `${mUrl}${sep}audio=${encodeURIComponent(state.activeAudioId)}`
            : mUrl;
          applyTvSource(targetUrl, curT);
        } else {
          const found = streams.find((x) => x.quality === q);
          if (found) {
            els.qualityBadge.textContent = found.quality;
            const fUrl = found.proxyUrl;
            const targetUrl =
              state.activeAudioId && fUrl.includes('/api/hls-master/')
                ? `${fUrl}${fUrl.includes('?') ? '&' : '?'}audio=${encodeURIComponent(state.activeAudioId)}`
                : fUrl;
            applyTvSource(targetUrl, curT);
          }
        }
        closeTvSettings();
        showToast(`Đã chuyển chất lượng: ${q === 'auto' ? 'Tự động' : q}`);
      });
    });

    els.speedChips.querySelectorAll('[data-sp]').forEach((b) => {
      b.addEventListener('click', () => {
        const sp = Number(b.dataset.sp) || 1;
        state.prefs.speed = sp;
        syncTvPrefsToAccount();
        els.video.playbackRate = sp;
        closeTvSettings();
        showToast(`Tốc độ phát: ${sp}x`);
      });
    });

    if (els.autoplayChips) {
      const autoOn = state.prefs.autoplay !== false;
      els.autoplayChips.innerHTML = [
        `<button type="button" class="tv-chip tv-focusable ${autoOn ? 'active' : ''}" data-ap="1">Bật (tự phát bài tiếp)</button>`,
        `<button type="button" class="tv-chip tv-focusable ${!autoOn ? 'active' : ''}" data-ap="0">Tắt</button>`
      ].join('');
      els.autoplayChips.querySelectorAll('[data-ap]').forEach((b) => {
        b.addEventListener('click', () => {
          state.prefs.autoplay = b.dataset.ap === '1';
          syncTvPrefsToAccount();
          closeTvSettings();
          showToast(state.prefs.autoplay ? 'Tự động phát tiếp theo: Bật' : 'Tự động phát tiếp theo: Tắt');
        });
      });
    }

    els.settingsModal.classList.remove('hidden');
    clearTimeout(osdTimer);
    const first = els.settingsModal.querySelector('.tv-focusable');
    if (first) focusElement(first);
  }

  function closeTvSettings() {
    els.settingsModal.classList.add('hidden');
    showOsd(true);
    focusElement(els.settingsBtn);
  }

  function togglePlayPause() {
    if (els.video.paused) els.video.play().catch(() => {});
    else els.video.pause();
    showOsd(true);
  }

  function seekBy(delta) {
    const dur = Number.isFinite(els.video.duration) ? els.video.duration : 0;
    const next = Math.max(0, dur > 0 ? Math.min(dur - 0.5, (els.video.currentTime || 0) + delta) : Math.max(0, (els.video.currentTime || 0) + delta));
    els.video.currentTime = next;
    showSeekHud(delta > 0 ? `+${delta} giây »` : `« ${Math.abs(delta)} giây`);
  }

  safeOn(els.video, 'playing', () => {
    els.playerLoading.classList.remove('initial-load');
    els.playerLoading.classList.add('hidden');
    if (tvDualAudioEl && tvDualAudioEl.getAttribute('src') && els.video.muted) {
      try {
        tvDualAudioEl.playbackRate = els.video.playbackRate || 1;
        if (Math.abs((tvDualAudioEl.currentTime || 0) - (els.video.currentTime || 0)) > 0.35) {
          tvDualAudioEl.currentTime = els.video.currentTime || 0;
        }
        tvDualAudioEl.play().catch(() => {});
      } catch {}
    }
    setPlayPauseBtnState(true);
    requestTvWakeLock();
    showOsd(true);
  });
  safeOn(els.video, 'pause', () => {
    if (tvDualAudioEl && !tvDualAudioEl.paused) {
      try { tvDualAudioEl.pause(); } catch {}
    }
    flushTvProgress();
    releaseTvWakeLock();
    setPlayPauseBtnState(false);
    showOsd(false);
  });
  safeOn(els.video, 'ratechange', () => {
    if (tvDualAudioEl && tvDualAudioEl.getAttribute('src')) {
      try { tvDualAudioEl.playbackRate = els.video.playbackRate || 1; } catch {}
    }
  });
  safeOn(els.video, 'seeked', () => {
    if (tvDualAudioEl && tvDualAudioEl.getAttribute('src')) {
      try { tvDualAudioEl.currentTime = els.video.currentTime || 0; } catch {}
    }
  });
  safeOn(els.video, 'waiting', () => {
    if (!els.playerLoading.classList.contains('initial-load')) {
      els.playerLoading.classList.remove('hidden');
    }
  });
  safeOn(els.video, 'timeupdate', () => {
    const cur = els.video.currentTime || 0;
    const dur = getActiveVideoDuration();
    if (els.timeDur) els.timeDur.textContent = formatSec(dur);
    if (dur > 0 && els.video.buffered.length > 0 && els.progBuf) {
      els.progBuf.style.width = `${Math.min(100, (els.video.buffered.end(els.video.buffered.length - 1) / dur) * 100)}%`;
    }
    if (!scrubActive) {
      renderTimelineAt(cur, dur);
    }
    if (state.ccEnabled) updateTvCaptionCue(cur);
    if (state.kids.enabled && cur >= 18 && state.currentVideo?.id && tvKidsSignalSentId !== state.currentVideo.id) {
      tvKidsSignalSentId = state.currentVideo.id;
      recordKidsLearningSignal(state.currentVideo, cur);
    }
  });
  safeOn(els.video, 'ended', async () => {
    flushTvProgress();
    if (!state.prefs.autoplay) return;
    if (state.kids.enabled && state.kids.restLocked) {
      showKidsRestOverlay();
      return;
    }
    const backIds = new Set(tvBackStack.slice(-16).map((x) => x.id));
    if (state.currentVideo?.id) backIds.add(state.currentVideo.id);
    let pool = (state.related || []).filter((v) => v?.id && (!state.kids.enabled || isClientKidsItemSafe(v)));
    const endedSeq = tvWatchSeq;
    let nextItem = pool.find((v) => !backIds.has(v.id));
    if (!nextItem) {
      await loadMoreUpNext(false);
      if (endedSeq !== tvWatchSeq || !state.playerOpen) return;
      pool = (state.related || []).filter((v) => v?.id && (!state.kids.enabled || isClientKidsItemSafe(v)));
      nextItem = pool.find((v) => !backIds.has(v.id)) || pool[0];
    } else if (pool.filter((v) => !backIds.has(v.id)).length <= 3) {
      loadMoreUpNext(false);
    }
    if (nextItem) openTvPlayer(nextItem);
  });

  function playTvPrevVideo() {
    if (tvBackStack.length > 0) {
      const prev = tvBackStack.pop();
      if (prev?.id) {
        openTvPlayer(prev, null, { fromBackStack: true });
        return;
      }
    }
    if (state.history.length > 1) {
      openTvPlayer(state.history[1], null, { fromBackStack: true });
    } else {
      showToast('Chưa có lịch sử bài trước');
    }
  }

  // ============================================================
  // TV 10-Foot Closed Captions / Subtitles (Default OFF)
  // ============================================================
  function parseTvWebVtt(vttText) {
    const lines = String(vttText || '').replace(/\r\n/g, '\n').replace(/\r/g, '\n').split('\n');
    const cues = [];
    const timeRe = /(?:(\d{1,2}):)?(\d{1,2}):(\d{2})[.,](\d{3})\s*-->\s*(?:(\d{1,2}):)?(\d{1,2}):(\d{2})[.,](\d{3})/;
    const toSec = (h, m, s, ms) => (Number(h) || 0) * 3600 + (Number(m) || 0) * 60 + (Number(s) || 0) + (Number(ms) || 0) / 1000;
    let i = 0;
    while (i < lines.length) {
      const m = lines[i].match(timeRe);
      if (!m) { i += 1; continue; }
      const start = toSec(m[1], m[2], m[3], m[4]);
      const end = toSec(m[5], m[6], m[7], m[8]);
      i += 1;
      const textLines = [];
      while (i < lines.length && lines[i].trim() !== '' && !timeRe.test(lines[i])) {
        const clean = String(lines[i] || '')
          .replace(/<[^>]+>/g, '')
          .replace(/&nbsp;/gi, ' ')
          .replace(/&amp;/gi, '&')
          .replace(/&lt;/gi, '<')
          .replace(/&gt;/gi, '>')
          .replace(/&quot;/gi, '"')
          .replace(/&#39;|&apos;/gi, "'")
          .trim();
        if (clean && textLines[textLines.length - 1] !== clean) textLines.push(clean);
        i += 1;
      }
      if (textLines.length && end > start + 0.04) {
        cues.push({ start, end, text: textLines.join('\n') });
      }
    }
    return cues;
  }

  function syncTvCcBtn() {
    if (!els.ccBtn) return;
    els.ccBtn.classList.toggle('active', Boolean(state.ccEnabled));
    const tr = state.ccTracks.find((t) => t.id === state.ccTrackId);
    const txt = state.ccEnabled ? `Phụ đề: ${(tr?.lang || 'Bật').toUpperCase()}` : 'Phụ đề: Tắt';
    if (els.ccLabel) els.ccLabel.textContent = txt;
    else els.ccBtn.textContent = txt;
  }

  function resetTvCaptionsForNewVideo() {
    state.ccTracks = [];
    state.ccCues = [];
    state.ccLoadedKey = '';
    state.ccLastText = '';
    if (els.captionText) els.captionText.textContent = '';
    if (els.captionsLayer) els.captionsLayer.classList.add('hidden');
    syncTvCcBtn();
  }

  function updateTvCaptionCue(curSec) {
    if (!state.ccEnabled || !state.ccCues.length || !els.captionsLayer || !els.captionText) return;
    const t = Number(curSec) || 0;
    let activeText = '';
    for (let i = 0; i < state.ccCues.length; i++) {
      const c = state.ccCues[i];
      if (c.start > t + 0.05) break;
      if (t >= c.start && t <= c.end) activeText = c.text;
    }
    if (activeText !== state.ccLastText) {
      state.ccLastText = activeText;
      if (activeText) {
        els.captionText.textContent = activeText;
        els.captionsLayer.classList.remove('hidden');
      } else {
        els.captionText.textContent = '';
        els.captionsLayer.classList.add('hidden');
      }
    }
  }

  async function fetchTvCaptionTracks(videoId) {
    if (!videoId) return [];
    if (state.currentVideo?.id === videoId && state.ccTracks.length) return state.ccTracks;
    try {
      const r = await fetch(`/api/captions/${encodeURIComponent(videoId)}`);
      const d = r.ok ? await r.json() : { tracks: [] };
      const tracks = Array.isArray(d?.tracks) ? d.tracks : [];
      if (state.currentVideo?.id === videoId) {
        state.ccTracks = tracks;
        if (state.ccEnabled && tracks.length && !state.ccLoadedKey.startsWith(`${videoId}:`)) {
          loadAndActivateTvCaptions(videoId, state.ccTrackId, true);
        }
        syncTvCcBtn();
      }
      return tracks;
    } catch {
      return [];
    }
  }

  async function loadAndActivateTvCaptions(videoId, wantId = '', silent = false) {
    if (!videoId) return false;
    const tracks = state.ccTracks.length ? state.ccTracks : await fetchTvCaptionTracks(videoId);
    if (!tracks.length) {
      state.ccEnabled = false;
      syncTvCcBtn();
      if (!silent) showToast('Video này không có phụ đề');
      return false;
    }
    const chosen =
      (wantId && tracks.find((t) => t.id === wantId)) ||
      tracks.find((t) => t.lang === 'vi' && !t.isAuto && !t.isAutoTranslated) ||
      tracks.find((t) => t.lang === 'vi' && !t.isAutoTranslated) ||
      tracks.find((t) => t.id === 'auto-vi' || t.lang === 'vi') ||
      tracks[0];
    if (!chosen) return false;
    const key = `${videoId}:${chosen.id}`;
    try {
      if (state.ccLoadedKey !== key || !state.ccCues.length) {
        const res = await fetch(`/api/captions/${encodeURIComponent(videoId)}?fmt=vtt&lang=${encodeURIComponent(chosen.id)}`);
        const vtt = await res.text();
        if (state.currentVideo?.id !== videoId) return false;
        state.ccCues = parseTvWebVtt(vtt);
        state.ccLoadedKey = key;
      }
      state.ccEnabled = true;
      state.ccTrackId = chosen.id;
      state.ccLastText = '';
      syncTvCcBtn();
      updateTvCaptionCue(els.video.currentTime || 0);
      if (!silent) showToast(`Phụ đề: ${chosen.label}`);
      return true;
    } catch {
      if (!silent) showToast('Không thể tải phụ đề');
      return false;
    }
  }

  function disableTvCaptions(silent = false) {
    state.ccEnabled = false;
    state.ccLastText = '';
    if (els.captionText) els.captionText.textContent = '';
    if (els.captionsLayer) els.captionsLayer.classList.add('hidden');
    syncTvCcBtn();
    if (!silent) showToast('Phụ đề: Đã tắt');
  }

  async function toggleTvCaptions() {
    if (!state.currentVideo?.id) return;
    if (state.ccEnabled) disableTvCaptions(false);
    else await loadAndActivateTvCaptions(state.currentVideo.id, state.ccTrackId, false);
    showOsd(true);
  }

  els.backBtn.onclick = closeTvPlayer;
  els.prevBtn.onclick = playTvPrevVideo;
  els.playPauseBtn.onclick = togglePlayPause;
  safeOn(els.progBar, 'click', (e) => {
    cancelTimelineScrub(false);
    const dur = getActiveVideoDuration();
    if (dur <= 0 || !els.progBar) return;
    const rect = els.progBar.getBoundingClientRect();
    const ratio = Math.max(0, Math.min(1, (e.clientX - rect.left) / Math.max(1, rect.width)));
    els.video.currentTime = ratio * dur;
    renderTimelineAt(ratio * dur, dur);
    showOsd(true);
  });
  safeOn(els.progBar, 'blur', () => {
    if (scrubActive) cancelTimelineScrub(true);
  });
  els.nextBtn.onclick = () => { if (state.related.length > 0) openTvPlayer(state.related[0]); };
  if (els.ccBtn) els.ccBtn.onclick = toggleTvCaptions;
  els.settingsBtn.onclick = openTvSettings;
  els.settingsClose.onclick = closeTvSettings;
  els.upNextBtn.onclick = () => {
    const first = els.upNextRow.querySelector('.tv-focusable');
    if (!first) {
      showToast('Đang tải video tiếp theo...');
      return;
    }
    els.upNextDrawer.classList.remove('hidden');
    hideOsd();
    focusElement(first);
  };

  function openSearchTab(focusInput = true) {
    document.querySelectorAll('[data-tv-tab]').forEach((b) => b.classList.toggle('active', b.dataset.tvTab === 'search'));
    state.tab = 'search';
    els.kidsHero?.classList.add('hidden');
    els.kidsChips?.classList.add('hidden');
    els.kidsLangBar?.classList.add('hidden');
    els.kidsLoadMoreWrap?.classList.add('hidden');
    els.chips.classList.add('hidden');
    els.musicChips?.classList.add('hidden');
    els.accountPanel.classList.add('hidden');
    els.searchPanel.classList.remove('hidden');
    els.sectionTitle.textContent = state.kids.enabled ? 'Tìm kiếm an toàn cho Bé' : 'Tìm kiếm trên N&N TV';
    renderQuickQueries();
    if (focusInput) focusElement(els.searchInput);
  }

  // ============================================================
  // TV Remote Voice Search (Native Android TV Mic + Web Speech API)
  // ============================================================
  let tvSpeechRec = null;
  let tvVoiceFinalText = '';
  let tvVoiceActive = false;

  function stopTvVoiceSearch(runNow = false) {
    tvVoiceActive = false;
    if (tvSpeechRec) {
      try { tvSpeechRec.onend = null; tvSpeechRec.stop(); } catch {}
      tvSpeechRec = null;
    }
    els.voiceOverlay.classList.add('hidden');
    const q = tvVoiceFinalText.trim();
    tvVoiceFinalText = '';
    if (runNow && q) {
      if (state.playerOpen) closeTvPlayer();
      openSearchTab(false);
      runTvSearch(q);
    } else if (!state.playerOpen) {
      focusElement(els.voiceSearchBtn && !els.searchPanel.classList.contains('hidden') ? els.voiceSearchBtn : els.railVoiceBtn);
    }
  }

  function startWebSpeechVoice() {
    const SR = window.SpeechRecognition || window.webkitSpeechRecognition;
    if (!SR) {
      if (state.playerOpen) closeTvPlayer();
      openSearchTab(true);
      showToast('Trình duyệt TV này chưa hỗ trợ Micro Web — hãy cài NN-TV.apk để dùng Micro trên Remote TV!', 4500);
      return;
    }
    tvVoiceFinalText = '';
    tvVoiceActive = true;
    els.voiceStatus.textContent = 'Đang lắng nghe giọng nói Tiếng Việt...';
    els.voiceTranscript.textContent = 'Hãy nói vào Micro trên Remote TV';
    els.voiceOverlay.classList.remove('hidden');
    focusElement(els.voiceDoneBtn);

    try {
      const rec = new SR();
      tvSpeechRec = rec;
      rec.lang = 'vi-VN';
      rec.continuous = false;
      rec.interimResults = true;
      rec.maxAlternatives = 1;

      rec.onresult = (e) => {
        let interim = '';
        let fin = '';
        for (let i = e.resultIndex; i < e.results.length; i++) {
          const txt = e.results[i][0]?.transcript || '';
          if (e.results[i].isFinal) fin += txt;
          else interim += txt;
        }
        const combined = (fin || interim).trim();
        if (combined) {
          tvVoiceFinalText = combined;
          els.voiceTranscript.textContent = `"${combined}"`;
        }
        if (fin.trim()) {
          setTimeout(() => {
            if (tvVoiceActive) stopTvVoiceSearch(true);
          }, 280);
        }
      };

      rec.onerror = (e) => {
        const code = e?.error || '';
        if (code === 'not-allowed' || code === 'service-not-allowed') {
          showToast('Vui lòng cấp quyền Micro cho trình duyệt TV', 3500);
        } else if (code === 'no-speech') {
          showToast('Không nghe thấy giọng nói, hãy thử nói lại gần Remote TV', 3000);
        }
        stopTvVoiceSearch(false);
      };

      rec.onend = () => {
        if (tvVoiceActive) stopTvVoiceSearch(Boolean(tvVoiceFinalText.trim()));
      };

      rec.start();
    } catch {
      stopTvVoiceSearch(false);
      showToast('Không thể khởi động Micro trên thiết bị này', 3200);
    }
  }

  function startTvVoiceSearch() {
    if (state.playerOpen && !els.video.paused) {
      els.video.pause();
    }
    // Prefer Native Android TV Bluetooth Remote Microphone when inside NN-TV.apk!
    if (window.NNTVBridge && typeof window.NNTVBridge.startVoiceSearch === 'function') {
      try {
        showToast('Đang mở Micro trên Remote TV...', 1800);
        window.NNTVBridge.startVoiceSearch();
        return;
      } catch {}
    }
    startWebSpeechVoice();
  }

  // Callback invoked by Native Android TV APK (`TvMainActivity.java`) after RecognizerIntent finishes!
  window.nnTvOnVoiceResult = (spokenText) => {
    const q = String(spokenText || '').trim();
    if (!q) return;
    if (els.shell.classList.contains('tv-locked')) {
      pendingExternalAction = { query: q };
      return;
    }
    if (state.kids.enabled && state.kids.restLocked) {
      showKidsRestOverlay();
      return;
    }
    if (state.playerOpen) closeTvPlayer();
    openSearchTab(false);
    showToast(`Đang tìm: "${q}"`, 2500);
    runTvSearch(q);
  };
  window.nnTvOnExternalPlay = (videoId, titleText) => {
    const vid = String(videoId || '').trim();
    const q = String(titleText || '').trim();
    if (!/^[a-zA-Z0-9_-]{11}$/.test(vid)) {
      if (q) window.nnTvOnVoiceResult(q);
      return;
    }
    if (els.shell.classList.contains('tv-locked')) {
      pendingExternalAction = { videoId: vid, title: q };
      return;
    }
    if (state.kids.enabled && state.kids.restLocked) {
      showKidsRestOverlay();
      return;
    }
    if (state.playerOpen) closeTvPlayer();
    openTvPlayer({ id: vid, title: q || 'Đang tải video...' });
  };
  window.nnTvOnVoiceFallback = () => startWebSpeechVoice();

  if (els.railVoiceBtn) safeOn(els.railVoiceBtn, 'click', startTvVoiceSearch);
  if (els.voiceSearchBtn) safeOn(els.voiceSearchBtn, 'click', startTvVoiceSearch);
  if (els.voiceDoneBtn) safeOn(els.voiceDoneBtn, 'click', () => stopTvVoiceSearch(true));
  if (els.voiceCancelBtn) safeOn(els.voiceCancelBtn, 'click', () => stopTvVoiceSearch(false));

  // ============================================================
  // Android TV Age-Restricted Kids Smart Learning & Parental Hub
  // ============================================================
  const CLIENT_KIDS_BLOCK_RE = /\b(18\+|nsfw|sex|porn|hentai|jav|ecchi|bikini|gợi cảm|nóng bỏng|ngoại tình|đánh ghen|kinh dị|ma quỷ|truyện ma|ám ảnh|quỷ ám|máu me|giết người|tử hình|xác sống|zombie|jumpscare|huggy wuggy|poppy playtime|mommy long legs|siren head|scp|backrooms|momo|elsagate|cờ bạc|tài xỉu|nổ hũ|cá độ|xóc đĩa|lô đề|casino|bet88|kubet|nhậu nhẹt|thuốc lá|vape|giang hồ|đâm chém)\b/i;

  function isClientKidsItemSafe(v) {
    const txt = `${v?.title || ''} ${v?.channel || ''}`.toLowerCase();
    if (CLIENT_KIDS_BLOCK_RE.test(txt)) return false;
    if ((Number(state.kids.effectiveAge) || 7) <= 10 && /\b(skibidi|brainrot|gta|squid game)\b/i.test(txt)) {
      return false;
    }
    return true;
  }

  function getTodayKeyVn() {
    const d = new Date();
    return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
  }

  function buildKidsAuthHeaders(extra = {}) {
    let savedPass = '';
    try { savedPass = localStorage.getItem(STORAGE.accessPass) || ''; } catch {}
    return savedPass ? { 'x-access-pass': savedPass, ...extra } : { ...extra };
  }

  function describeStageForAge(ageNum) {
    const a = Math.max(2, Math.min(15, Number(ageNum) || 7));
    if (a <= 4) {
      return {
        stageId: 'preschool',
        stageLabel: 'Mầm non • Khởi đầu Dịu êm',
        ageRangeLabel: '2–4 tuổi',
        preview: 'Nhận biết con vật, màu sắc, chữ cái, nhạc thiếu nhi êm dịu và thói quen tốt. Tự động chặn video quá 25 phút, Shorts, Live và tiết tấu gấp.'
      };
    }
    if (a <= 8) {
      return {
        stageId: 'explorer',
        stageLabel: 'Khám phá & Tư duy Sáng tạo',
        ageRangeLabel: '5–8 tuổi',
        preview: '10 vạn câu hỏi vì sao, thế giới khủng long & đại dương, Tiếng Anh qua truyện song ngữ, tập vẽ & cổ tích nhân văn. Chặn kinh dị, Skibidi, Elsagate, bạo lực.'
      };
    }
    if (a <= 12) {
      return {
        stageId: 'stem',
        stageLabel: 'Khoa học STEM & Khám phá Thế giới',
        ageRangeLabel: '9–12 tuổi',
        preview: 'Thiên văn vũ trụ, thí nghiệm STEM tại nhà, Lịch sử Việt Nam hào hùng, lập trình Scratch & Tiếng Anh giao tiếp. Chặn 18+, cờ bạc, drama độc hại.'
      };
    }
    return {
      stageId: 'scholar',
      stageLabel: 'Học giả Trẻ • Kiến thức & Kỹ năng',
      ageRangeLabel: '13–15 tuổi',
      preview: 'Vật lý vũ trụ, AI & Robot, Tiếng Anh TED-Ed, phương pháp học tập siêu tốc, tóm tắt sách & kỹ năng thuyết trình. Giữ lá chắn chống 18+, cá độ, bạo lực cực đoan.'
    };
  }

  function getDefaultAvailableLanguages() {
    return [
      { id: 'en', label: 'Tiếng Anh', desc: 'Mặc định • Lộ trình 6 bậc theo tuổi (Pre-A0 → B1–B2)' },
      { id: 'en_bi', label: 'Song ngữ Anh–Việt', desc: 'Giải thích dễ hiểu song ngữ cho bé tự tin' },
      { id: 'zh', label: 'Tiếng Trung', desc: 'Làm quen Pinyin, bài hát & giao tiếp cơ bản' },
      { id: 'ja', label: 'Tiếng Nhật', desc: 'Hiragana, hoạt hình & hội thoại nhẹ nhàng' },
      { id: 'ko', label: 'Tiếng Hàn', desc: 'Hangul, từ vựng & giao tiếp tự nhiên' }
    ];
  }

  function describeLanguageLevelForAge(lang, ageNum) {
    const a = Math.max(2, Math.min(15, Number(ageNum) || 7));
    const l = String(lang || 'en').toLowerCase();
    if (l === 'en_bi') {
      if (a <= 4) return { code: 'Song ngữ 2–4', label: 'Song ngữ • Làm quen từ đơn', summaryVi: 'Màu sắc, con vật, số đếm và câu hát Anh–Việt dịu êm.' };
      if (a <= 8) return { code: 'Song ngữ A0–A1', label: 'Song ngữ • Truyện & Giao tiếp', summaryVi: 'Truyện cổ tích, hội thoại hàng ngày & từ vựng có giải thích Tiếng Việt.' };
      if (a <= 12) return { code: 'Song ngữ A1–A2', label: 'Song ngữ • Phản xạ & Khoa học', summaryVi: 'Luyện nghe phụ đề Anh–Việt qua khoa học vui, lịch sử & ngữ pháp dễ nhớ.' };
      return { code: 'Song ngữ B1–B2', label: 'Song ngữ • Nghe sâu & Học thuật', summaryVi: 'Nghe hiểu TED-Ed, công nghệ & phương pháp tự học Anh–Việt.' };
    }
    if (l === 'zh') {
      if (a <= 4) return { code: 'Trung 2–4', label: 'Tiếng Trung • Mầm non vui nhộn', summaryVi: 'Nhạc thiếu nhi, màu sắc, con vật & số đếm Tiếng Trung dịu êm.' };
      if (a <= 8) return { code: 'Pinyin / HSK 1', label: 'Tiếng Trung • Pinyin & Từ vựng', summaryVi: 'Học phát âm Pinyin, nét chữ cơ bản & hội thoại chào hỏi ngắn.' };
      if (a <= 12) return { code: 'HSK 1–2', label: 'Tiếng Trung • Giao tiếp & Truyện', summaryVi: 'Câu chuyện hoạt hình, nghe nói phản xạ & từ vựng trường học.' };
      return { code: 'HSK 2–3', label: 'Tiếng Trung • Hội thoại thực tế', summaryVi: 'Luyện nghe giao tiếp, văn hóa & nền tảng HSK cho thiếu niên.' };
    }
    if (l === 'ja') {
      if (a <= 4) return { code: 'Nhật 2–4', label: 'Tiếng Nhật • Bài hát & Làm quen', summaryVi: 'Nhạc thiếu nhi Nhật, con vật, màu sắc & nhịp điệu đáng yêu.' };
      if (a <= 8) return { code: 'Hiragana', label: 'Tiếng Nhật • Hiragana & Từ vựng', summaryVi: 'Bảng chữ Hiragana qua bài hát, chào hỏi & truyện tranh nhẹ nhàng.' };
      if (a <= 12) return { code: 'JLPT N5', label: 'Tiếng Nhật • Hội thoại & Hoạt hình', summaryVi: 'Luyện nghe câu chuyện thiếu nhi, từ vựng đời sống & văn hóa Nhật.' };
      return { code: 'JLPT N5–N4', label: 'Tiếng Nhật • Giao tiếp tự tin', summaryVi: 'Luyện nghe hội thoại tự nhiên, Katakana/Kanji nền tảng.' };
    }
    if (l === 'ko') {
      if (a <= 4) return { code: 'Hàn 2–4', label: 'Tiếng Hàn • Bài hát & Làm quen', summaryVi: 'Bài hát thiếu nhi Hàn, màu sắc, con vật & số đếm vui nhộn.' };
      if (a <= 8) return { code: 'Hangul', label: 'Tiếng Hàn • Hangul & Từ vựng', summaryVi: 'Làm quen bảng chữ Hangul, chào hỏi & từ vựng gia đình đơn giản.' };
      if (a <= 12) return { code: 'TOPIK I', label: 'Tiếng Hàn • Giao tiếp & Truyện', summaryVi: 'Hội thoại thiếu nhi, truyện hoạt hình dễ nghe & văn hóa Hàn Quốc.' };
      return { code: 'TOPIK I–II', label: 'Tiếng Hàn • Phản xạ thực tế', summaryVi: 'Luyện nghe nói tự nhiên, phát âm chuẩn & nền tảng TOPIK.' };
    }
    if (a <= 4) return { code: 'Pre-A0', label: 'Tiếng Anh • Làm quen tai nghe', summaryVi: 'Bài hát ABC, màu sắc, con vật, đếm số 1–10 & truyện ngủ nhịp chậm.' };
    if (a <= 6) return { code: 'Starter A0', label: 'Tiếng Anh • Phonics & Từ vựng', summaryVi: 'Đánh vần Phonics, từ vựng hàng ngày, câu chuyện ngắn & bài hát vui.' };
    if (a <= 8) return { code: 'Starters', label: 'Tiếng Anh • Giao tiếp mỗi ngày', summaryVi: 'Hội thoại ngắn Cambridge Starters/Movers, truyện song ngữ & phát âm chuẩn.' };
    if (a <= 10) return { code: 'Movers', label: 'Tiếng Anh • Đọc hiểu & Phản xạ', summaryVi: 'Phản xạ giao tiếp, đọc hiểu qua truyện, ngữ pháp vui & khoa học đơn giản.' };
    if (a <= 12) return { code: 'Flyers / A2', label: 'Tiếng Anh • Tự tin nghe nói', summaryVi: 'Luyện nghe A2–B1, nối âm phát âm chuẩn, khoa học & hội thoại thực tế.' };
    return { code: 'B1–B2', label: 'Tiếng Anh • Học thuật & IELTS', summaryVi: 'Nghe học thuật TED-Ed, IELTS nền tảng, phát âm bản xứ & công nghệ.' };
  }

  function updateKidsLanguageChipLabel() {
    if (!els.kidsLangChipLabel) return;
    const lbl = state.kids.learningLanguageLabel || 'Tiếng Anh';
    els.kidsLangChipLabel.textContent = `Ngoại ngữ • ${lbl}`;
  }

  function renderKidsLanguageBar() {
    if (!els.kidsLangBar) return;
    if (state.tab !== 'kids' || state.kids.pillar !== 'english') {
      els.kidsLangBar.classList.add('hidden');
      return;
    }
    const lvl = state.kids.languageLevel || describeLanguageLevelForAge(state.kids.learningLanguage, state.kids.effectiveAge);
    if (els.kidsLangLevelText) {
      els.kidsLangLevelText.textContent = `${lvl.code} • ${lvl.label}`;
    }
    const focuses = Array.isArray(state.kids.languageFocuses) && state.kids.languageFocuses.length
      ? state.kids.languageFocuses
      : [{ id: 'all', label: 'Tất cả theo tuổi' }];
    if (els.kidsLangFocusRow) {
      els.kidsLangFocusRow.innerHTML = focuses
        .map(
          (f) =>
            `<button type="button" class="tv-kids-lang-focus-pill tv-focusable ${(state.kids.langFocus || 'all') === f.id ? 'active' : ''}" data-klfocus="${esc(f.id)}">${esc(f.label)}</button>`
        )
        .join('');
      els.kidsLangFocusRow.querySelectorAll('[data-klfocus]').forEach((btn) => {
        btn.addEventListener('click', () => {
          state.kids.langFocus = btn.dataset.klfocus || 'all';
          saveLocalKidsState();
          loadTvKidsFeed('english', false, state.kids.langFocus);
        });
      });
    }
    els.kidsLangBar.classList.remove('hidden');
  }

  function saveLocalKidsState() {
    const today = getTodayKeyVn();
    if (state.kids.dayKey !== today) {
      state.kids.dayKey = today;
      state.kids.watchedTodaySec = 0;
      state.kids.extraBonusMin = 0;
    }
    writeStore(STORAGE.kidsLocal, {
      enabled: Boolean(state.kids.enabled),
      ageSource: state.kids.ageSource || 'ai_auto',
      selectedAge: Number(state.kids.selectedAge) || 7,
      effectiveAge: Number(state.kids.effectiveAge) || 7,
      childName: state.kids.childName || 'Bé Yêu',
      learningLanguage: state.kids.learningLanguage || 'en',
      langFocus: state.kids.langFocus || 'all',
      dailyLimitMin: Number(state.kids.dailyLimitMin) || 0,
      localPin: state.kids.localPin || '',
      pillar: state.kids.pillar || 'explore',
      dayKey: state.kids.dayKey,
      watchedTodaySec: Math.floor(Number(state.kids.watchedTodaySec) || 0),
      extraBonusMin: Number(state.kids.extraBonusMin) || 0
    });
  }

  function ingestServerKidsProfile(prof) {
    if (!prof || typeof prof !== 'object') return;
    state.kids.enabled = Boolean(prof.enabled);
    state.kids.ageSource = prof.ageSource || state.kids.ageSource || 'ai_auto';
    state.kids.selectedAge = Number(prof.selectedAge) || state.kids.selectedAge || 7;
    state.kids.effectiveAge = Number(prof.effectiveAge) || state.kids.selectedAge || 7;
    state.kids.googleBirthYear = prof.googleBirthYear || null;
    state.kids.aiInferredAge = prof.aiInferredAge || null;
    state.kids.stageId = prof.stageId || describeStageForAge(state.kids.effectiveAge).stageId;
    state.kids.stageLabel = prof.stageLabel || describeStageForAge(state.kids.effectiveAge).stageLabel;
    state.kids.ageRangeLabel = prof.ageRangeLabel || describeStageForAge(state.kids.effectiveAge).ageRangeLabel;
    state.kids.ageReasonVi = prof.ageReasonVi || 'AI tự cân chỉnh nội dung đa dạng, bổ ích và bảo vệ mắt theo độ tuổi.';
    state.kids.childName = prof.childName || 'Bé Yêu';
    if (prof.learningLanguage) state.kids.learningLanguage = prof.learningLanguage;
    if (prof.learningLanguageLabel) state.kids.learningLanguageLabel = prof.learningLanguageLabel;
    if (prof.languageLevel && typeof prof.languageLevel === 'object') state.kids.languageLevel = prof.languageLevel;
    if (Array.isArray(prof.languageFocuses)) state.kids.languageFocuses = prof.languageFocuses;
    if (Array.isArray(prof.availableLanguages)) state.kids.availableLanguages = prof.availableLanguages;
    if (typeof prof.dailyLimitMin === 'number') state.kids.dailyLimitMin = prof.dailyLimitMin;
    if (typeof prof.hasPin === 'boolean') state.kids.hasPin = prof.hasPin;
    state.kids.curiosityPrompts = Array.isArray(prof.curiosityPrompts) ? prof.curiosityPrompts : [];
    updateKidsLanguageChipLabel();
    applyKidsModeShellUI(state.kids.enabled);
    saveLocalKidsState();
  }

  async function initKidsProfileState() {
    const today = getTodayKeyVn();
    const local = readStore(STORAGE.kidsLocal, null);
    if (local && typeof local === 'object') {
      state.kids.pillar = local.pillar || 'explore';
      state.kids.langFocus = local.langFocus || 'all';
      if (local.learningLanguage) state.kids.learningLanguage = local.learningLanguage;
      state.kids.localPin = local.localPin || '';
      if (local.dayKey === today) {
        state.kids.dayKey = today;
        state.kids.watchedTodaySec = Math.max(0, Number(local.watchedTodaySec) || 0);
        state.kids.extraBonusMin = Math.max(0, Number(local.extraBonusMin) || 0);
      } else {
        state.kids.dayKey = today;
        state.kids.watchedTodaySec = 0;
        state.kids.extraBonusMin = 0;
      }
      if (!state.user) {
        state.kids.enabled = Boolean(local.enabled);
        state.kids.ageSource = local.ageSource || 'ai_auto';
        state.kids.selectedAge = Number(local.selectedAge) || 7;
        state.kids.effectiveAge = Number(local.effectiveAge) || state.kids.selectedAge;
        state.kids.dailyLimitMin = Number(local.dailyLimitMin) || 0;
        state.kids.hasPin = Boolean(local.localPin && local.localPin.length === 4);
      }
    } else {
      state.kids.dayKey = today;
    }

    try {
      const r = await fetch('/api/kids/profile', {
        headers: buildKidsAuthHeaders(),
        cache: 'no-store'
      });
      if (r.ok) {
        const d = await r.json();
        if (d?.profile) ingestServerKidsProfile(d.profile);
      }
    } catch {}

    applyKidsModeShellUI(state.kids.enabled);
    checkKidsScreenTimeCap();
  }

  function applyKidsModeShellUI(enabled) {
    const on = Boolean(enabled);
    document.body.classList.toggle('tv-kids-mode', on);
    document.querySelectorAll('[data-adult-only="1"]').forEach((el) => {
      el.classList.toggle('hidden', on);
    });
    if (els.kidsParentRailBtn) els.kidsParentRailBtn.classList.toggle('hidden', !on);
    if (els.kidsNavLabel) els.kidsNavLabel.textContent = on ? 'Góc Học Hỏi' : 'Chế độ Bé';
    if (els.searchNavLabel) els.searchNavLabel.textContent = on ? 'Tìm kiếm an toàn' : 'Tìm kiếm';
    if (els.libraryNavLabel) els.libraryNavLabel.textContent = on ? 'Đã xem của bé' : 'Thư viện';
    const brandTxt = document.querySelector('.tv-rail-brand-text');
    if (brandTxt) brandTxt.innerHTML = on ? 'N&amp;N <b>BÉ YÊU</b>' : 'N&amp;N <b>TV</b>';
    if (on) {
      document.querySelectorAll('[data-tv-tab]').forEach((b) => {
        if (b.dataset.adultOnly === '1') b.classList.remove('active');
      });
    } else if (els.kidsRestOverlay) {
      state.kids.restLocked = false;
      els.kidsRestOverlay.classList.add('hidden');
    }
    updateKidsTimerUi();
  }

  function getEffectiveKidsLimitMin() {
    const base = Number(state.kids.dailyLimitMin) || 0;
    if (base <= 0) return 0;
    return base + (Number(state.kids.extraBonusMin) || 0);
  }

  function updateKidsTimerUi() {
    const capMin = getEffectiveKidsLimitMin();
    if (!state.kids.enabled || capMin <= 0) {
      if (els.kidsTimerBadge) {
        els.kidsTimerBadge.classList.add('hidden');
        els.kidsTimerBadge.textContent = '';
      }
      if (els.playerTimerBadge) {
        els.playerTimerBadge.classList.add('hidden');
        els.playerTimerBadge.textContent = '';
      }
      return;
    }
    const usedMin = Math.floor((Number(state.kids.watchedTodaySec) || 0) / 60);
    const leftMin = Math.max(0, capMin - usedMin);
    const label = leftMin > 0 ? `Bảo vệ mắt: còn ${leftMin} phút` : 'Đã đến giờ nghỉ mắt';
    if (els.kidsTimerBadge) {
      els.kidsTimerBadge.textContent = label;
      els.kidsTimerBadge.classList.remove('hidden');
    }
    if (els.playerTimerBadge) {
      els.playerTimerBadge.textContent = leftMin > 0 ? `Còn ${leftMin} phút` : 'Nghỉ mắt nhé';
      els.playerTimerBadge.classList.remove('hidden');
    }
  }

  function showKidsRestOverlay() {
    if (!els.kidsRestOverlay) return;
    state.kids.restLocked = true;
    if (state.playerOpen) closeTvPlayer();
    const capMin = getEffectiveKidsLimitMin();
    if (els.kidsRestMsg) {
      els.kidsRestMsg.textContent = `Bé đã hoàn thành ${capMin} phút khám phá hôm nay rồi! Nghỉ mắt 15–20 phút, uống nước hoặc đọc sách nhé.`;
    }
    els.kidsRestOverlay.classList.remove('hidden');
    setTimeout(() => focusElement(els.kidsRestUnlockBtn), 60);
  }

  function checkKidsScreenTimeCap() {
    updateKidsTimerUi();
    const capMin = getEffectiveKidsLimitMin();
    if (!state.kids.enabled || capMin <= 0) {
      state.kids.restLocked = false;
      els.kidsRestOverlay?.classList.add('hidden');
      return;
    }
    const capSec = capMin * 60;
    if ((Number(state.kids.watchedTodaySec) || 0) >= capSec) {
      if (!state.kids.restLocked) showKidsRestOverlay();
    } else if (state.kids.restLocked) {
      state.kids.restLocked = false;
      els.kidsRestOverlay?.classList.add('hidden');
    }
  }

  setInterval(() => {
    if (document.hidden || !state.kids.enabled || state.kids.restLocked) return;
    const today = getTodayKeyVn();
    if (state.kids.dayKey !== today) {
      state.kids.dayKey = today;
      state.kids.watchedTodaySec = 0;
      state.kids.extraBonusMin = 0;
    }
    // Count active watching time (full rate while video playing, gentle 0.25x while browsing Kids Hub)
    const activeVideoPlaying = state.playerOpen && els.video && !els.video.paused;
    const deltaSec = activeVideoPlaying ? 10 : 2;
    state.kids.watchedTodaySec = (Number(state.kids.watchedTodaySec) || 0) + deltaSec;
    saveLocalKidsState();
    checkKidsScreenTimeCap();
  }, 10000);

  function recordKidsLearningSignal(item, watchedSec) {
    if (!item?.title) return;
    fetch('/api/kids/signal', {
      method: 'POST',
      headers: buildKidsAuthHeaders({ 'Content-Type': 'application/json' }),
      body: JSON.stringify({
        title: item.title || '',
        channel: item.channel || '',
        pillar: item.learningPillar || state.kids.pillar || 'explore',
        watchedSec: Number(watchedSec) || 20
      }),
      keepalive: true
    }).catch(() => {});
  }

  function renderKidsCuriosityPrompts(prompts) {
    if (!els.kidsPromptsRow) return;
    const list = Array.isArray(prompts) && prompts.length ? prompts : state.kids.curiosityPrompts || [];
    els.kidsPromptsRow.innerHTML = list
      .map(
        (p, idx) =>
          `<button type="button" class="tv-kids-prompt-pill tv-focusable" data-kprompt="${idx}">${esc(p.label || p.query || '')}</button>`
      )
      .join('');
    els.kidsPromptsRow.querySelectorAll('[data-kprompt]').forEach((btn) => {
      btn.addEventListener('click', () => {
        const item = list[Number(btn.dataset.kprompt)];
        if (item?.query) runKidsCuriosityTopic(item.label || item.query, item.query);
      });
    });
  }

  async function runKidsCuriosityTopic(label, query) {
    const mySeq = ++tvViewSeq;
    els.sectionTitle.textContent = `Khám phá tò mò: ${label}`;
    els.grid.innerHTML = '<div style="grid-column:1/-1;color:#bae6fd;font-size:19px;padding:18px 0;">AI đang chuẩn bị bài học thú vị cho bé...</div>';
    try {
      const r = await fetch(
        `/api/search?q=${encodeURIComponent(query)}&kids_age=${encodeURIComponent(state.kids.effectiveAge || 7)}`,
        { headers: buildKidsAuthHeaders() }
      );
      const d = await r.json();
      if (mySeq !== tvViewSeq) return;
      const safeTopicItems = state.kids.enabled
        ? (d.items || []).filter((v) => isClientKidsItemSafe(v))
        : (d.items || []);
      renderCards(safeTopicItems, 'Chưa tìm thấy video cho chủ đề này.');
      const first = els.grid.querySelector('.tv-focusable');
      if (first) focusElement(first);
    } catch {
      if (mySeq !== tvViewSeq) return;
      els.grid.innerHTML = '<div style="grid-column:1/-1;color:#fca5a5;">Không tải được chủ đề khám phá. Vui lòng thử lại.</div>';
    }
  }

  async function loadTvKidsFeed(pillar = 'explore', refresh = false, focusOverride = null) {
    if (state.kids.enabled && state.kids.restLocked) {
      showKidsRestOverlay();
      return;
    }
    const mySeq = ++tvViewSeq;
    state.tab = 'kids';
    state.kids.pillar = pillar || 'explore';
    if (focusOverride !== null) {
      state.kids.langFocus = focusOverride || 'all';
    } else if (state.kids.pillar !== 'english') {
      state.kids.langFocus = 'all';
    }
    saveLocalKidsState();

    document.querySelectorAll('[data-tv-tab]').forEach((b) => {
      b.classList.toggle('active', b.dataset.tvTab === 'kids');
    });
    els.chips.classList.add('hidden');
    els.musicChips?.classList.add('hidden');
    els.searchPanel.classList.add('hidden');
    els.accountPanel.classList.add('hidden');
    els.kidsHero?.classList.remove('hidden');
    els.kidsChips?.classList.remove('hidden');
    updateKidsLanguageChipLabel();
    renderKidsLanguageBar();

    els.kidsChips?.querySelectorAll('[data-kids-pillar]').forEach((c) => {
      c.classList.toggle('active', c.dataset.kidsPillar === state.kids.pillar);
    });

    const langLbl = state.kids.learningLanguageLabel || 'Tiếng Anh';
    const pillarTitles = {
      explore: `Không gian Học hỏi • Khám phá & ${langLbl}`,
      science: 'Khoa học, Vũ trụ & Thế giới Tự nhiên',
      english: `Ngoại ngữ Cho Bé • ${langLbl} theo độ tuổi`,
      creative: 'Sáng tạo, Mỹ thuật & Tư duy Logic',
      stories: 'Kể chuyện Nhân văn & Lịch sử Hào hùng',
      cartoons: 'Hoạt hình & Giải trí Lành mạnh'
    };
    els.sectionTitle.textContent = pillarTitles[state.kids.pillar] || 'Không gian Học hỏi Cho Bé';
    els.grid.innerHTML = '<div style="grid-column:1/-1;font-size:19px;color:#bae6fd;padding:20px 0;">AI đang tuyển chọn nội dung bổ ích, an toàn theo độ tuổi...</div>';

    try {
      const seenIds = refresh ? getTvRecentImpressions(24) : [];
      const params = new URLSearchParams({
        pillar: state.kids.pillar,
        age: String(state.kids.effectiveAge || 7),
        lang: state.kids.learningLanguage || 'en'
      });
      if (state.kids.pillar === 'english' && state.kids.langFocus && state.kids.langFocus !== 'all') {
        params.set('focus', state.kids.langFocus);
      }
      if (refresh) params.set('refresh', '1');
      if (seenIds.length) params.set('exclude', seenIds.join(','));
      const r = await fetch(`/api/kids/feed?${params.toString()}`, {
        headers: buildKidsAuthHeaders()
      });
      const d = await r.json();
      if (mySeq !== tvViewSeq) return;

      if (Number(d.effectiveAge) > 0) state.kids.effectiveAge = Number(d.effectiveAge);
      if (d.stageLabel) state.kids.stageLabel = d.stageLabel;
      if (d.ageRangeLabel) state.kids.ageRangeLabel = d.ageRangeLabel;
      if (d.ageReasonVi) state.kids.ageReasonVi = d.ageReasonVi;
      if (d.learningLanguage) state.kids.learningLanguage = d.learningLanguage;
      if (d.learningLanguageLabel) state.kids.learningLanguageLabel = d.learningLanguageLabel;
      if (d.languageLevel && typeof d.languageLevel === 'object') state.kids.languageLevel = d.languageLevel;
      if (d.languageFocus) state.kids.langFocus = d.languageFocus;
      if (Array.isArray(d.languageFocuses)) state.kids.languageFocuses = d.languageFocuses;
      if (Array.isArray(d.availableLanguages)) state.kids.availableLanguages = d.availableLanguages;
      if (typeof d.hasPin === 'boolean') state.kids.hasPin = d.hasPin;
      if (Array.isArray(d.curiosityPrompts)) state.kids.curiosityPrompts = d.curiosityPrompts;

      updateKidsLanguageChipLabel();
      renderKidsLanguageBar();
      const activeLangLbl = state.kids.learningLanguageLabel || 'Tiếng Anh';
      if (state.kids.pillar === 'english') {
        const lv = state.kids.languageLevel || describeLanguageLevelForAge(state.kids.learningLanguage, state.kids.effectiveAge);
        els.sectionTitle.textContent = `Ngoại ngữ • ${activeLangLbl} (${lv.code})`;
      } else if (state.kids.pillar === 'explore') {
        els.sectionTitle.textContent = `Không gian Học hỏi • Khám phá & ${activeLangLbl}`;
      }
      if (els.kidsStageText) {
        const lv = state.kids.languageLevel || describeLanguageLevelForAge(state.kids.learningLanguage, state.kids.effectiveAge);
        els.kidsStageText.textContent = `${state.kids.ageRangeLabel || `${state.kids.effectiveAge} tuổi`} • ${state.kids.stageLabel} • ${activeLangLbl} (${lv.code})`;
      }
      if (els.kidsGreeting && d.greetingVi) els.kidsGreeting.textContent = d.greetingVi;
      if (els.kidsReason && state.kids.ageReasonVi) els.kidsReason.textContent = state.kids.ageReasonVi;
      renderKidsCuriosityPrompts(state.kids.curiosityPrompts);

      const items = Array.isArray(d.items) ? d.items : [];
      if (items.length) recordTvImpressions(items.slice(0, 10).map((v) => v.id), items.length < 12);
      renderCards(items, 'Chưa có bài học nào trong mục này — bấm Đổi gợi ý mới nhé.');
      if (els.kidsLoadMoreWrap) {
        els.kidsLoadMoreWrap.classList.toggle('hidden', items.length === 0);
      }
      if (els.kidsLoadMoreLabel) {
        els.kidsLoadMoreLabel.textContent = 'Xem thêm bài học & video mới';
      }
    } catch (err) {
      if (mySeq !== tvViewSeq) return;
      els.grid.innerHTML = `<div style="grid-column:1/-1;color:#fca5a5;">Không tải được Không gian Học hỏi: ${esc(err?.message || 'Lỗi kết nối')}</div>`;
    }
  }

  let activeKidsPinInput = '';

  function closeKidsParentModal() {
    activeKidsPinInput = '';
    state.kids.verifiedPinCache = '';
    els.kidsModal?.classList.add('hidden');
    if (state.kids.restLocked && els.kidsRestOverlay && !els.kidsRestOverlay.classList.contains('hidden')) {
      focusElement(els.kidsRestUnlockBtn);
      return;
    }
    const target = state.kids.enabled ? (els.kidsParentBtn || els.kidsNavBtn) : els.kidsNavBtn;
    if (target) focusElement(target);
  }

  function openKidsParentModal({ quickStart = false, fromRestOverlay = false } = {}) {
    if (!els.kidsModal || !els.kidsModalCard) return;
    activeKidsPinInput = '';
    state.kids.verifiedPinCache = '';
    els.kidsModal.classList.remove('hidden');

    // Require Parent Gate whenever Kids Mode is currently active or locked by screen-time!
    if (state.kids.enabled || state.kids.restLocked || fromRestOverlay) {
      if (state.kids.hasPin) {
        renderKidsPinGateView({ quickStart, fromRestOverlay });
      } else {
        renderKidsAdultMathGateView({ quickStart, fromRestOverlay });
      }
      return;
    }
    renderKidsParentDashboard({ quickStart, fromRestOverlay });
  }

  function renderKidsPinGateView(ctx) {
    activeKidsPinInput = '';
    els.kidsModalCard.innerHTML = `
      <div class="tv-kids-modal-head">
        <h3>Xác nhận Phụ huynh (Mã PIN 4 số)</h3>
        <button type="button" class="tv-osd-btn tv-focusable" id="tvKidsModalCloseBtn">Đóng</button>
      </div>
      <p style="margin:0 0 10px;color:#cbd5e1;font-size:16px;text-align:center;">Nhập mã PIN Phụ huynh 4 chữ số bằng điều khiển TV để thay đổi độ tuổi, giờ xem hoặc thoát Chế độ Bé.</p>
      <div class="tv-pin-dots" id="tvKidsPinDots">
        <span class="tv-pin-dot"></span><span class="tv-pin-dot"></span><span class="tv-pin-dot"></span><span class="tv-pin-dot"></span>
      </div>
      <div id="tvKidsPinErr" style="min-height:24px;text-align:center;color:#fca5a5;font-size:15px;font-weight:700;margin-bottom:10px;"></div>
      <div class="tv-pin-pad" id="tvKidsPinPad">
        ${['1','2','3','4','5','6','7','8','9','CLR','0','OK']
          .map((k) => {
            const lbl = k === 'CLR' ? 'Xóa' : k === 'OK' ? 'Mở' : k;
            return `<button type="button" class="tv-pin-key tv-focusable" data-pkey="${k}">${lbl}</button>`;
          })
          .join('')}
      </div>`;

    $('tvKidsModalCloseBtn').onclick = closeKidsParentModal;
    const syncDots = () => {
      els.kidsModalCard.querySelectorAll('.tv-pin-dot').forEach((d, idx) => {
        d.classList.toggle('filled', idx < activeKidsPinInput.length);
      });
    };

    const submitPin = async () => {
      const errEl = $('tvKidsPinErr');
      if (activeKidsPinInput.length !== 4) {
        if (errEl) errEl.textContent = 'Vui lòng nhập đủ 4 chữ số.';
        return;
      }
      if (!state.user && state.kids.localPin) {
        if (activeKidsPinInput === state.kids.localPin) {
          state.kids.verifiedPinCache = activeKidsPinInput;
          renderKidsParentDashboard(ctx);
        } else {
          activeKidsPinInput = '';
          syncDots();
          if (errEl) errEl.textContent = 'Mã PIN chưa đúng. Vui lòng thử lại.';
        }
        return;
      }
      try {
        const r = await fetch('/api/kids/verify-pin', {
          method: 'POST',
          headers: buildKidsAuthHeaders({ 'Content-Type': 'application/json' }),
          body: JSON.stringify({ pin: activeKidsPinInput })
        });
        const d = await r.json();
        if (r.ok && d.verified) {
          state.kids.verifiedPinCache = activeKidsPinInput;
          renderKidsParentDashboard(ctx);
        } else {
          activeKidsPinInput = '';
          syncDots();
          if (errEl) errEl.textContent = d?.error || 'Mã PIN Phụ huynh chưa chính xác.';
        }
      } catch {
        if (errEl) errEl.textContent = 'Không kiểm tra được mã PIN. Vui lòng thử lại.';
      }
    };

    els.kidsModalCard.querySelectorAll('[data-pkey]').forEach((btn) => {
      btn.addEventListener('click', () => {
        const k = btn.dataset.pkey;
        const errEl = $('tvKidsPinErr');
        if (errEl) errEl.textContent = '';
        if (k === 'CLR') {
          activeKidsPinInput = activeKidsPinInput.slice(0, -1);
          syncDots();
        } else if (k === 'OK') {
          submitPin();
        } else if (activeKidsPinInput.length < 4) {
          activeKidsPinInput += k;
          syncDots();
          if (activeKidsPinInput.length === 4) setTimeout(submitPin, 140);
        }
      });
    });

    const firstKey = els.kidsModalCard.querySelector('[data-pkey="1"]');
    if (firstKey) focusElement(firstKey);
  }

  function renderKidsAdultMathGateView(ctx) {
    const a = 14 + Math.floor(Math.random() * 9); // 14..22
    const b = 3 + Math.floor(Math.random() * 4);  // 3..6
    const c = 11 + Math.floor(Math.random() * 14); // 11..24
    const ans = a * b + c;
    const choices = [...new Set([ans, ans + 6, ans - 4, ans + 12, ans - 8])].slice(0, 4).sort((x, y) => x - y);
    if (!choices.includes(ans)) choices[0] = ans;

    els.kidsModalCard.innerHTML = `
      <div class="tv-kids-modal-head">
        <h3>Cổng Phụ huynh (Tránh bé bấm nhầm)</h3>
        <button type="button" class="tv-osd-btn tv-focusable" id="tvKidsModalCloseBtn">Đóng</button>
      </div>
      <p style="margin:0 0 16px;color:#cbd5e1;font-size:16.5px;">Vui lòng chọn đáp án đúng của phép tính dưới đây để mở cài đặt Phụ huynh (bạn có thể đặt Mã PIN 4 số cố định ở bước tiếp theo):</p>
      <div style="font-size:30px;font-weight:800;color:#fde68a;text-align:center;padding:18px;border-radius:16px;background:rgba(251,191,36,0.1);border:1px solid rgba(252,211,77,0.28);margin-bottom:18px;">
        (${a} × ${b}) + ${c} = ?
      </div>
      <div id="tvKidsMathErr" style="min-height:22px;text-align:center;color:#fca5a5;font-size:15px;font-weight:700;margin-bottom:12px;"></div>
      <div style="display:flex;justify-content:center;gap:14px;flex-wrap:wrap;">
        ${choices.map((val) => `<button type="button" class="tv-kids-age-btn tv-focusable" style="min-width:110px;height:56px;font-size:21px;" data-mans="${val}">${val}</button>`).join('')}
      </div>`;

    $('tvKidsModalCloseBtn').onclick = closeKidsParentModal;
    els.kidsModalCard.querySelectorAll('[data-mans]').forEach((btn) => {
      btn.addEventListener('click', () => {
        if (Number(btn.dataset.mans) === ans) {
          renderKidsParentDashboard(ctx);
        } else {
          // Anti brute-force: immediately regenerate a brand-new problem on wrong answer!
          renderKidsAdultMathGateView(ctx);
          const err = $('tvKidsMathErr');
          if (err) err.textContent = 'Đáp án chưa đúng — đã đổi phép tính mới dành cho Phụ huynh.';
        }
      });
    });
    const firstBtn = els.kidsModalCard.querySelector('[data-mans]');
    if (firstBtn) focusElement(firstBtn);
  }

  function renderKidsSetNewPinView(draft, ctx) {
    let pinDraft = '';
    els.kidsModalCard.innerHTML = `
      <div class="tv-kids-modal-head">
        <h3>Đặt mã PIN Phụ huynh (4 chữ số)</h3>
        <button type="button" class="tv-osd-btn tv-focusable" id="tvKidsPinBackBtn">← Quay lại</button>
      </div>
      <p style="margin:0 0 10px;color:#cbd5e1;font-size:16px;text-align:center;">Chọn 4 chữ số dễ nhớ với Phụ huynh để khóa thoát Chế độ Bé và giới hạn độ tuổi.</p>
      <div class="tv-pin-dots">
        <span class="tv-pin-dot"></span><span class="tv-pin-dot"></span><span class="tv-pin-dot"></span><span class="tv-pin-dot"></span>
      </div>
      <div id="tvKidsSetPinMsg" style="min-height:24px;text-align:center;color:#7dd3fc;font-size:15px;font-weight:700;margin-bottom:10px;"></div>
      <div class="tv-pin-pad">
        ${['1','2','3','4','5','6','7','8','9','CLR','0','SAVE']
          .map((k) => {
            const lbl = k === 'CLR' ? 'Xóa' : k === 'SAVE' ? 'Lưu' : k;
            return `<button type="button" class="tv-pin-key tv-focusable" data-spkey="${k}">${lbl}</button>`;
          })
          .join('')}
      </div>`;

    $('tvKidsPinBackBtn').onclick = () => renderKidsParentDashboard(ctx, draft);
    const syncDots = () => {
      els.kidsModalCard.querySelectorAll('.tv-pin-dot').forEach((d, idx) => {
        d.classList.toggle('filled', idx < pinDraft.length);
      });
    };
    els.kidsModalCard.querySelectorAll('[data-spkey]').forEach((btn) => {
      btn.addEventListener('click', () => {
        const k = btn.dataset.spkey;
        const msg = $('tvKidsSetPinMsg');
        if (k === 'CLR') {
          pinDraft = pinDraft.slice(0, -1);
          syncDots();
        } else if (k === 'SAVE') {
          if (pinDraft.length !== 4) {
            if (msg) msg.textContent = 'Vui lòng chọn đủ 4 chữ số.';
            return;
          }
          draft.newPin = pinDraft;
          draft.clearPin = false;
          showToast('Đã ghi nhận mã PIN 4 số — bấm Lưu / Bật Chế độ Bé để áp dụng.');
          renderKidsParentDashboard(ctx, draft);
        } else if (pinDraft.length < 4) {
          pinDraft += k;
          syncDots();
          if (msg) msg.textContent = pinDraft.length === 4 ? `Mã PIN mới: ${pinDraft} (Bấm Lưu để xác nhận)` : '';
        }
      });
    });
    const first = els.kidsModalCard.querySelector('[data-spkey="1"]');
    if (first) focusElement(first);
  }

  function renderKidsParentDashboard(ctx = {}, existingDraft = null) {
    const draft = existingDraft || {
      ageSource: state.kids.ageSource || 'ai_auto',
      selectedAge: Number(state.kids.selectedAge) || Number(state.kids.effectiveAge) || 7,
      learningLanguage: state.kids.learningLanguage || 'en',
      dailyLimitMin: Number(state.kids.dailyLimitMin) || 0,
      newPin: '',
      clearPin: false
    };

    const computePreviewAge = () => {
      if (draft.ageSource === 'manual') return draft.selectedAge;
      if (draft.ageSource === 'google' && state.kids.googleBirthYear) {
        const yr = new Date().getFullYear() - Number(state.kids.googleBirthYear);
        if (yr >= 2 && yr <= 15) return yr;
      }
      return Number(state.kids.aiInferredAge) || Number(state.kids.effectiveAge) || 7;
    };

    const paintDashboard = (focusSelector = '#tvKidsPrimarySaveBtn') => {
      const prevAge = computePreviewAge();
      const stg = describeStageForAge(prevAge);
      const langLv = describeLanguageLevelForAge(draft.learningLanguage, prevAge);
      const langOpts = Array.isArray(state.kids.availableLanguages) && state.kids.availableLanguages.length
        ? state.kids.availableLanguages
        : getDefaultAvailableLanguages();
      const googleHint = state.kids.googleBirthYear
        ? `Đã nhận diện năm sinh ${state.kids.googleBirthYear} từ tài khoản Google`
        : state.user?.email
          ? `Đồng bộ từ Google (${state.user.email}) kết hợp AI tự hiểu khi Google ẩn ngày sinh`
          : 'Kết hợp nhóm tuổi tài khoản Google & AI tự hiểu';
      const pinStatus = draft.clearPin
        ? 'Sẽ gỡ mã PIN khi lưu'
        : draft.newPin
          ? `Sẽ đặt mã PIN mới (${draft.newPin})`
          : state.kids.hasPin
            ? 'Đang bật khóa PIN 4 số'
            : 'Chưa đặt PIN (đang dùng phép tính Phụ huynh)';

      els.kidsModalCard.innerHTML = `
        <div class="tv-kids-modal-head">
          <h3>Không gian Học hỏi Cho Bé &amp; Giới hạn Độ tuổi</h3>
          <button type="button" class="tv-osd-btn tv-focusable" id="tvKidsModalCloseBtn">Đóng</button>
        </div>

        <div style="display:flex;gap:12px;flex-wrap:wrap;padding:16px 18px;border-radius:18px;background:rgba(125,211,252,0.09);border:1px solid rgba(125,211,252,0.24);align-items:center;justify-content:space-between;">
          <div style="flex:1;min-width:240px;">
            <div style="font-size:17px;font-weight:800;color:#ffffff;">
              ${state.kids.enabled ? 'Chế độ Bé đang BẬT trên TV này' : 'Bật Không gian Học hỏi An toàn & Đa dạng cho Bé'}
            </div>
            <div style="font-size:14px;color:#bae6fd;margin-top:3px;">
              Giao diện dịu mắt • 6 trụ cột học hỏi • Chặn tuyệt đối nội dung 18+, kinh dị, cờ bạc &amp; độc hại.
            </div>
          </div>
          <div style="display:flex;gap:10px;flex-wrap:wrap;">
            ${state.kids.restLocked ? '<button type="button" class="tv-btn primary tv-focusable" id="tvKidsBonus30Btn">+30 phút hôm nay</button>' : ''}
            <button type="button" class="tv-btn primary tv-focusable" id="tvKidsPrimarySaveBtn">
              ${state.kids.enabled ? 'Lưu &amp; Tiếp tục Chế độ Bé' : 'Bật Chế độ Bé Ngay'}
            </button>
            ${state.kids.enabled ? '<button type="button" class="tv-btn ghost tv-focusable" id="tvKidsDisableBtn" style="color:#fca5a5;">Thoát Chế độ Bé</button>' : ''}
          </div>
        </div>

        <div class="tv-kids-sec-lbl">1. Phương thức xác định độ tuổi của Bé</div>
        <div class="tv-kids-opt-row">
          <button type="button" class="tv-kids-age-btn tv-focusable ${draft.ageSource === 'ai_auto' ? 'active' : ''}" data-ksrc="ai_auto">AI tự hiểu độ tuổi</button>
          <button type="button" class="tv-kids-age-btn tv-focusable ${draft.ageSource === 'google' ? 'active' : ''}" data-ksrc="google">Theo tài khoản Google</button>
          <button type="button" class="tv-kids-age-btn tv-focusable ${draft.ageSource === 'manual' ? 'active' : ''}" data-ksrc="manual">Chọn số tuổi cụ thể (3–15)</button>
        </div>

        <div class="tv-kids-sec-lbl">Chọn nhanh độ tuổi để AI tự thiết kế chương trình học &amp; bộ lọc</div>
        <div class="tv-kids-opt-row">
          ${[3,4,5,6,7,8,9,10,11,12,13,14,15]
            .map(
              (a) =>
                `<button type="button" class="tv-kids-age-btn tv-focusable ${draft.ageSource === 'manual' && draft.selectedAge === a ? 'active' : ''}" data-kage="${a}">${a} tuổi</button>`
            )
            .join('')}
        </div>
        <div class="tv-kids-stage-preview">
          <b>Độ tuổi áp dụng: ${prevAge} tuổi (${esc(stg.ageRangeLabel)} — ${esc(stg.stageLabel)})</b><br/>
          ${draft.ageSource === 'google' ? `<span style="color:#7dd3fc;">${esc(googleHint)}.</span> ` : ''}${esc(stg.preview)}
        </div>

        <div class="tv-kids-sec-lbl">2. Ngoại ngữ bé đang học (tự điều chỉnh độ khó theo tuổi)</div>
        <div class="tv-kids-opt-row">
          ${langOpts
            .map(
              (lo) =>
                `<button type="button" class="tv-kids-age-btn tv-focusable ${draft.learningLanguage === lo.id ? 'active' : ''}" data-klang="${esc(lo.id)}">${esc(lo.label)}</button>`
            )
            .join('')}
        </div>
        <div class="tv-kids-stage-preview" style="border-color:rgba(110,231,183,0.28);background:rgba(16,42,46,0.45);">
          <b style="color:#a7f3d0;">Lộ trình ngoại ngữ ${prevAge} tuổi: ${esc(langLv.code)} — ${esc(langLv.label)}</b><br/>
          ${esc(langLv.summaryVi)}
        </div>

        <div class="tv-kids-sec-lbl">3. Giới hạn thời gian xem mỗi ngày (Bảo vệ mắt)</div>
        <div class="tv-kids-opt-row">
          ${[
            { min: 0, lbl: 'Không giới hạn' },
            { min: 30, lbl: '30 phút / ngày' },
            { min: 45, lbl: '45 phút / ngày' },
            { min: 60, lbl: '60 phút / ngày' },
            { min: 90, lbl: '90 phút / ngày' },
            { min: 120, lbl: '120 phút / ngày' }
          ]
            .map(
              (opt) =>
                `<button type="button" class="tv-kids-age-btn tv-focusable ${draft.dailyLimitMin === opt.min ? 'active' : ''}" data-klim="${opt.min}">${opt.lbl}</button>`
            )
            .join('')}
        </div>

        <div class="tv-kids-sec-lbl">4. Khóa PIN Phụ huynh (${esc(pinStatus)})</div>
        <div class="tv-kids-opt-row">
          <button type="button" class="tv-kids-age-btn tv-focusable" id="tvKidsSetPinBtn">${state.kids.hasPin ? 'Đổi mã PIN 4 số' : 'Đặt mã PIN 4 số'}</button>
          ${(state.kids.hasPin || draft.newPin) && !draft.clearPin ? '<button type="button" class="tv-kids-age-btn tv-focusable" id="tvKidsClearPinBtn" style="color:#fca5a5;">Gỡ mã PIN</button>' : ''}
        </div>`;

      $('tvKidsModalCloseBtn').onclick = closeKidsParentModal;
      els.kidsModalCard.querySelectorAll('[data-ksrc]').forEach((b) => {
        b.addEventListener('click', () => {
          draft.ageSource = b.dataset.ksrc;
          paintDashboard(`[data-ksrc="${draft.ageSource}"]`);
        });
      });
      els.kidsModalCard.querySelectorAll('[data-kage]').forEach((b) => {
        b.addEventListener('click', () => {
          draft.ageSource = 'manual';
          draft.selectedAge = Number(b.dataset.kage) || 7;
          paintDashboard(`[data-kage="${draft.selectedAge}"]`);
        });
      });
      els.kidsModalCard.querySelectorAll('[data-klang]').forEach((b) => {
        b.addEventListener('click', () => {
          draft.learningLanguage = b.dataset.klang || 'en';
          paintDashboard(`[data-klang="${draft.learningLanguage}"]`);
        });
      });
      els.kidsModalCard.querySelectorAll('[data-klim]').forEach((b) => {
        b.addEventListener('click', () => {
          draft.dailyLimitMin = Number(b.dataset.klim) || 0;
          paintDashboard(`[data-klim="${draft.dailyLimitMin}"]`);
        });
      });

      const setPinBtn = $('tvKidsSetPinBtn');
      if (setPinBtn) setPinBtn.onclick = () => renderKidsSetNewPinView(draft, ctx);
      const clrPinBtn = $('tvKidsClearPinBtn');
      if (clrPinBtn) {
        clrPinBtn.onclick = () => {
          draft.newPin = '';
          draft.clearPin = true;
          paintDashboard('#tvKidsSetPinBtn');
        };
      }

      const bonusBtn = $('tvKidsBonus30Btn');
      if (bonusBtn) {
        bonusBtn.onclick = () => {
          state.kids.extraBonusMin = (Number(state.kids.extraBonusMin) || 0) + 30;
          state.kids.restLocked = false;
          saveLocalKidsState();
          els.kidsRestOverlay?.classList.add('hidden');
          closeKidsParentModal();
          updateKidsTimerUi();
          showToast('Đã mở thêm 30 phút khám phá cho bé hôm nay!');
          loadTvKidsFeed(state.kids.pillar || 'explore', false);
        };
      }

      const persistKidsSettings = async (enableMode) => {
        const body = {
          enabled: Boolean(enableMode),
          ageSource: draft.ageSource,
          selectedAge: draft.selectedAge,
          learningLanguage: draft.learningLanguage || 'en',
          dailyLimitMin: draft.dailyLimitMin,
          currentPin: state.kids.verifiedPinCache || '',
          newPin: draft.newPin || '',
          clearPin: Boolean(draft.clearPin)
        };

        // Save server-first; only commit local state once backend confirms success (prevents state desync on 403/429!)
        let serverOk = false;
        let serverProfile = null;
        try {
          const r = await fetch('/api/kids/profile', {
            method: 'POST',
            headers: buildKidsAuthHeaders({ 'Content-Type': 'application/json' }),
            body: JSON.stringify(body)
          });
          const d = await r.json();
          if (!r.ok) {
            showToast(d?.error || 'Không lưu được cài đặt Phụ huynh', 3400);
            return;
          }
          serverOk = true;
          serverProfile = d?.profile || null;
        } catch {
          if (state.user) {
            showToast('Mất kết nối máy chủ — chưa lưu thay đổi Phụ huynh.', 3400);
            return;
          }
        }

        if (serverOk && serverProfile) {
          ingestServerKidsProfile(serverProfile);
        } else {
          state.kids.enabled = Boolean(enableMode);
          state.kids.ageSource = draft.ageSource;
          state.kids.selectedAge = draft.selectedAge;
          state.kids.effectiveAge = computePreviewAge();
          state.kids.learningLanguage = draft.learningLanguage || 'en';
          const matchedLang = getDefaultAvailableLanguages().find((x) => x.id === state.kids.learningLanguage);
          state.kids.learningLanguageLabel = matchedLang ? matchedLang.label : 'Tiếng Anh';
          state.kids.dailyLimitMin = draft.dailyLimitMin;
        }
        state.kids.langFocus = 'all';
        if (draft.clearPin) {
          state.kids.localPin = '';
          state.kids.hasPin = false;
        } else if (draft.newPin) {
          state.kids.localPin = draft.newPin;
          state.kids.hasPin = true;
        }

        saveLocalKidsState();
        applyKidsModeShellUI(state.kids.enabled);
        checkKidsScreenTimeCap();
        els.kidsModal.classList.add('hidden');
        state.kids.verifiedPinCache = '';

        if (state.kids.enabled) {
          showToast(`Đã bật Không gian Học hỏi (${state.kids.effectiveAge} tuổi)!`, 3200);
          await loadTvKidsFeed(state.kids.pillar || 'explore', true);
          const first = els.grid.querySelector('.tv-focusable') || els.kidsChips?.querySelector('.tv-focusable');
          if (first) focusElement(first);
        } else {
          showToast('Đã thoát Chế độ Bé — trở về N&N TV đầy đủ.', 3000);
          document.querySelectorAll('[data-tv-tab]').forEach((b) => {
            b.classList.toggle('active', b.dataset.tvTab === 'home');
          });
          state.tab = 'home';
          await loadTvFeed('all', false);
          const first = els.grid.querySelector('.tv-focusable');
          if (first) focusElement(first);
        }
      };

      $('tvKidsPrimarySaveBtn').onclick = () => persistKidsSettings(true);
      const disBtn = $('tvKidsDisableBtn');
      if (disBtn) disBtn.onclick = () => persistKidsSettings(false);

      const focusTarget = els.kidsModalCard.querySelector(focusSelector) || $('tvKidsPrimarySaveBtn');
      if (focusTarget) focusElement(focusTarget);
    };

    paintDashboard();
  }

  safeOn(els.kidsParentBtn, 'click', () => openKidsParentModal({ quickStart: false }));
  safeOn(els.kidsParentRailBtn, 'click', () => openKidsParentModal({ quickStart: false }));
  safeOn(els.kidsRestUnlockBtn, 'click', () => openKidsParentModal({ fromRestOverlay: true }));
  els.kidsChips?.querySelectorAll('[data-kids-pillar]').forEach((chip) => {
    chip.addEventListener('click', () => loadTvKidsFeed(chip.dataset.kidsPillar || 'explore', false));
  });
  let kidsLoadingMore = false;
  async function loadMoreKidsFeed(manual = false) {
    if (kidsLoadingMore || state.tab !== 'kids') return;
    kidsLoadingMore = true;
    if (els.kidsLoadMoreLabel) els.kidsLoadMoreLabel.textContent = 'Đang tìm thêm bài học mới...';
    const mySeq = tvViewSeq;
    try {
      const existingIds = new Set((state.items || []).map((v) => v?.id).filter(Boolean));
      const params = new URLSearchParams({
        pillar: state.kids.pillar || 'explore',
        age: String(state.kids.effectiveAge || 7),
        lang: state.kids.learningLanguage || 'en',
        refresh: '1',
        exclude: [...existingIds].slice(-80).join(',')
      });
      if (state.kids.pillar === 'english' && state.kids.langFocus && state.kids.langFocus !== 'all') {
        params.set('focus', state.kids.langFocus);
      }
      const r = await fetch(`/api/kids/feed?${params.toString()}`, {
        headers: buildKidsAuthHeaders()
      });
      const d = await r.json();
      if (mySeq !== tvViewSeq || state.tab !== 'kids') return;
      const fresh = (Array.isArray(d.items) ? d.items : []).filter((v) => v?.id && !existingIds.has(v.id));
      if (!fresh.length) {
        showToast('Đã hết video mới trong đợt này — bấm Đổi gợi ý mới để làm mới toàn bộ nhé.');
        if (els.kidsLoadMoreLabel) els.kidsLoadMoreLabel.textContent = 'Thử tìm thêm bài học mới';
        return;
      }
      const progMap = new Map();
      state.history.forEach((h) => {
        if (h?.id && Number(h.progressPct) > 0) {
          progMap.set(h.id, Math.min(100, Math.max(2, Math.round(Number(h.progressPct)))));
        }
      });
      const startIdx = state.items.length;
      state.items = [...state.items, ...fresh];
      const frag = document.createElement('div');
      frag.innerHTML = fresh
        .map((v, off) => {
          const idx = startIdx + off;
          const pct = progMap.get(v.id) || 0;
          return `
      <button type="button" class="tv-card tv-focusable" data-vidx="${idx}" data-vid="${esc(v.id || '')}">
        <div class="tv-thumb">
          <img src="${esc(resolveBestThumbUrl(v.thumbnail, v.id))}" alt="${esc(v.title)}" loading="lazy" />
          ${v.learningTag ? `<span class="tv-card-learn-badge" data-pillar="${esc(v.learningPillar || '')}">${esc(v.learningTag)}</span>` : ''}
          ${v.duration ? `<span class="tv-dur">${esc(v.duration)}</span>` : ''}
          ${pct > 0 ? `<div class="tv-card-prog"><div class="tv-card-prog-fill" style="width:${pct}%"></div></div>` : ''}
        </div>
        <div class="tv-card-title">${esc(v.title)}</div>
        <div class="tv-card-meta">${esc(v.channel || 'N&N Media')}</div>
        <div class="tv-card-meta">${esc([v.views, v.published].filter(Boolean).join(' • '))}</div>
      </button>`;
        })
        .join('');
      let firstNew = null;
      Array.from(frag.children).forEach((btn, off) => {
        const idx = startIdx + off;
        btn.addEventListener('click', () => openTvPlayer(state.items[idx], btn));
        els.grid.appendChild(btn);
        if (!firstNew) firstNew = btn;
      });
      recordTvImpressions(fresh.slice(0, 12).map((v) => v.id), false);
      showToast(`Đã thêm ${fresh.length} bài học & video mới cho bé!`);
      if (manual && firstNew) focusElement(firstNew);
      if (els.kidsLoadMoreLabel) els.kidsLoadMoreLabel.textContent = 'Xem thêm bài học & video mới';
    } catch {
      showToast('Chưa tải thêm được nội dung — thử lại nhé.');
      if (els.kidsLoadMoreLabel) els.kidsLoadMoreLabel.textContent = 'Xem thêm bài học & video mới';
    } finally {
      kidsLoadingMore = false;
    }
  }

  safeOn(els.kidsRefreshBtn, 'click', () => loadTvKidsFeed(state.kids.pillar || 'explore', true));
  safeOn(els.kidsLoadMoreBtn, 'click', () => loadMoreKidsFeed(true));
  safeOn(els.upNextRow, 'scroll', () => {
    if (!els.upNextRow || state.relatedLoadingMore) return;
    if (els.upNextRow.scrollLeft + els.upNextRow.clientWidth >= els.upNextRow.scrollWidth - 380) {
      loadMoreUpNext(false);
    }
  });
  let kidsScrollTimer = null;
  const tvMainEl = document.getElementById('tvMain');
  const checkKidsGridNearBottom = () => {
    if (state.tab !== 'kids' || state.playerOpen || kidsLoadingMore) return;
    clearTimeout(kidsScrollTimer);
    kidsScrollTimer = setTimeout(() => {
      const scroller = tvMainEl || document.documentElement;
      const nearEnd = scroller.scrollTop + scroller.clientHeight >= scroller.scrollHeight - 460;
      if (nearEnd) loadMoreKidsFeed(false);
    }, 180);
  };
  if (tvMainEl) tvMainEl.addEventListener('scroll', checkKidsGridNearBottom, { passive: true });
  window.addEventListener('scroll', checkKidsGridNearBottom, { passive: true });

  // ============================================================
  // TV Navigation Events & Universal Remote Key Handler
  // ============================================================
  async function loadTvMusic(section = 'quick', refresh = false) {
    if (state.kids.enabled) {
      return loadTvKidsFeed('creative', false);
    }
    const mySeq = ++tvViewSeq;
    state.musicSection = section || 'quick';
    els.kidsHero?.classList.add('hidden');
    els.kidsChips?.classList.add('hidden');
    els.kidsLangBar?.classList.add('hidden');
    els.kidsLoadMoreWrap?.classList.add('hidden');
    els.chips.classList.add('hidden');
    els.searchPanel.classList.add('hidden');
    els.accountPanel.classList.add('hidden');
    els.musicChips?.classList.remove('hidden');
    const favList = Array.isArray(state.musicFavorites) ? state.musicFavorites.filter((x) => x?.id) : [];
    if (els.musicFavChip) els.musicFavChip.textContent = `Yêu thích (${favList.length})`;
    els.musicChips?.querySelectorAll('.tv-chip[data-music-sec]').forEach((c) => {
      c.classList.toggle('active', c.dataset.musicSec === state.musicSection);
    });

    const titles = {
      quick: 'N&N Music — Nghe nhanh theo thói quen',
      favorites: `N&N Music — Nhạc yêu thích (${favList.length})`,
      mixsets: 'N&N Music — Album, Liên khúc & Mixset (Mới & Hot)',
      trending: 'N&N Music — Top 30 Thịnh hành',
      week: 'N&N Music — Bảng xếp hạng Tuần (Top 30)',
      month: 'N&N Music — Bảng xếp hạng Tháng (Top 30)',
      year: 'N&N Music — Bảng xếp hạng Năm (Top 30)',
      vpop: 'N&N Music — V-Pop tuyển chọn',
      bolero: 'N&N Music — Bolero & Trữ tình',
      lofi: 'N&N Music — Lofi & Thư giãn'
    };
    els.sectionTitle.textContent = titles[state.musicSection] || 'N&N Music';

    if (state.musicSection === 'favorites') {
      renderCards(favList, 'Chưa có nhạc yêu thích. Hãy thả tim bài hát trong Music trên điện thoại hoặc máy tính để đồng bộ lên TV.');
      return;
    }

    renderTvLoadingSkeleton(8);
    try {
      if (['trending', 'week', 'month', 'year'].includes(state.musicSection)) {
        if (!refresh && state.musicChartsCache?.[state.musicSection]?.length) {
          renderCards(state.musicChartsCache[state.musicSection], 'Chưa có dữ liệu bảng xếp hạng.');
          return;
        }
        const r = await fetch(`/api/music/charts?period=${encodeURIComponent(state.musicSection)}${refresh ? '&refresh=1' : ''}`);
        const d = await r.json();
        if (mySeq !== tvViewSeq) return;
        const items = Array.isArray(d.items) ? d.items : [];
        if (!state.musicChartsCache) state.musicChartsCache = {};
        state.musicChartsCache[state.musicSection] = items;
        renderCards(items, 'Chưa có bài hát cho kỳ bảng xếp hạng này.');
        return;
      }

      const moodParam = ['vpop', 'bolero', 'lofi'].includes(state.musicSection) ? state.musicSection : 'all';
      let data = (!refresh && moodParam === 'all' && state.musicHomeCache) ? state.musicHomeCache : null;
      if (!data) {
        const r = await fetch(`/api/music/home?mood=${encodeURIComponent(moodParam)}${refresh ? '&refresh=1' : ''}`);
        data = await r.json();
        if (mySeq !== tvViewSeq) return;
        if (moodParam === 'all') state.musicHomeCache = data;
      }
      const list = state.musicSection === 'mixsets'
        ? (Array.isArray(data.mixsets) ? data.mixsets : [])
        : (Array.isArray(data.quickPicks) ? data.quickPicks : []);
      renderCards(list, 'Chưa có gợi ý âm nhạc lúc này.');
    } catch {
      if (mySeq !== tvViewSeq) return;
      els.grid.innerHTML = '<div style="grid-column:1/-1;color:#fca5a5;font-size:18px;">Không tải được dữ liệu Music. Bấm Làm mới để thử lại.</div>';
    }
  }

  document.querySelectorAll('[data-tv-tab]').forEach((btn) => {
    btn.addEventListener('click', () => {
      const tab = btn.dataset.tvTab;
      if (tab === 'kids') {
        if (!state.kids.enabled) {
          openKidsParentModal({ quickStart: true });
          return;
        }
        document.querySelectorAll('[data-tv-tab]').forEach((b) => b.classList.remove('active'));
        btn.classList.add('active');
        state.tab = 'kids';
        loadTvKidsFeed(state.kids.pillar || 'explore', false);
        return;
      }
      if (state.kids.enabled && btn.dataset.adultOnly === '1') {
        openKidsParentModal({ quickStart: false });
        return;
      }
      document.querySelectorAll('[data-tv-tab]').forEach((b) => b.classList.remove('active'));
      btn.classList.add('active');
      if (tab !== 'account') stopTvQrPolling();
      state.tab = tab;
      if (tab === 'home') loadTvFeed('all');
      else if (tab === 'foryou') loadTvFeed('foryou');
      else if (tab === 'recent') loadTvFeed('recent');
      else if (tab === 'shorts') loadTvShorts();
      else if (tab === 'music') loadTvMusic(state.musicSection || 'quick', false);
      else if (tab === 'subs') renderTvSubs();
      else if (tab === 'library') renderTvLibrary();
      else if (tab === 'account') renderTvAccount();
      else if (tab === 'search') openSearchTab(true);
    });
  });

  els.musicChips?.querySelectorAll('.tv-chip[data-music-sec]').forEach((c) => {
    c.addEventListener('click', () => loadTvMusic(c.dataset.musicSec || 'quick', false));
  });
  safeOn(els.musicRefreshBtn, 'click', () => loadTvMusic(state.musicSection || 'quick', true));

  els.chips.querySelectorAll('.tv-chip[data-cat]').forEach((c) => {
    c.addEventListener('click', () => loadTvFeed(c.dataset.cat));
  });
  safeOn(els.refreshBtn, 'click', () => loadTvFeed(state.category || 'all', true));
  safeOn(els.searchForm, 'submit', (e) => {
    e.preventDefault();
    runTvSearch(els.searchInput.value);
  });
  safeOn(els.searchClear, 'click', () => {
    els.searchInput.value = '';
    focusElement(els.searchInput);
  });

  function handleTvKey(key) {
    if (els.kidsModal && !els.kidsModal.classList.contains('hidden')) {
      if (key === 'Back' || key === 'Escape') {
        closeKidsParentModal();
        return true;
      }
      if (/^[0-9]$/.test(key)) {
        const digitBtn = els.kidsModalCard?.querySelector(`[data-pkey="${key}"], [data-spkey="${key}"]`);
        if (digitBtn) {
          digitBtn.click();
          return true;
        }
      }
      if (key === 'Backspace') {
        const clrBtn = els.kidsModalCard?.querySelector('[data-pkey="CLR"], [data-spkey="CLR"]');
        if (clrBtn) {
          clrBtn.click();
          return true;
        }
      }
      if (key === 'ArrowLeft') { moveSpatialFocus('left'); return true; }
      if (key === 'ArrowRight') { moveSpatialFocus('right'); return true; }
      if (key === 'ArrowUp') { moveSpatialFocus('up'); return true; }
      if (key === 'ArrowDown') { moveSpatialFocus('down'); return true; }
      if (key === 'Enter' && document.activeElement?.classList?.contains('tv-focusable')) {
        document.activeElement.click();
        return true;
      }
      return true;
    }

    if (els.kidsRestOverlay && !els.kidsRestOverlay.classList.contains('hidden')) {
      if (key === 'Enter' && document.activeElement?.classList?.contains('tv-focusable')) {
        document.activeElement.click();
        return true;
      }
      focusElement(els.kidsRestUnlockBtn);
      return true;
    }

    if (key === 'VoiceSearch') {
      startTvVoiceSearch();
      return true;
    }
    if (!els.voiceOverlay.classList.contains('hidden')) {
      if (key === 'Back' || key === 'Escape' || key === 'Backspace') {
        stopTvVoiceSearch(false);
        return true;
      }
      if (key === 'ArrowLeft') { moveSpatialFocus('left'); return true; }
      if (key === 'ArrowRight') { moveSpatialFocus('right'); return true; }
      if (key === 'Enter' && document.activeElement?.classList?.contains('tv-focusable')) {
        document.activeElement.click();
        return true;
      }
      return true;
    }

    const activeEl = document.activeElement;
    const activeInput = activeEl && activeEl.tagName === 'INPUT';
    if (activeInput) {
      // Guard selectionStart === null (e.g. email inputs) so ArrowLeft never steals cursor editing!
      const canReadSel = typeof activeEl.selectionStart === 'number';
      const selStart = canReadSel ? activeEl.selectionStart : -1;
      const selEnd = canReadSel ? activeEl.selectionEnd : -1;
      const len = (activeEl.value || '').length;
      const escapeLeft = canReadSel && key === 'ArrowLeft' && selStart === 0 && selEnd === 0;
      const escapeRight = canReadSel && key === 'ArrowRight' && selStart === len && selEnd === len;
      if (!escapeLeft && !escapeRight && key !== 'Escape' && key !== 'ArrowDown' && key !== 'ArrowUp' && key !== 'Back') {
        return false;
      }
    }

    if (state.playerOpen) {
      if (key === 'Back' || key === 'Escape' || key === 'Backspace') {
        if (scrubActive) {
          cancelTimelineScrub(true);
          showOsd(true);
          return true;
        }
        if (!els.settingsModal.classList.contains('hidden')) {
          closeTvSettings();
        } else if (!els.upNextDrawer.classList.contains('hidden')) {
          els.upNextDrawer.classList.add('hidden');
          showOsd(true);
          focusElement(els.playPauseBtn);
        } else if (els.osd.classList.contains('visible')) {
          hideOsd();
        } else {
          closeTvPlayer();
        }
        return true;
      }

      if (key === 'MediaPlayPause' || key === ' ') {
        togglePlayPause();
        return true;
      }
      if (key === 'MediaFastForward') { seekBy(10); return true; }
      if (key === 'MediaRewind') { seekBy(-10); return true; }
      if (key === 'MediaTrackNext') { if (state.related.length) openTvPlayer(state.related[0]); return true; }
      if (key === 'MediaTrackPrevious') { playTvPrevVideo(); return true; }

      const modalOpen = !els.settingsModal.classList.contains('hidden');
      const drawerOpen = !els.upNextDrawer.classList.contains('hidden');
      const osdVisible = els.osd.classList.contains('visible');

      if (!modalOpen && !drawerOpen && !osdVisible) {
        if (key === 'ArrowRight') { seekBy(10); return true; }
        if (key === 'ArrowLeft') { seekBy(-10); return true; }
        if (key === 'ArrowUp' || key === 'Enter') {
          showOsd(true);
          focusElement(els.playPauseBtn);
          return true;
        }
        if (key === 'ArrowDown') {
          const first = els.upNextRow.querySelector('.tv-focusable');
          if (first) {
            els.upNextDrawer.classList.remove('hidden');
            focusElement(first);
          } else {
            showToast('Đang tải video tiếp theo...');
          }
          return true;
        }
      }
      // When timeline scrubber is focused while OSD is visible, Left/Right drags preview thumb visually!
      if (!modalOpen && !drawerOpen && osdVisible && document.activeElement === els.progBar) {
        if (key === 'ArrowRight') { stepTimelineScrub(1); return true; }
        if (key === 'ArrowLeft') { stepTimelineScrub(-1); return true; }
        if (key === 'Enter') {
          if (scrubActive) commitTimelineScrub();
          else togglePlayPause();
          return true;
        }
        if (key === 'ArrowUp' || key === 'ArrowDown') {
          if (scrubActive) cancelTimelineScrub(true);
        }
      }
      if (!modalOpen && !drawerOpen && osdVisible && ['ArrowLeft', 'ArrowRight', 'ArrowUp', 'ArrowDown'].includes(key)) {
        showOsd(true);
      }
    }

    if (key === 'ArrowLeft') { moveSpatialFocus('left'); return true; }
    if (key === 'ArrowRight') { moveSpatialFocus('right'); return true; }
    if (key === 'ArrowUp') { moveSpatialFocus('up'); return true; }
    if (key === 'ArrowDown') { moveSpatialFocus('down'); return true; }
    if (key === 'Enter' && document.activeElement?.classList?.contains('tv-focusable')) {
      document.activeElement.click();
      return true;
    }
    if ((key === 'Back' || key === 'Escape') && !state.playerOpen) {
      const targetNav = state.kids.enabled
        ? els.kidsNavBtn
        : document.querySelector('[data-tv-tab="home"]');
      if (targetNav) focusElement(targetNav);
      return true;
    }
    return false;
  }

  document.addEventListener('keydown', (e) => {
    const handled = handleTvKey(e.key);
    if (handled) e.preventDefault();
  });

  // Bridge for Native Android TV APK (`TvMainActivity.java`)
  window.nnTvRemoteKey = (key) => handleTvKey(key);
  // Allow double-Back on kidsRestOverlay to cleanly exit the Android TV app without unlocking Kids Mode!
  window.nnTvCanGoBack = () =>
    Boolean(els.kidsModal && !els.kidsModal.classList.contains('hidden')) ||
    !els.voiceOverlay.classList.contains('hidden') ||
    state.playerOpen ||
    !els.settingsModal.classList.contains('hidden') ||
    !els.upNextDrawer.classList.contains('hidden');

  if (!window.NNTVBridge && 'serviceWorker' in navigator) {
    navigator.serviceWorker.register('/sw.js').catch(() => {});
  }

  buildTvKeyboard();
  try {
    initTvGate().catch((err) => {
      console.error('[N&N TV] initTvGate error:', err);
      try { showTvGate(''); } catch {}
    });
  } catch (err) {
    console.error('[N&N TV] boot error:', err);
    try { showTvGate(''); } catch {}
  }
})();
