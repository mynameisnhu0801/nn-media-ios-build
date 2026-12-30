import Foundation

/// Apple Native WKContentRuleList + Early Anti-Redirect Shield + Video Ad Killer for iOS WebKit.
enum AdBlockRules {
    static let blockedDomains: [String] = [
        // Google & Major Ad Networks
        "doubleclick.net", "googlesyndication.com", "googleadservices.com",
        "google-analytics.com", "googletagmanager.com", "imasdk.googleapis.com",
        "pubads.g.doubleclick.net", "securepubads.g.doubleclick.net",
        "pagead2.googlesyndication.com", "tpc.googlesyndication.com",
        "adservice.google.com", "s0.2mdn.net", "adnxs.com", "adsrvr.org",
        "criteo.com", "criteo.net", "taboola.com", "outbrain.com", "mgid.com",
        "revcontent.com", "adskeeper.com", "bidgear.com", "scorecardresearch.com",
        "quantserve.com", "hotjar.com",
        // Vietnam Ad Networks
        "admicro.vn", "vcmedia.vn", "ants.vn", "eclick.vn", "adtima.vn",
        "polyad.net", "adtrue.com", "novanet.vn", "ambientdigital.com.vn", "blueseed.tv",
        // Popunder / Redirect / Streaming Ad Networks
        "popads.net", "popcash.net", "propellerads.com", "monetag.com",
        "hilltopads.net", "clickadu.com", "exoclick.com", "exosrv.com",
        "exdynsrv.com", "juicyads.com", "trafficjunky.com", "trafficfactory.biz",
        "adsterra.com", "highperformanceformat.com", "profitablegate.com",
        "onclickalgo.com", "acscdn.com", "pushame.com", "tsyndicate.com",
        "tsyndicate.net", "realsrv.com", "magsrv.com", "twinrdsrv.com",
        "betteradsystem.com", "ero-advertising.com", "adspyglass.com",
        "a-ads.com", "adtng.com", "adcash.com", "popunder.net",
        "zeroredirect.com", "xlirdr.com", "clksite.com", "onclickmax.com",
        "pushwelcome.com", "notix.io", "rtmark.net", "wpadmngr.com",
        "dolohen.com", "alwingulla.com", "thaudray.com", "glizauvo.net",
        "vaugroar.com", "whourray.com", "inpagepush.com", "galaksion.com",
        // Adult Cam Popups
        "stripchat.com", "chaturbate.com", "bongacams.com", "livejasmin.com",
        "cam4.com", "xhamsterlive.com", "myfreecams.com", "jerkmate.com",
        // Gambling / Betting Redirects & Banners
        "1xbet.com", "kubet.com", "kubet77.com", "jun88.com", "hi88.com",
        "789bet.com", "shbet.com", "f8bet.com", "9bet.com", "tx88.com",
        "8xbet.com", "fun88.com", "w88.com", "fb88.com", "m88.com",
        "bk8.com", "v9bet.com", "188bet.com", "bet365.com", "dabet.com",
        "sin88.com", "red88.com", "uk88.com", "nbet.com", "sv88.com",
        "debet.com", "zbet.com", "five88.com", "new88.com", "mb66.com",
        "ok9.com", "78win.com", "qq88.com", "alo789.com", "vn88.com",
        "ae888.com", "sv388.com", "s666.com", "mu88.com", "qh88.com",
        "tk88.com", "hb88.com", "k8cc.com", "u888.com", "j88.com",
        "ww88.com", "abc8.com", "88clb.com", "king88.com", "bet88.com",
        "23win.com", "69vn.com", "789p.com", "good88.com", "win55.com",
        "33win.com", "99ok.com", "ok365.com", "kuwin.com", "vipwin.com",
        "123b.com", "bong88.com", "ee88.com", "vz99.com", "vwin.com",
        "sunwin.com", "go88.com", "hitclub.com", "rikvip.com", "b52.club",
        "789club.com", "iwin.club", "manclub.com", "yo88.com", "gemwin.com",
        "vip79.com", "nohu.com", "stake.com", "bc.game", "melbet.com"
    ]

    private static let blockedUrlTokens: [String] = [
        "/pagead/", "/popunder", "vast.xml", "/vast/", "/vast?", "vpaid",
        "ima3.js", "/preroll", "/midroll", "/adserver", "/afu.php",
        "ads_vast", "ad_tag=", "zoneid=", "clickid=", "/pop.js", "/pops.js",
        "/popjs/", "adblock_detect", "doubleclick", "googlesyndication",
        "exoclick", "juicyads", "tsyndicate", "realsrv", "magsrv",
        "/ad-site", "/ad-video", "/video-ad", "/ads-video", "tiktokcdn.top/ad"
    ]

    private static let bettingHostTokens: [String] = [
        "kubet", "jun88", "hi88", "789bet", "shbet", "f8bet", "9bet",
        "tx88", "8xbet", "fun88", "fb88", "188bet", "dabet", "sin88",
        "red88", "uk88", "sv88", "debet", "zbet", "five88", "new88",
        "mb66", "78win", "qq88", "alo789", "ae888", "sv388", "s666",
        "mu88", "qh88", "tk88", "hb88", "u888", "ww88", "abc8",
        "88clb", "king88", "bet88", "23win", "69vn", "789p", "good88",
        "win55", "33win", "99ok", "ok365", "kuwin", "vipwin", "bong88",
        "sunwin", "go88", "hitclub", "rikvip", "789club", "manclub",
        "yo88", "gemwin", "vip79", "nohu", "stripchat", "chaturbate",
        "bongacams", "livejasmin", "jerkmate", "popads", "popcash",
        "propellerads", "monetag", "adsterra", "clickadu", "hilltopads"
    ]

    private static let trustedSearchOrPortalDomains: [String] = [
        "coccoc.com", "google.com", "google.com.vn", "bing.com",
        "duckduckgo.com", "sys.id.vn", "vnexpress.net", "wikipedia.org",
        "reddit.com", "github.com", "apple.com", "icloud.com",
        "facebook.com", "youtube.com", "youtu.be", "zalo.me"
    ]

    static func shouldBlock(host: String) -> Bool {
        let lower = host.lowercased()
        if blockedDomains.contains(where: { lower == $0 || lower.hasSuffix("." + $0) }) {
            return true
        }
        return bettingHostTokens.contains(where: { lower.contains($0) })
    }

    static func shouldBlock(urlString: String) -> Bool {
        guard let url = URL(string: urlString) else { return false }
        if let host = url.host, shouldBlock(host: host) {
            return true
        }
        let lower = urlString.lowercased()
        return blockedUrlTokens.contains(where: { lower.contains($0) })
    }

    private static let redirectHintTokens: [String] = [
        "click_id=", "clickid=", "subid=", "zoneid=", "aff_id=", "affid=",
        "offer_id=", "banner_id=", "utm_source=pop", "/afu.php", "popunder",
        "/go/", "/out/", "/click/", "/track/", "/redirect", "/visit/", "/aff/",
        "s.shopee.vn", "shp.ee", "s.lazada.vn", "tiktokcdn.top/ad", "bit.ly/", "tinyurl.com/"
    ]

    static func isSuspiciousAdRedirect(urlString: String) -> Bool {
        if shouldBlock(urlString: urlString) { return true }
        if let host = URL(string: urlString)?.host, isTrustedSearchOrPortal(host: host) {
            return false
        }
        let lower = urlString.lowercased()
        return redirectHintTokens.contains(where: { lower.contains($0) })
    }

    static func isTrustedSearchOrPortal(host: String?) -> Bool {
        guard let h = host?.lowercased(), !h.isEmpty else { return false }
        return trustedSearchOrPortalDomains.contains { h == $0 || h.hasSuffix("." + $0) }
    }

    static func baseDomain(_ host: String?) -> String {
        guard let h = host?.lowercased(), !h.isEmpty else { return "" }
        let parts = h.split(separator: ".")
        if parts.count >= 2 {
            let lastTwo = parts.suffix(2).joined(separator: ".")
            if parts.count >= 3 && (lastTwo == "com.vn" || lastTwo == "net.vn" || lastTwo == "org.vn" || lastTwo == "id.vn" || lastTwo == "co.uk" || lastTwo == "co.jp") {
                return parts.suffix(3).joined(separator: ".")
            }
            return lastTwo
        }
        return h
    }

    static func isSameSite(_ hostA: String?, _ hostB: String?) -> Bool {
        let a = baseDomain(hostA)
        let b = baseDomain(hostB)
        return !a.isEmpty && a == b
    }

    /// Compiled directly into WebKit's native C++ Content Blocker engine (0ms overhead).
    static var contentRuleListJSON: String {
        var rules: [[String: Any]] = blockedDomains.map { domain in
            let escaped = domain.replacingOccurrences(of: ".", with: "\\.")
            return [
                "trigger": ["url-filter": "^https?://([a-z0-9-]+\\.)*\(escaped)/"],
                "action": ["type": "block"]
            ]
        }
        let patternFilters = [
            "vast\\.xml", "/vast/", "/vpaid", "ima3\\.js", "/popunder",
            "/preroll", "/midroll", "/adserver", "/pagead/", "/afu\\.php",
            "ads_vast", "ad_tag="
        ]
        for pat in patternFilters {
            rules.append([
                "trigger": ["url-filter": pat],
                "action": ["type": "block"]
            ])
        }
        rules.append([
            "trigger": ["url-filter": ".*"],
            "action": [
                "type": "css-display-none",
                "selector": "ins.adsbygoogle, [id*='google_ads'], [class*='floating-ad'], [class*='sticky-ad'], [class*='popup-ad'], [class*='banner-ad'], [class*='catfish'], [id*='catfish'], [class*='vast-blocker'], [class*='vjs-ad-overlay'], [class*='jw-ad'], .video-ads, .ytp-ad-module, .ad-container, .ad-overlay, #ad-overlay, .popup-banner, .modal-ads, .banner-qc, .qc-banner, .quangcao, .quang-cao, #quangcao, .pc-ads, .mb-ads, .mobile-ads, .top-ads, .bottom-ads, .under-player-ads, .above-player-ads, .balloon-ad, [class*='float-ad'], [id*='popup_ad']"
            ]
        ])
        if let data = try? JSONSerialization.data(withJSONObject: rules),
           let json = String(data: data, encoding: .utf8) {
            return json
        }
        return "[]"
    }

    /// Injected at .atDocumentStart (BEFORE page scripts execute) to kill popunders,
    /// synthetic redirect clicks, and VAST/VPAID video ad requests at the root.
    static func earlyShieldScript(adblock: Bool) -> String {
        guard adblock else { return "" }
        return """
        (function(){
          if(window.__NN_EARLY_SHIELD) return;
          window.__NN_EARLY_SHIELD = true;
          var AD_URL_RX = /(doubleclick|googlesyndication|imasdk|popads|popcash|propellerads|monetag|adsterra|exoclick|exosrv|exdynsrv|juicyads|tsyndicate|realsrv|magsrv|twinrdsrv|adspyglass|admicro|adtima|vast\\.xml|\\/vast\\/|\\/vast\\?|vpaid|ima3\\.js|\\/popunder|\\/preroll|\\/midroll|\\/postroll|\\/adserver|\\/afu\\.php|\\/ad-site|\\/ad-video|\\/video-ad|\\/ad_video|\\/ads\\/|\\/adv\\/|\\/adcdn|ad-cdn|ads-cdn|commercial|promo[-_]?vid|sponsor|tiktokcdn\\.top\\/ad|zoneid=|clickid=|affid=|subid=|9bet|tx88|8xbet|kubet|fun88|w88|fb88|jun88|hi88|789bet|shbet|f8bet|sunwin|go88|hitclub|rikvip|b52|789club|new88|mb66|ok9|78win|qq88|alo789|ae888|sv388|s666|mu88|qh88|tk88|hb88|uu88|u888|ww88|abc8|88clb|king88|bet88|23win|69vn|789p|good88|win55|33win|99ok|ok365|kuwin|vipwin|bong88|vn88|stripchat|chaturbate|bongacams|livejasmin|jerkmate)/i;
          var MEDIA_STREAM_RX = /(\\.(m3u8|mpd)(\\?|#|$)|playlist\\.m3u8|index\\.m3u8|master\\.m3u8)/i;
          var MEDIA_FILE_RX = /\\.(m3u8|mp4|webm|mpd|m4v)(\\?|#|$)/i;
          var seenMedia = {};
          var isTopFrame = (function(){ try { return window === window.top; } catch(e) { return false; } })();

          if (isTopFrame) {
            try {
              window.webkit.messageHandlers.nnBridge.postMessage({ type: 'clear_media', url: location.href });
            } catch(e) {}
            var lastLocHref = location.href.split('#')[0];
            function notifySpaNav(){
              try {
                var nowHref = location.href.split('#')[0];
                if (nowHref !== lastLocHref) {
                  lastLocHref = nowHref;
                  seenMedia = {};
                  window.webkit.messageHandlers.nnBridge.postMessage({ type: 'clear_media', url: location.href });
                }
              } catch(e) {}
            }
            ['pushState','replaceState'].forEach(function(fn){
              var orig = history[fn];
              if (orig) {
                history[fn] = function(){
                  var res = orig.apply(this, arguments);
                  notifySpaNav();
                  return res;
                };
              }
            });
            window.addEventListener('popstate', notifySpaNav);
          }

          function isAdFrameContext(){
            try {
              if (!isTopFrame) {
                if (AD_URL_RX.test(location.href || '') || AD_URL_RX.test(document.referrer || '')) return true;
                if (window.innerWidth > 0 && window.innerWidth < 210) return true;
                if (window.innerHeight > 0 && window.innerHeight < 120) return true;
              }
            } catch(e) {}
            return false;
          }

          function isAdVideoElement(v){
            try {
              if (!v) return false;
              if (v.closest && (v.closest('a[href]') || v.closest('.ad-showing,.vjs-ad-playing,.jw-flag-ads,.ima-ad-container,[class*="vast-ad"],[class*="preroll"],[class*="ad-container"],[class*="ad-overlay"],[class*="banner"],[class*="quangcao"],[class*="promo"]'))) return true;
              var cur = v;
              for (var d = 0; d < 4 && cur; d++) {
                var ic = (String(cur.id || '') + ' ' + String(cur.className || ''));
                if (/(^|[-_\\s])(ad|ads|adv|banner|sponsor|promo|preroll|midroll|vast|vpaid|popup|catfish|qc|quangcao)([-_\\s]|$)/i.test(ic)) return true;
                cur = cur.parentElement;
              }
              var r = v.getBoundingClientRect ? v.getBoundingClientRect() : null;
              if (r && r.width > 0 && r.height > 0 && (r.width < 200 || r.height < 110)) return true;
              if (v.loop && v.muted && isFinite(v.duration) && v.duration > 0 && v.duration < 60) return true;
            } catch(e) {}
            return false;
          }

          function reportMedia(rawUrl, kindHint, fromNetworkOnly){
            try {
              if (!rawUrl || typeof rawUrl !== 'string') return;
              if (rawUrl.indexOf('blob:') === 0 || rawUrl.indexOf('data:') === 0) return;
              if (isAdFrameContext()) return;
              var abs = new URL(rawUrl, location.href).href;
              if (!/^https?:\\/\\//i.test(abs)) return;
              if (AD_URL_RX.test(abs)) return;
              if (fromNetworkOnly ? !MEDIA_STREAM_RX.test(abs) : !MEDIA_FILE_RX.test(abs)) return;
              if (seenMedia[abs]) return;
              seenMedia[abs] = true;
              var isHls = /\\.m3u8/i.test(abs);
              var isMpd = /\\.mpd/i.test(abs);
              var tag = isHls ? 'HLS' : (isMpd ? 'DASH' : (kindHint || 'MP4'));
              var host = location.hostname || 'Video';
              var title = (document.title && document.title.length > 2) ? document.title : host;
              window.webkit.messageHandlers.nnBridge.postMessage({
                type: 'media_found',
                url: abs,
                referer: location.href,
                label: '[' + tag + '] ' + title
              });
            } catch(e) {}
          }
          function notifyBlocked(reason){
            // Silent real blocking (no UI counter spam)
          }
          // 1. Neutralize window.open popups/popunders (allow trusted search engines to navigate cleanly!)
          var fakeWin = { closed: false, focus: function(){}, blur: function(){}, close: function(){}, postMessage: function(){}, location: { href: 'about:blank', replace: function(){} } };
          var IS_SEARCH_HOST = /(^|\\.)(coccoc\\.com|google\\.com|google\\.com\\.vn|bing\\.com|duckduckgo\\.com)$/i.test(location.hostname || '');
          function safeWindowOpen(u){
            try {
              if (IS_SEARCH_HOST && typeof u === 'string' && /^https?:\\/\\//i.test(u) && !AD_URL_RX.test(u)) {
                location.href = u;
                return window;
              }
            } catch(e) {}
            notifyBlocked('popup');
            return fakeWin;
          }
          try {
            Object.defineProperty(window, 'open', {
              configurable: true,
              writable: true,
              value: safeWindowOpen
            });
          } catch(e) {
            window.open = safeWindowOpen;
          }

          // 2. Block synthetic cross-origin <a target="_blank">.click() popunders
          try {
            var origAnchorClick = HTMLAnchorElement.prototype.click;
            HTMLAnchorElement.prototype.click = function(){
              try {
                var href = this.getAttribute('href') || this.href || '';
                var target = (this.getAttribute('target') || '').toLowerCase();
                var attached = document.documentElement && document.documentElement.contains(this);
                if (href && (AD_URL_RX.test(href) || (!attached && target === '_blank'))) {
                  notifyBlocked('redirect');
                  return;
                }
                if (href && target === '_blank') {
                  var dest = new URL(href, location.href);
                  if (dest.hostname && dest.hostname !== location.hostname && !/(coccoc|google|bing|duckduckgo|sys\\.id\\.vn)/i.test(location.hostname)) {
                    notifyBlocked('redirect');
                    return;
                  }
                }
              } catch(e) {}
              return origAnchorClick.apply(this, arguments);
            };
          } catch(e) {}

          // 2b. Track genuine user taps on visible non-ad links & neutralize <meta http-equiv="refresh"> ad redirects
          try {
            document.addEventListener('touchend', function(ev){
              try {
                var a = ev.target && ev.target.closest ? ev.target.closest('a[href]') : null;
                if (!a) return;
                var href = a.getAttribute('href') || '';
                if (!href || href.startsWith('#') || href.startsWith('javascript:')) return;
                if (AD_URL_RX.test(href)) return;
                var cs = getComputedStyle(a);
                if (parseFloat(cs.opacity) < 0.08) return;
                var u = new URL(href, location.href);
                if (u.hostname) {
                  window.webkit.messageHandlers.nnBridge.postMessage({ type: 'user_link_tap', host: u.hostname });
                }
              } catch(e) {}
            }, true);
            function stripMetaRefresh(){
              try {
                document.querySelectorAll('meta[http-equiv="refresh" i]').forEach(function(m){
                  var c = m.getAttribute('content') || '';
                  if (/url=/i.test(c)) m.remove();
                });
              } catch(e) {}
            }
            document.addEventListener('DOMContentLoaded', stripMetaRefresh);
            setTimeout(stripMetaRefresh, 300);
          } catch(e) {}

          // 3. Block VAST/VPAID/Ad network fetches & XHR + Sniff real video streams inside all iframes!
          try {
            var origFetch = window.fetch;
            if (origFetch) {
              window.fetch = function(input){
                try {
                  var u = (typeof input === 'string') ? input : (input && input.url ? input.url : '');
                  if (u && AD_URL_RX.test(u)) {
                    notifyBlocked('vast');
                    return Promise.resolve(new Response('', { status: 204 }));
                  }
                  if (u) reportMedia(u, 'Stream', true);
                } catch(e) {}
                return origFetch.apply(this, arguments);
              };
            }
            var origXhrOpen = XMLHttpRequest.prototype.open;
            XMLHttpRequest.prototype.open = function(method, url){
              try {
                var u = url ? String(url) : '';
                if (u && AD_URL_RX.test(u)) {
                  this.__nnBlocked = true;
                  notifyBlocked('vast');
                } else if (u) {
                  reportMedia(u, 'Stream', true);
                }
              } catch(e) {}
              return origXhrOpen.apply(this, arguments);
            };
            var origXhrSend = XMLHttpRequest.prototype.send;
            XMLHttpRequest.prototype.send = function(){
              if (this.__nnBlocked) {
                try { this.abort(); } catch(e) {}
                return;
              }
              return origXhrSend.apply(this, arguments);
            };
          } catch(e) {}
          // 4. Sniff ONLY real visible <video> elements dynamically (skip ad slots!)
          function scanFrameVideos(){
            try {
              document.querySelectorAll('video').forEach(function(v){
                if (isAdVideoElement(v)) return;
                var s = v.getAttribute('src') || v.currentSrc || '';
                if (!s) {
                  var srcEl = v.querySelector('source[src]');
                  if (srcEl) s = srcEl.getAttribute('src') || '';
                }
                if (s) reportMedia(s, 'MP4', false);
              });
            } catch(e) {}
          }
          document.addEventListener('loadedmetadata', scanFrameVideos, true);
          document.addEventListener('play', scanFrameVideos, true);
          setInterval(function(){ if (!document.hidden) scanFrameVideos(); }, 4000);
        })();
        """
    }

    /// Injected at .atDocumentEnd: Cosmetic AdBlocker + Floating Banner Killer +
    /// Video Pre-roll/Mid-roll Auto-Skip + Click-Hijack Overlay Remover + Dark Web + Media Sniffer.
    static func userScript(adblock: Bool, darkWeb: Bool) -> String {
        return """
        (function(){
          if(window.__NN_IOS_INIT){window.__nnSetDarkWeb&&window.__nnSetDarkWeb(\(darkWeb));return;}
          window.__NN_IOS_INIT=true;
          window.__nnSetDarkWeb=function(on){
            var el=document.getElementById('__nn_dark_css');
            if(on){
              if(!el){
                el=document.createElement('style');el.id='__nn_dark_css';
                el.textContent='html{filter:invert(0.92) hue-rotate(180deg)!important;background:#111!important;}img,video,picture,canvas,iframe{filter:invert(1) hue-rotate(180deg)!important;}';
                (document.head||document.documentElement).appendChild(el);
              }
            }else if(el){el.remove();}
          };
          window.__nnSetDarkWeb(\(darkWeb));
          var ADBLOCK=\(adblock);
          if(ADBLOCK){
            var st=document.createElement('style');st.id='__nn_ad_css';
            st.textContent='ins.adsbygoogle,[id*="google_ads"],[class*="floating-ad"],[class*="sticky-ad"],[class*="popup-ad"],[class*="banner-ad"],[class*="catfish"],[id*="catfish"],.banner-qc,.qc-banner,.quangcao,.quang-cao,#quangcao,.pc-ads,.mb-ads,.mobile-ads,.top-ads,.bottom-ads,.under-player-ads,.above-player-ads,.balloon-ad,.popup-banner,.modal-ads,[class*="float-ad"],[id*="popup_ad"],[class*="vast-blocker"],.video-ads,.ad-overlay,#ad-overlay{display:none!important;visibility:hidden!important;height:0!important;max-height:0!important;overflow:hidden!important;pointer-events:none!important;}';
            (document.head||document.documentElement).appendChild(st);

            var AD_RX=/(doubleclick|googlesyndication|imasdk|popads|popcash|propellerads|monetag|adsterra|exoclick|exosrv|exdynsrv|juicyads|tsyndicate|realsrv|magsrv|admicro|adtima|9bet|tx88|8xbet|kubet|fun88|w88|fb88|jun88|hi88|789bet|shbet|f8bet|sunwin|go88|hitclub|rikvip|b52|789club|new88|mb66|ok9|78win|qq88|alo789|ae888|sv388|s666|mu88|qh88|tk88|hb88|u888|ww88|abc8|88clb|king88|bet88|23win|69vn|789p|good88|win55|33win|99ok|ok365|kuwin|vipwin|bong88|stripchat|chaturbate|bongacams|livejasmin|jerkmate)/i;
            var AD_IMG_RX=/(\\.gif(\\?|#|$)|banner|quangcao|qc[-_]|khuyen[-_]?mai|nhacai|bet88|8xbet|kubet|jun88|hi88|789bet|shbet|f8bet|9bet|tx88|sunwin|go88|hitclub|rikvip|b52|ok9|mb66|new88|ww88|u888|abc8|88clb|33win|99ok)/i;
            var SKIP_SEL='.ytp-ad-skip-button,.ytp-ad-skip-button-modern,.videoAdUiSkipButton,.vast-skip-button,.jw-skip,.vjs-skip-button,[class*="skip-ad"],[class*="skipAd"],[class*="ad-skip"],[id*="skip_ad"],[id*="skip-ad"]';

            function hideEl(el){
              if(!el || el.dataset && el.dataset.nnHid==='1') return;
              try { if(el.dataset) el.dataset.nnHid='1'; } catch(e){}
              el.style.setProperty('display','none','important');
              el.style.setProperty('visibility','hidden','important');
              el.style.setProperty('pointer-events','none','important');
            }

            // Intercept click-hijacking cross-origin links wrapping video players
            document.addEventListener('click', function(ev){
              try {
                var a = ev.target && ev.target.closest ? ev.target.closest('a[href]') : null;
                if (!a) return;
                var href = a.getAttribute('href') || '';
                if (!href || href.startsWith('#') || href.startsWith('javascript:')) return;
                if (AD_RX.test(href)) {
                  ev.preventDefault(); ev.stopPropagation(); ev.stopImmediatePropagation();
                  hideEl(a);
                  return;
                }
                var cs = getComputedStyle(a);
                if (parseFloat(cs.opacity) < 0.08 && (cs.position === 'fixed' || cs.position === 'absolute')) {
                  ev.preventDefault(); ev.stopPropagation(); ev.stopImmediatePropagation();
                  hideEl(a);
                }
              } catch(e) {}
            }, true);

            function skipVideoAds(){
              try {
                document.querySelectorAll(SKIP_SEL).forEach(function(btn){
                  try { btn.click(); } catch(e) {}
                });
                var adContainer = document.querySelector('.ad-showing,.vjs-ad-playing,.jw-state-playing.jw-flag-ads,.ima-ad-container,[class*="vast-ad"],[class*="preroll"]');
                if (adContainer) {
                  adContainer.querySelectorAll('video').forEach(function(v){
                    try {
                      v.muted = true;
                      if (isFinite(v.duration) && v.duration > 0 && v.duration < 120) {
                        v.currentTime = v.duration - 0.05;
                      }
                    } catch(e) {}
                  });
                }
              } catch(e) {}
            }

            function isExternalHost(href){
              try {
                if(!href || href.startsWith('#') || href.startsWith('javascript:') || href.startsWith('/')) return false;
                var u = new URL(href, location.href);
                if(!u.hostname) return false;
                return u.hostname.replace(/^www\\./,'') !== location.hostname.replace(/^www\\./,'');
              } catch(e) { return false; }
            }

            function cleanAds(){
              try{
                var host = (location.hostname || '').toLowerCase();
                var isTrusted = /(^|\\.)(coccoc\\.com|google\\.com|google\\.com\\.vn|bing\\.com|duckduckgo\\.com|medium\\.com|vnexpress\\.net|wikipedia\\.org|github\\.com|reddit\\.com|facebook\\.com|youtube\\.com|apple\\.com|sys\\.id\\.vn)$/i.test(host);

                // 1. Kill explicit ad/gambling links & GIF betting banners (never touch real navigation or content!)
                document.querySelectorAll('a[href]').forEach(function(a){
                  if(a.dataset && a.dataset.nnHid==='1') return;
                  if(a.closest && a.closest('header,nav,main article')) return;
                  if(a.querySelector('video,nav,header,input')) return;
                  var href=a.getAttribute('href')||'';
                  if(AD_RX.test(href)){
                    hideEl(a);
                    return;
                  }
                  if(!isTrusted){
                    var img=a.querySelector('img');
                    if(img && isExternalHost(href)){
                      var src=img.getAttribute('src')||img.getAttribute('data-src')||img.currentSrc||'';
                      if(AD_IMG_RX.test(src)){
                        hideEl(a);
                        var p=a.parentElement;
                        if(p && p.tagName==='DIV' && !p.querySelector('video,nav,header,input,article,main') && (p.textContent||'').trim().length<24 && p.children.length<=2){
                          hideEl(p);
                        }
                      }
                    }
                  }
                });

                // 2. Kill ONLY verified ad iframes & fixed/sticky ad overlays (never hide real site headers, navbars, or modals!)
                var STRICT_AD_CLS_RX=/(^|[-_\\s])(ad[-_]?banner|ads[-_]?box|floating[-_]?ad|sticky[-_]?ad|popup[-_]?ad|catfish|balloon[-_]?ad|banner[-_]?qc|qc[-_]?banner|quangcao|quang[-_]?cao|modal[-_]?ad|vast[-_]?blocker)([-_\\s]|$)/i;
                document.querySelectorAll('iframe,div,aside').forEach(function(el){
                  if(el.dataset && el.dataset.nnHid==='1') return;
                  if(el.tagName==='IFRAME'){
                    var src=el.getAttribute('src')||'';
                    if(src && AD_RX.test(src)){ hideEl(el); }
                    return;
                  }
                  if(isTrusted) return;
                  var role=(el.getAttribute('role')||'').toLowerCase();
                  if(role==='navigation'||role==='banner'||role==='dialog'||role==='main') return;
                  if(el.closest && el.closest('header,nav,main,article,footer')) return;
                  if(el.querySelector('video,nav,header,input,form,article,main')) return;
                  var cs=getComputedStyle(el);
                  if(cs.display==='none' || (cs.position!=='fixed' && cs.position!=='sticky')) return;
                  var idCls=(String(el.id||'')+' '+String(el.className||''));
                  var hasAd=STRICT_AD_CLS_RX.test(idCls);
                  if(!hasAd){
                    var links=el.querySelectorAll('a[href],iframe[src]');
                    for(var i=0;i<links.length;i++){
                      if(AD_RX.test(links[i].getAttribute('href')||links[i].getAttribute('src')||'')){ hasAd=true; break; }
                    }
                  }
                  if(!hasAd){
                    var imgs=el.querySelectorAll('img');
                    for(var j=0;j<imgs.length;j++){
                      if(AD_IMG_RX.test(imgs[j].getAttribute('src')||imgs[j].getAttribute('data-src')||'')){ hasAd=true; break; }
                    }
                  }
                  if(hasAd){
                    var closeTrigger=el.querySelector('[class*="close"],[id*="close"],[onclick*="close"]');
                    if(closeTrigger && /^(x|×|✕|✖|đóng|tắt|close)$/i.test((closeTrigger.textContent||'').trim())){
                      try{ closeTrigger.click(); }catch(e){}
                    }
                    hideEl(el);
                  }
                });

                // 3. Remove transparent click-hijack overlays sitting on top of <video>
                var vids=document.querySelectorAll('video');
                if(vids.length && !isTrusted){
                  var vr=vids[0].getBoundingClientRect();
                  document.querySelectorAll('a,div').forEach(function(el){
                    if((el.dataset && el.dataset.nnHid==='1') || el.contains(vids[0]))return;
                    var cs=getComputedStyle(el);
                    var z=parseInt(cs.zIndex,10)||0;
                    if((cs.position==='fixed'||cs.position==='absolute')&&z>=5&&(parseFloat(cs.opacity)<0.08||(cs.backgroundColor==='rgba(0, 0, 0, 0)'&&(el.textContent||'').trim()===''&&!el.querySelector('svg,button,input')))){
                      var r=el.getBoundingClientRect();
                      if(r.width>100&&r.height>80&&r.left<=vr.right&&r.right>=vr.left&&r.top<=vr.bottom&&r.bottom>=vr.top){
                        hideEl(el);
                      }
                    }
                  });
                }
                skipVideoAds();
              }catch(e){}
            }
            cleanAds();setTimeout(cleanAds,400);setTimeout(cleanAds,1200);setTimeout(cleanAds,2500);
            setInterval(function(){if(!document.hidden)skipVideoAds();}, 2000);
            if(typeof MutationObserver==='function'&&document.body){
              var tmr=null;
              new MutationObserver(function(){
                if(document.hidden||tmr)return;
                tmr=setTimeout(function(){tmr=null;if(!document.hidden)cleanAds();},700);
              }).observe(document.body,{childList:true,subtree:true});
            }
          }
          function scanV(){
            try{
              var BAD_AD=/(doubleclick|googlesyndication|imasdk|vast|vpaid|ad-site|ad-video|video-ad|ad_video|\\/ads\\/|\\/adv\\/|preroll|midroll|postroll|commercial|banner|promo|sponsor|tiktokcdn\\.top\\/ad|exoclick|juicyads|tsyndicate|realsrv|magsrv|adsterra|propellerads|monetag|popads|popcash|9bet|tx88|8xbet|kubet|jun88|hi88|789bet|shbet|f8bet|sunwin|go88|hitclub|rikvip|b52|new88|mb66|ok9|78win|qq88|abc8|88clb|uu88|king88|bet88)/i;
              document.querySelectorAll('video').forEach(function(v){
                if(v.closest && (v.closest('a[href]') || v.closest('.ad-showing,.vjs-ad-playing,.jw-flag-ads,.ima-ad-container,[class*="vast-ad"],[class*="preroll"],[class*="ad-container"],[class*="banner"],[class*="quangcao"],[class*="promo"]'))) return;
                var r=v.getBoundingClientRect();
                if(r && r.width>0 && r.height>0 && (r.width<200 || r.height<110)) return;
                if(v.loop && v.muted && isFinite(v.duration) && v.duration>0 && v.duration<60) return;
                var s=v.getAttribute('src')||v.currentSrc||(v.querySelector('source[src]')&&v.querySelector('source[src]').getAttribute('src'))||'';
                if(s&&/^https?:\\/\\//i.test(s)&&!BAD_AD.test(s)){
                  window.webkit.messageHandlers.nnBridge.postMessage({type:'media_found',url:s,referer:location.href,label:'[MP4] '+(document.title||location.hostname||'Video')});
                }
              });
            }catch(e){}
          }
          scanV();setTimeout(scanV,2000);

          // 5. 100% Cốc Cốc Gesture Controller (Document Capture-Phase + Native iOS Brightness/Volume/HUD + Inline Enforcement)
          (function initCocCocVideoGestures(){
            var activeV=null, sx=0, sy=0, mode=null, startT=0, lastTapTs=0, lastTapX=0, moved=false, touchRect=null;
            function fmtT(s){
              if(!isFinite(s)||s<0)return '00:00';
              var t=Math.floor(s), h=Math.floor(t/3600), m=Math.floor((t%3600)/60), sc=t%60;
              return (h>0?(h+':'):'')+(m<10?'0':'')+m+':'+(sc<10?'0':'')+sc;
            }
            function enforceInline(){
              document.querySelectorAll('video').forEach(function(v){
                try {
                  if (!v.playsInline) {
                    v.playsInline = true;
                    v.setAttribute('playsinline', '');
                    v.setAttribute('webkit-playsinline', '');
                  }
                } catch(e){}
              });
            }
            enforceInline();
            setInterval(function(){if(!document.hidden)enforceInline();}, 2500);

            function findVideoAt(x, y){
              var vids = document.querySelectorAll('video');
              for (var i = 0; i < vids.length; i++) {
                var v = vids[i];
                var r = v.getBoundingClientRect();
                if (r.width >= 140 && r.height >= 90 && x >= r.left - 12 && x <= r.right + 12 && y >= r.top - 12 && y <= r.bottom + 12) {
                  return { v: v, r: r };
                }
              }
              return null;
            }

            function postNative(payload){
              try { window.webkit.messageHandlers.nnBridge.postMessage(payload); } catch(e) {}
            }

            document.addEventListener('touchstart', function(ev){
              if (!ev.touches || ev.touches.length !== 1) return;
              var el = ev.target;
              if (el && el.closest && el.closest('button,a[href],input,select,.vjs-control-bar,.vjs-progress-control,.jw-controlbar,.jw-slider-time,.plyr__controls,.art-bottom,.dplayer-bar-wrap,[role="slider"]')) {
                activeV = null;
                return;
              }
              var t = ev.touches[0];
              var hit = findVideoAt(t.clientX, t.clientY);
              if (!hit) { activeV = null; return; }
              activeV = hit.v;
              touchRect = hit.r;
              sx = t.clientX; sy = t.clientY; mode = null; moved = false;
              startT = isFinite(activeV.currentTime) ? activeV.currentTime : 0;
              postNative({ type: 'cc_gesture_start' });
            }, { passive: true, capture: true });

            document.addEventListener('touchmove', function(ev){
              if (!activeV || !ev.touches || ev.touches.length !== 1) return;
              var r = touchRect || activeV.getBoundingClientRect();
              if (!r || r.width < 140 || r.height < 90) return;
              var t = ev.touches[0];
              var dx = t.clientX - sx, dy = t.clientY - sy;
              if (!mode) {
                if (Math.max(Math.abs(dx), Math.abs(dy)) < 12) return;
                var relX = (sx - r.left) / r.width, relY = (sy - r.top) / r.height;
                if (Math.abs(dx) > Math.abs(dy) || (relY > 0.72 && Math.abs(dx) > 8)) {
                  mode = 'seek';
                } else if (relX < 0.48) {
                  mode = 'bri';
                } else {
                  mode = 'vol';
                }
              }
              moved = true;
              ev.preventDefault();
              if (mode === 'bri') {
                postNative({ type: 'cc_brightness_delta', delta: -dy / (r.height * 0.65) });
              } else if (mode === 'vol') {
                postNative({ type: 'cc_volume_delta', delta: -dy / (r.height * 0.65) });
              } else if (mode === 'seek') {
                var dur = isFinite(activeV.duration) && activeV.duration > 0 ? activeV.duration : 3600;
                var span = Math.min(120, Math.max(30, dur * 0.35));
                var nt = Math.max(0, Math.min(dur, startT + (dx / r.width) * span));
                try { activeV.currentTime = nt; } catch(e) {}
                var diff = Math.round(nt - startT);
                postNative({
                  type: 'cc_hud_show',
                  icon: diff >= 0 ? 'ff' : 'rw',
                  text: (diff >= 0 ? '+' : '') + diff + 's • ' + fmtT(nt) + ' / ' + fmtT(dur),
                  progress: dur > 0 ? (nt / dur) : 0
                });
              }
            }, { passive: false, capture: true });

            document.addEventListener('touchend', function(ev){
              if (!activeV) return;
              var v = activeV;
              var r = touchRect || v.getBoundingClientRect();
              var wasMoved = moved;
              activeV = null; mode = null; moved = false;
              if (wasMoved) {
                postNative({ type: 'cc_hud_hide' });
                return;
              }
              var now = Date.now();
              var ct = (ev.changedTouches && ev.changedTouches[0]) ? ev.changedTouches[0].clientX : sx;
              if (now - lastTapTs < 320 && Math.abs(ct - lastTapX) < 80) {
                lastTapTs = 0;
                var ratio = (ct - r.left) / Math.max(r.width, 1);
                var dur = isFinite(v.duration) && v.duration > 0 ? v.duration : 99999;
                if (ratio < 0.38) {
                  v.currentTime = Math.max(0, (v.currentTime || 0) - 10);
                  postNative({ type: 'cc_hud_flash', icon: 'rw', text: '-10s' });
                } else if (ratio > 0.62) {
                  v.currentTime = Math.min(dur, (v.currentTime || 0) + 10);
                  postNative({ type: 'cc_hud_flash', icon: 'ff', text: '+10s' });
                } else {
                  if (v.paused) { v.play().catch(function(){}); postNative({ type: 'cc_hud_flash', icon: 'play', text: 'Phát' }); }
                  else { v.pause(); postNative({ type: 'cc_hud_flash', icon: 'pause', text: 'Tạm dừng' }); }
                }
              } else {
                lastTapTs = now; lastTapX = ct;
              }
            }, { passive: true, capture: true });

            // Sync Web Video Fullscreen state to Native iOS (hides Status Bar / Battery / Signal + rotates to Landscape even with Portrait Lock!)
            var lastFsState = false;
            function checkFsState(){
              try {
                var fsEl = document.fullscreenElement || document.webkitFullscreenElement || document.querySelector('.vjs-fullscreen,.jw-flag-fullscreen,.plyr--fullscreen-active,.dplayer-fulled,.art-fullscreen,.ytp-fullscreen');
                var isFs = Boolean(fsEl);
                if (isFs === lastFsState) return;
                lastFsState = isFs;
                var isVert = false;
                if (isFs) {
                  var v = (fsEl && fsEl.tagName === 'VIDEO') ? fsEl : ((fsEl && fsEl.querySelector && fsEl.querySelector('video')) || document.querySelector('video'));
                  if (v && v.videoHeight > 0 && v.videoWidth > 0 && v.videoHeight > v.videoWidth * 1.15) isVert = true;
                }
                postNative({ type: 'cc_fullscreen_change', active: isFs, vertical: isVert });
              } catch(e) {}
            }
            document.addEventListener('fullscreenchange', checkFsState, true);
            document.addEventListener('webkitfullscreenchange', checkFsState, true);
            document.addEventListener('webkitbeginfullscreen', function(ev){
              lastFsState = true;
              var v = ev.target;
              var isVert = (v && v.videoHeight > 0 && v.videoWidth > 0 && v.videoHeight > v.videoWidth * 1.15);
              postNative({ type: 'cc_fullscreen_change', active: true, vertical: isVert });
            }, true);
            document.addEventListener('webkitendfullscreen', function(){
              lastFsState = false;
              postNative({ type: 'cc_fullscreen_change', active: false, vertical: false });
            }, true);
          })();
        })();
        """
    }
}
