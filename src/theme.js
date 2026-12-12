/* =====================================================================
   Jellyflair: JavaScript additions to the CSS theme
   - featured banner at the top of the home page
   - title logo placed in the flow of the details page (no more overlap)
   Loaded by start.sh. If an error occurs, the script stops without
   touching the rest of the UI: Jellyfin keeps working normally.
   ===================================================================== */
(function () {
    'use strict';
    if (window.__jellyflair) return;
    window.__jellyflair = true;

    // Settings: written by start.sh from theme.conf (window.JELLYFLAIR_CONFIG)
    var CFG = window.JELLYFLAIR_CONFIG || {};
    var LANGS = {
        fr: { featured: 'À la une', play: 'Lecture', info: "Plus d'infos", series: 'SÉRIE', film: 'FILM',
              reco: '% de recommandation', emptyTitle: 'Ta liste est vide', emptyText: 'Ajoute des films et séries avec le cœur ♥ (sur une vignette ou sur la fiche d’un titre) : ils apparaîtront ici.', emptyBtn: 'Parcourir', season: 'saison', seasons: 'saisons',
              search: 'Recherche', home: 'Accueil', tv: 'Séries', films: 'Films', list: 'Ma liste' },
        en: { featured: 'Featured', play: 'Play', info: 'More info', series: 'SERIES', film: 'MOVIE',
              reco: '% match', emptyTitle: 'Your list is empty', emptyText: 'Add movies and shows with the heart ♥ (on a card or on a title page) and they will show up here.', emptyBtn: 'Browse', season: 'season', seasons: 'seasons',
              search: 'Search', home: 'Home', tv: 'TV Shows', films: 'Movies', list: 'My List' }
    };
    var lang = CFG.language && LANGS[CFG.language] ? CFG.language
        : (/^fr/i.test(document.documentElement.lang || navigator.language || '') ? 'fr' : 'en');
    var T = LANGS[lang];
    var INITIAL = CFG.initial || 'S';
    var HERO_ON = CFG.hero !== false, RAIL_ON = CFG.rail !== false, PREVIEW_ON = CFG.preview !== false;
    var HERO_COUNT = CFG.heroCount > 0 ? CFG.heroCount : 6;                       // titles cycling in the banner
    var HERO_DELAY = (CFG.heroDelay > 0 ? CFG.heroDelay : 10) * 1000;             // ms between two titles
    (function applyOptions() {
        var r = document.documentElement.style;
        r.setProperty('--sf-txt-play', JSON.stringify(T.play));
        if (CFG.perRow > 0) r.setProperty('--sf-per-row', String(CFG.perRow));
        var b = function () {
            document.body.classList.toggle('sf-no-anim', CFG.animations === false);
            document.body.classList.toggle('sf-no-badge', CFG.badge === false);
        };
        if (document.body) b(); else document.addEventListener('DOMContentLoaded', b);
    })();
    // Tab title: Jellyfin rewrites document.title with the server name; we replace it with the theme name.
    (function keepTitle() {
        var NAME = CFG.name;
        if (!NAME) return;
        var busy = false;
        function fix() {
            if (busy) return;
            var t = document.title || '';
            var n = t.replace(/jellyfin/gi, NAME);
            if (n !== t) { busy = true; document.title = n; busy = false; }
        }
        function watch() {
            var el = document.querySelector('title');
            if (!el) return;
            new MutationObserver(fix).observe(el, { childList: true, characterData: true, subtree: true });
            fix();
        }
        if (document.head) watch(); else document.addEventListener('DOMContentLoaded', watch);
    })();
    var reduceMotion = window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches;

    function log(e) { try { console.warn('[Jellyflair]', e); } catch (x) { /* rien */ } }
    function api() { return window.ApiClient || null; }
    function userId(a) { try { return a.getCurrentUserId(); } catch (e) { return null; } }
    function esc(s) {
        return String(s == null ? '' : s).replace(/[&<>"']/g, function (c) {
            return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c];
        });
    }
    function visible(el) { return !!(el && el.offsetParent !== null && !el.classList.contains('hide')); }
    function detailsHash(item) {
        return '#/details?id=' + item.Id + '&serverId=' + encodeURIComponent(item.ServerId || api().serverId());
    }

    var ICON_PLAY = '<svg viewBox="0 0 24 24" aria-hidden="true"><path fill="currentColor" d="M6 4.5v15a1 1 0 0 0 1.5.86l12.5-7.5a1 1 0 0 0 0-1.72L7.5 3.64A1 1 0 0 0 6 4.5z"/></svg>';
    var ICON_INFO = '<svg viewBox="0 0 24 24" aria-hidden="true"><circle cx="12" cy="12" r="10" fill="none" stroke="currentColor" stroke-width="2"/><path fill="currentColor" d="M11 10h2v7h-2zM11 7h2v2h-2z"/></svg>';

    /* ------------------------------------------------------------------
       Home banner
       ------------------------------------------------------------------ */
    var heroItems = null;        // kept in memory for the session
    var heroLoading = null;

    function loadHeroItems() {
        if (heroItems) return Promise.resolve(heroItems);
        if (heroLoading) return heroLoading;
        var a = api(), uid = a && userId(a);
        if (!uid) return Promise.resolve([]);
        heroLoading = a.getItems(uid, {
            IncludeItemTypes: 'Movie,Series',
            Recursive: true,
            SortBy: 'Random',
            Limit: 30,
            ImageTypes: 'Backdrop',
            EnableImageTypes: 'Backdrop,Logo',
            ImageTypeLimit: 1,
            Fields: 'Overview,Genres,ProductionYear,RunTimeTicks,OfficialRating,ChildCount,Taglines,CommunityRating,MediaStreams',
            EnableUserData: false
        }).then(function (r) {
            var all = (r && r.Items) || [];
            var withLogo = all.filter(function (i) { return i.ImageTags && i.ImageTags.Logo; });
            var rest = all.filter(function (i) { return !(i.ImageTags && i.ImageTags.Logo); });
            heroItems = withLogo.concat(rest).slice(0, HERO_COUNT);
            heroLoading = null;
            return heroItems;
        }, function (e) { heroLoading = null; log(e); return []; });
        return heroLoading;
    }

    // "HD" / "4K" / "5.1" badges, derived from the file's streams (movies only:
    // Jellyfin does not provide them for a series).
    function qualityBadges(item) {
        var ms = item.MediaStreams || (item.MediaSources && item.MediaSources[0] && item.MediaSources[0].MediaStreams) || [];
        var v = null, au = null, out = [];
        ms.forEach(function (s) {
            if (s.Type === 'Video' && !v) v = s;
            if (s.Type === 'Audio' && !au) au = s;
        });
        if (v) {
            var q = (v.Width >= 3800 || v.Height >= 2160) ? '4K' : (v.Width >= 1200 || v.Height >= 700) ? 'HD' : '';
            if (q) out.push(q);
        }
        if (au && au.Channels >= 6) out.push(au.Channels === 6 ? '5.1' : au.Channels === 8 ? '7.1' : '');
        return out.filter(Boolean).map(function (b) { return '<span class="sf-hero-quality">' + b + '</span>'; }).join('');
    }

    function metaLine(item) {
        var parts = [];
        // "X% match": derived from the community rating (no taste profile here)
        if (item.CommunityRating > 0) parts.push('<span class="sf-match">' + Math.round(item.CommunityRating * 10) + ' ' + T.reco + '</span>');
        if (item.ProductionYear) parts.push('<span>' + item.ProductionYear + '</span>');
        if (item.OfficialRating) parts.push('<span class="sf-hero-rating">' + esc(item.OfficialRating) + '</span>');
        if (item.Type === 'Series' && item.ChildCount) {
            parts.push('<span>' + item.ChildCount + ' ' + (item.ChildCount > 1 ? T.seasons : T.season) + '</span>');
        } else if (item.RunTimeTicks) {
            var min = Math.round(item.RunTimeTicks / 600000000);
            parts.push('<span>' + (min >= 60 ? Math.floor(min / 60) + ' h ' + (min % 60 ? (min % 60) + ' min' : '') : min + ' min') + '</span>');
        }
        var q = qualityBadges(item);
        if (q) parts.push(q);
        var genres = (item.Genres || []).slice(0, 3).map(esc).join('<span class="sf-dot">•</span>');
        var tagline = item.Taglines && item.Taglines[0] ? esc(item.Taglines[0]) : '';
        return { meta: parts.join(''), tagline: tagline, genres: genres };
    }

    // Backdrop image of a title: its own, otherwise its series'.
    function backdropOf(item, a, w) {
        var id = null, tag = null;
        if (item.BackdropImageTags && item.BackdropImageTags.length) { id = item.Id; tag = item.BackdropImageTags[0]; }
        else if (item.ParentBackdropItemId && item.ParentBackdropImageTags && item.ParentBackdropImageTags.length) {
            id = item.ParentBackdropItemId; tag = item.ParentBackdropImageTags[0];
        }
        return id ? a.getScaledImageUrl(id, { type: 'Backdrop', tag: tag, maxWidth: w, quality: 80 }) : null;
    }

    function heroWidth() {
        var dpr = Math.min(window.devicePixelRatio || 1, 2);
        return Math.min(1920, Math.max(960, Math.round(window.innerWidth * dpr)));
    }

    function buildHero(items) {
        var a = api();
        var hero = document.createElement('section');
        hero.className = 'sf-hero';
        hero.setAttribute('aria-label', T.featured);
        hero.innerHTML =
            '<div class="sf-hero-bg"></div>' +
            '<div class="sf-hero-shade"></div>' +
            '<div class="sf-hero-content">' +
            '  <div class="sf-hero-kind"></div>' +
            '  <div class="sf-hero-brand"></div>' +
            '  <div class="sf-hero-meta"></div>' +
            '  <p class="sf-hero-tagline"></p>' +
            '  <p class="sf-hero-overview"></p>' +
            '  <div class="sf-hero-actions">' +
            '    <button type="button" class="sf-btn sf-btn-play">' + ICON_PLAY + '<span>' + T.play + '</span></button>' +
            '    <button type="button" class="sf-btn sf-btn-info">' + ICON_INFO + '<span>' + T.info + '</span></button>' +
            '  </div>' +
            '</div>' +
            '<div class="sf-hero-dots" role="tablist"></div>';

        var bg = hero.querySelector('.sf-hero-bg');
        var dots = hero.querySelector('.sf-hero-dots');
        var imgs = items.map(function (item, i) {
            var img = document.createElement('img');
            img.alt = '';
            img.decoding = 'async';
            if (i === 0) img.src = a.getScaledImageUrl(item.Id, { type: 'Backdrop', tag: item.BackdropImageTags[0], maxWidth: heroWidth(), quality: 80 });
            bg.appendChild(img);
            if (items.length > 1) {
                var d = document.createElement('button');
                d.type = 'button';
                d.className = 'sf-hero-dot';
                d.setAttribute('aria-label', item.Name);
                d.addEventListener('click', function () { goTo(i); restart(); });
                dots.appendChild(d);
            }
            return img;
        });

        var current = -1, timer = null, paused = false;
        var curItem = null, pcur = null;       // displayed title / preview image on hover

        function ensureSrc(i) {
            var item = items[i], img = imgs[i];
            if (!img.src) img.src = a.getScaledImageUrl(item.Id, { type: 'Backdrop', tag: item.BackdropImageTags[0], maxWidth: heroWidth(), quality: 80 });
        }

        // Banner text (logo, meta, tagline, summary) for a given title
        function render(item) {
            curItem = item;
            hero.querySelector('.sf-hero-kind').innerHTML =
                '<span class="sf-badge" aria-hidden="true">' + esc(INITIAL) + '</span><span>' + (item.Type === 'Series' ? T.series : T.film) + '</span>';
            var brand = hero.querySelector('.sf-hero-brand');
            if (item.ImageTags && item.ImageTags.Logo) {
                brand.innerHTML = '<img class="sf-hero-logo" alt="' + esc(item.Name) + '" src="' +
                    esc(a.getScaledImageUrl(item.Id, { type: 'Logo', tag: item.ImageTags.Logo, maxWidth: 800 })) + '">';
            } else {
                brand.innerHTML = '<h2 class="sf-hero-title">' + esc(item.Name) + '</h2>';
            }
            var m = metaLine(item);
            hero.querySelector('.sf-hero-meta').innerHTML = m.meta;
            // Bold tagline under the meta (like "Season 3 Coming Friday"): tagline, otherwise genres
            var tl = hero.querySelector('.sf-hero-tagline');
            tl.innerHTML = m.tagline || m.genres;
            tl.hidden = !(m.tagline || m.genres);
            hero.querySelector('.sf-hero-overview').textContent = item.Overview || '';
            var content = hero.querySelector('.sf-hero-content');
            content.classList.remove('sf-in');
            void content.offsetWidth;               // restarts the fade-in animation
            content.classList.add('sf-in');
        }

        function show(i) {
            if (i === current) return;
            current = i;
            ensureSrc(i);
            ensureSrc((i + 1) % items.length);     // preload the next one
            if (pcur) { pcur.classList.remove('sf-on'); var old = pcur; pcur = null; setTimeout(function () { old.remove(); }, 950); }
            imgs.forEach(function (img, k) { img.classList.toggle('sf-on', k === i); });
            Array.prototype.forEach.call(dots.children, function (d, k) {
                d.classList.toggle('sf-on', k === i);
                d.setAttribute('aria-selected', k === i ? 'true' : 'false');
            });
            render(items[i]);
        }

        // Preview on hover / focus of a home tile: the banner takes
        // the targeted title (like Netflix's TV interface). Auto-rotation stops.
        var pendingKey = null;
        hero._sfPreview = function (item) {
            var url = backdropOf(item, a, heroWidth());
            if (!url || (curItem && curItem.Id === item.Id)) return;
            pendingKey = item.Id;
            var img = new Image();
            img.alt = ''; img.decoding = 'async';
            img.onload = function () {
                if (pendingKey !== item.Id || !document.body.contains(hero)) return;
                stop();
                current = -1;
                bg.appendChild(img);
                imgs.forEach(function (x) { x.classList.remove('sf-on'); });
                Array.prototype.forEach.call(dots.children, function (d) { d.classList.remove('sf-on'); });
                if (pcur) { var old = pcur; old.classList.remove('sf-on'); setTimeout(function () { old.remove(); }, 950); }
                void img.offsetWidth;
                img.classList.add('sf-on');
                pcur = img;
                render(item);
            };
            img.src = url;
        };

        // Only switch to a title once its image is loaded: never an empty background.
        var failed = {};
        function whenReady(i, cb) {
            ensureSrc(i);
            var img = imgs[i];
            if (img.complete) { cb(img.naturalWidth > 0); return; }
            img.addEventListener('load', function () { cb(true); }, { once: true });
            img.addEventListener('error', function () { cb(false); }, { once: true });
        }
        function goTo(i) {
            if (failed[i] || i === current) return;
            whenReady(i, function (ok) { if (ok) show(i); else failed[i] = true; });
        }
        function next() {
            if (!document.body.contains(hero)) { stop(); return; }
            if (paused || document.hidden || !visible(hero)) return;
            for (var k = 1; k < items.length; k++) {
                var n = (current + k) % items.length;
                if (!failed[n]) { goTo(n); return; }
            }
        }
        function stop() { if (timer) { clearInterval(timer); timer = null; } }
        function restart() {
            stop();
            if (items.length > 1 && !reduceMotion) timer = setInterval(next, HERO_DELAY);
        }

        hero.addEventListener('mouseenter', function () { paused = true; });
        hero.addEventListener('mouseleave', function () { paused = false; });
        hero.addEventListener('focusin', function () { paused = true; });
        hero.addEventListener('focusout', function () { paused = false; });

        hero.querySelector('.sf-btn-info').addEventListener('click', function () {
            window.location.hash = detailsHash(curItem);
        });
        hero.querySelector('.sf-btn-play').addEventListener('click', function () {
            // Goes through the details page and clicks its Play button: we reuse
            // Jellyfin's player as is (resume, version choice, etc.).
            try { sessionStorage.setItem('sfAutoPlay', curItem.Id); } catch (e) { /* rien */ }
            window.location.hash = detailsHash(curItem);
        });

        show(0);
        restart();
        return hero;
    }

    function placeHero(hero) {
        // The banner slides under the top bar (transparent), like on Netflix.
        // Also recomputed on resize / rotation: on phones the
        // layout settles after the first render.
        hero.style.marginTop = '';
        var top = hero.getBoundingClientRect().top + window.pageYOffset;
        if (top > 0 && top < 200) hero.style.marginTop = (-top) + 'px';
        if (!hero._sfPlaced) {
            hero._sfPlaced = true;
            var again = function () { if (document.body.contains(hero)) placeHero(hero); };
            window.addEventListener('resize', again);
            window.addEventListener('orientationchange', again);
            setTimeout(again, 400);
            setTimeout(again, 1500);
        }
    }

    // Returns the (reordered) list whose first title has an image that loads, or null.
    function probeFirst(items) {
        var a = api();
        function tryAt(k) {
            if (k >= items.length || k >= 3) return Promise.resolve(null);
            return new Promise(function (resolve) {
                var img = new Image(), done = false;
                function end(ok) { if (done) return; done = true; resolve(ok); }
                img.onload = function () { end(img.naturalWidth > 0); };
                img.onerror = function () { end(false); };
                setTimeout(function () { end(false); }, 6000);
                img.src = a.getScaledImageUrl(items[k].Id, { type: 'Backdrop', tag: items[k].BackdropImageTags[0], maxWidth: heroWidth(), quality: 80 });
            }).then(function (ok) {
                if (ok) return items.slice(k).concat(items.slice(0, k));
                return tryAt(k + 1);
            });
        }
        return tryAt(0);
    }

    function enhanceHome() {
        if (!HERO_ON) return;
        var page = document.querySelector('.homePage');
        if (!visible(page)) return;
        var tab = page.querySelector('#homeTab');
        if (!tab || !visible(tab) || tab.querySelector('.sf-hero') || tab.dataset.sfHero) return;
        tab.dataset.sfHero = 'loading';
        loadHeroItems().then(function (items) {
            if (!items.length) { tab.dataset.sfHero = 'none'; return; }
            // Check that the first image loads before showing the banner.
            // Otherwise (slow network, missing image): the home page stays Jellyfin's own.
            return probeFirst(items).then(function (ok) {
                delete tab.dataset.sfHero;
                if (!ok || tab.querySelector('.sf-hero') || !document.body.contains(tab)) return;
                var hero = buildHero(ok);
                tab.insertBefore(hero, tab.firstChild);
                placeHero(hero);
            });
        }).catch(function (e) { delete tab.dataset.sfHero; log(e); });
    }

    /* ------------------------------------------------------------------
       Movie / series details page: logo in the flow, above the info
       ------------------------------------------------------------------ */
    function enhanceDetail() {
        var pages = document.querySelectorAll('.itemDetailPage');
        var page = null;
        for (var i = 0; i < pages.length; i++) if (visible(pages[i])) { page = pages[i]; break; }
        if (!page) return;
        var m = window.location.hash.match(/[?&]id=([0-9a-fA-F-]+)/);
        if (!m) return;
        var id = m[1];
        var info = page.querySelector('.infoWrapper');
        var name = page.querySelector('.nameContainer');
        if (!info || !name || !name.firstChild) return;     // details page not filled in yet
        if (page.dataset.sfId === id) { autoPlay(page, id); return; }
        page.dataset.sfId = id;

        // Clean up a previous details page if Jellyfin reuses the page
        Array.prototype.forEach.call(page.querySelectorAll('.sf-detail-logo, .sf-detail-backdrop'), function (n) { n.remove(); });
        Array.prototype.forEach.call(page.querySelectorAll('.sf-hidden'), function (n) { n.classList.remove('sf-hidden'); });
        page.classList.remove('sf-has-logo');

        var a = api(), uid = a && userId(a);
        if (!uid) return;
        a.getItem(uid, id).then(function (item) {
            if (page.dataset.sfId !== id) return;
            addBackdrop(page, item, a);
            var logoId = null, tag = null, own = false;
            if (item.ImageTags && item.ImageTags.Logo) { logoId = item.Id; tag = item.ImageTags.Logo; own = true; }
            else if (item.ParentLogoItemId && item.ParentLogoImageTag) { logoId = item.ParentLogoItemId; tag = item.ParentLogoImageTag; }
            if (!logoId) return;
            var img = new Image();
            img.className = 'sf-detail-logo';
            img.alt = own ? (item.Name || '') : (item.SeriesName || '');
            img.onload = function () {
                if (page.dataset.sfId !== id) return;
                var nameNow = page.querySelector('.nameContainer');
                if (!nameNow) return;
                nameNow.parentNode.insertBefore(img, nameNow);
                page.classList.add('sf-has-logo');
                // The logo replaces the text title of the movie / series
                var title = own ? nameNow.querySelector('.itemName') : nameNow.querySelector('.parentName');
                if (title) title.classList.add('sf-hidden');
            };
            img.src = a.getScaledImageUrl(logoId, { type: 'Logo', tag: tag, maxWidth: 800 });
        }, log);
        autoPlay(page, id);
    }

    // Phone / small window: on a title page, Jellyfin shows the menu
    // button (drawer) and drops the logo from the top bar. We put the
    // logo back, right after the menu button, as a link to the home page.
    function enhanceBarLogo() {
        var bars = document.querySelectorAll('.MuiAppBar-root .MuiToolbar-root');
        var want = /^#\/details([?\/]|$)/.test(window.location.hash || '');
        for (var i = 0; i < bars.length; i++) {
            var bar = bars[i];
            var mine = bar.querySelector(':scope > .sf-bar-logo');
            var osd = /videoOsd-appBar|dashboard-appBar/.test(bar.className);
            var native = bar.querySelector('a[href="#/"]');
            if (!want || osd || native) {
                if (mine) mine.remove();
                bar.classList.remove('sf-with-bar-logo');
                continue;
            }
            bar.classList.add('sf-with-bar-logo');
            if (mine) continue;
            var link = document.createElement('a');
            link.className = 'sf-bar-logo';
            link.href = '#/home';
            link.setAttribute('aria-label', (CFG.name || 'Home') + ' - ' + T.home);
            // After the menu / back buttons, before the right-hand buttons
            var ref = null;
            for (var c = bar.firstElementChild; c; c = c.nextElementSibling) {
                if (c.tagName !== 'BUTTON') { ref = c; break; }
            }
            bar.insertBefore(link, ref);
        }
    }

    // Details page backdrop: set by us, at the right size, with
    // a fade-in once loaded (no black background or jump).
    function addBackdrop(page, item, a) {
        var srcId = null, tag = null;
        if (item.BackdropImageTags && item.BackdropImageTags.length) { srcId = item.Id; tag = item.BackdropImageTags[0]; }
        else if (item.ParentBackdropItemId && item.ParentBackdropImageTags && item.ParentBackdropImageTags.length) {
            srcId = item.ParentBackdropItemId; tag = item.ParentBackdropImageTags[0];
        }
        if (!srcId) return;                       // no image: let Jellyfin handle it
        var dpr = Math.min(window.devicePixelRatio || 1, 2);
        var w = Math.min(1920, Math.max(640, Math.round(window.innerWidth * dpr)));
        var box = document.createElement('div');
        box.className = 'sf-detail-backdrop';
        var img = new Image();
        img.alt = '';
        img.decoding = 'async';
        try { img.fetchPriority = 'high'; } catch (e) { /* rien */ }
        img.onload = function () { img.classList.add('sf-loaded'); };
        img.src = a.getScaledImageUrl(srcId, { type: 'Backdrop', tag: tag, maxWidth: w, quality: 85 });
        box.appendChild(img);
        page.insertBefore(box, page.firstChild);
    }

    function autoPlay(page, id) {
        var want;
        try { want = sessionStorage.getItem('sfAutoPlay'); } catch (e) { return; }
        if (want !== id) return;
        var btn = page.querySelector('.mainDetailButtons .btnPlay:not(.hide)');
        if (!btn) return;
        try { sessionStorage.removeItem('sfAutoPlay'); } catch (e) { /* rien */ }
        btn.click();
    }

    /* ------------------------------------------------------------------
       Login: poster wall of the library as background (like Netflix)
       ------------------------------------------------------------------ */
    var wallData = null, wallTried = false;
    function enhanceLogin() {
        var page = document.querySelector('#loginPage');
        var on = visible(page);
        var wall = document.querySelector('.sf-wall');
        if (!on) { if (wall) wall.remove(); document.body.classList.remove('sf-on-login'); return; }
        document.body.classList.add('sf-on-login');
        if (wall || wallTried && !wallData) return;
        if (!wallData) {
            wallTried = true;
            fetch('jellyflair-fond.json', { cache: 'no-cache' }).then(function (r) { return r.ok ? r.json() : []; })
                .then(function (d) { wallData = d && d.length ? d : null; if (wallData) schedule(); }, function () { /* no wall */ });
            return;
        }
        var base = (api() && api().serverAddress && api().serverAddress()) || window.location.origin;
        var el = document.createElement('div');
        el.className = 'sf-wall';
        el.setAttribute('aria-hidden', 'true');
        var n = 0, list = wallData.slice();
        while (list.length < 60) list = list.concat(wallData);   // small library: repeat
        list.slice(0, 60).forEach(function (p) {
            var img = new Image();
            img.alt = ''; img.decoding = 'async'; img.loading = 'lazy';
            img.onerror = function () { img.style.visibility = 'hidden'; };
            img.src = base + '/Items/' + p.i + '/Images/Primary?tag=' + p.t + '&maxWidth=260&quality=60';
            el.appendChild(img); n++;
        });
        document.body.insertBefore(el, document.body.firstChild);
    }

    /* ------------------------------------------------------------------
       Left side rail (icons), like Netflix's TV interface
       Search, Home, ONE ICON PER LIBRARY (created dynamically), My List.
       ------------------------------------------------------------------ */
    // One icon per library type; any unknown type gets the folder.
    var RAIL_ICONS = {
        search: '<circle cx="11" cy="11" r="7"/><path d="M20.5 20.5L16 16"/>',
        home: '<path d="M3.5 11L12 3.5 20.5 11v9.5h-5.5v-6h-6v6H3.5z"/>',
        list: '<path d="M12 20.5s-7.5-4.6-7.5-10.2A4.3 4.3 0 0 1 12 7.6a4.3 4.3 0 0 1 7.5 2.7C19.5 15.9 12 20.5 12 20.5z"/>',
        movies: '<path d="M3.5 10h17v10.5h-17zM3.5 10l2-5.5 3 .6-1.6 4.9M9.5 10l2-5.5 3 .6-1.6 4.9M15.5 10l2-5.5 3 .6-1.6 4.9"/>',
        tvshows: '<rect x="3" y="4" width="18" height="12.5" rx="1"/><path d="M8 20.5h8M12 16.5v4"/>',
        music: '<path d="M9 18V5l11-2v13"/><circle cx="6.5" cy="18" r="2.5"/><circle cx="17.5" cy="16" r="2.5"/>',
        books: '<path d="M4 4.5A1.5 1.5 0 0 1 5.5 3H20v16H5.5A1.5 1.5 0 0 0 4 20.5zM4 20.5A1.5 1.5 0 0 0 5.5 22H20v-3"/>',
        photos: '<rect x="3" y="6" width="18" height="14" rx="2"/><circle cx="12" cy="13" r="3.5"/><path d="M8.5 6l1.5-2.5h4L15.5 6"/>',
        musicvideos: '<circle cx="12" cy="12" r="9"/><path d="M10 8.5v7l6-3.5z"/>',
        boxsets: '<rect x="7" y="7" width="14" height="14" rx="1"/><path d="M3 17V3h14"/>',
        playlists: '<path d="M4 6h16M4 12h10M4 18h7M17 14v6l4-3z"/>',
        livetv: '<rect x="3" y="7" width="18" height="13" rx="1"/><path d="M8 3l4 4 4-4"/>',
        folder: '<path d="M3 6.5A1.5 1.5 0 0 1 4.5 5H10l2 2.5h7.5A1.5 1.5 0 0 1 21 9v9.5a1.5 1.5 0 0 1-1.5 1.5h-15A1.5 1.5 0 0 1 3 18.5z"/>'
    };
    var TYPE_ICON = { movies: 'movies', tvshows: 'tvshows', music: 'music', books: 'books', homevideos: 'photos', photos: 'photos',
                      musicvideos: 'musicvideos', boxsets: 'boxsets', playlists: 'playlists', livetv: 'livetv' };
    var RAIL_OK = /^#\/?$|^#\/(home|movies|tv|favorites|search|list|details|livetv|music|books|photos)([?\/]|$)/;

    // User's libraries: re-read every minute and every return
    // to the home page, so a library added in Jellyfin shows up by itself.
    var railViews = [], railViewsAt = 0, railViewsBusy = false;
    function loadRailViews(force) {
        var a = api(), uid = a && userId(a);
        if (!uid || railViewsBusy) return;
        if (!force && Date.now() - railViewsAt < 60000 && railViews.length) return;
        railViewsBusy = true;
        a.getJSON(a.getUrl('Users/' + uid + '/Views')).then(function (r) {
            railViewsBusy = false;
            // Server not ready yet (empty list): retry in 8 s
            railViewsAt = ((r && r.Items) || []).length ? Date.now() : Date.now() - 52000;
            var next = ((r && r.Items) || []).map(function (it) { return { id: String(it.Id).toLowerCase(), name: it.Name || '', type: it.CollectionType || '' }; });
            if (JSON.stringify(next) !== JSON.stringify(railViews)) { railViews = next; schedule(); }
        }, function () { railViewsBusy = false; railViewsAt = Date.now() - 52000; });
    }

    // Library address: reuse the one from Jellyfin's top bar if it
    // exists (always correct), otherwise build it from the type.
    function viewHref(v) {
        var links = document.querySelectorAll('.MuiAppBar-root .MuiToolbar-root > .MuiStack-root > a');
        for (var i = 0; i < links.length; i++) {
            var h = links[i].getAttribute('href') || '';
            if (h.toLowerCase().indexOf(v.id) >= 0) return h;
        }
        var q = '?topParentId=' + v.id + '&collectionType=' + v.type;
        if (v.type === 'movies') return '#/movies' + q;
        if (v.type === 'tvshows') return '#/tv' + q;
        if (v.type === 'music') return '#/music' + q;
        if (v.type === 'livetv') return '#/livetv';
        return '#/list?parentId=' + v.id + '&serverId=' + encodeURIComponent((api() && api().serverId && api().serverId()) || '');
    }

    function railDefs() {
        var defs = [
            { k: 'search', n: T.search, h: '#/search', i: 'search' },
            { k: 'home', n: T.home, h: '#/home', i: 'home' }
        ];
        if (railViews.length) {
            railViews.forEach(function (v) {
                defs.push({ k: 'v:' + v.id, n: v.name, h: viewHref(v), i: TYPE_ICON[v.type] || 'folder', id: v.id });
            });
        } else {
            // No list yet: reuse the top-bar links (excluding home / favorites)
            Array.prototype.forEach.call(document.querySelectorAll('.MuiAppBar-root .MuiToolbar-root > .MuiStack-root > a'), function (l) {
                var h = l.getAttribute('href') || '', t = (l.textContent || '').trim();
                if (!h || h === '#/' || /favorites|tab=1/.test(h)) return;
                var ic = /\/movies/.test(h) ? 'movies' : /\/tv/.test(h) ? 'tvshows' : /\/music/.test(h) ? 'music' : 'folder';
                defs.push({ k: 'l:' + h, n: t, h: h, i: ic, id: (h.match(/topParentId=([0-9a-f]+)/i) || [])[1] });
            });
        }
        defs.push({ k: 'list', n: T.list, h: '#/home?tab=1', i: 'list' });
        return defs;
    }

    function railActive(d, hash) {
        var h = hash.toLowerCase();
        if (d.k === 'home') return /^#\/?(home)?([?]|$)/.test(hash) && !/tab=1/.test(hash);
        if (d.k === 'search') return /^#\/search/.test(hash);
        if (d.k === 'list') return /favorites|tab=1/.test(hash);
        return !!d.id && h.indexOf(String(d.id).toLowerCase()) >= 0 && /^#\/(movies|tv|music|list|livetv|books|photos)/.test(h);
    }

    function enhanceRail() {
        if (!RAIL_ON) { document.body.classList.remove('sf-rail-on'); return; }
        var hash = window.location.hash || '#/';
        var wide = window.matchMedia ? window.matchMedia('(min-width: 800px)').matches : true;
        var logged = !!document.querySelector('.MuiAppBar-root');
        var want = wide && logged && RAIL_OK.test(hash) && !visible(document.querySelector('#loginPage'));
        document.body.classList.toggle('sf-rail-on', want);
        var rail = document.querySelector('.sf-rail');
        if (!want) return;
        if (/^#\/?(home)?([?]|$)/.test(hash)) loadRailViews(); else if (!railViews.length) loadRailViews();
        var defs = railDefs();
        var sig = defs.map(function (d) { return d.k + d.h + d.n; }).join('|');
        if (!rail) {
            rail = document.createElement('nav');
            rail.className = 'sf-rail';
            rail.setAttribute('aria-label', 'Navigation principale');
            document.body.appendChild(rail);
        }
        if (rail.dataset.sig !== sig) {
            rail.dataset.sig = sig;
            rail.innerHTML = defs.map(function (d, n) {
                return '<a class="sf-rail-item" data-n="' + n + '" href="' + esc(d.h) + '" title="' + esc(d.n) + '" aria-label="' + esc(d.n) + '">' +
                    '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">' +
                    (RAIL_ICONS[d.i] || RAIL_ICONS.folder) + '</svg><span class="sf-rail-label">' + esc(d.n) + '</span></a>';
            }).join('');
        }
        Array.prototype.forEach.call(rail.children, function (el) {
            var on = railActive(defs[+el.dataset.n], hash);
            el.classList.toggle('sf-active', on);
            if (on) el.setAttribute('aria-current', 'page'); else el.removeAttribute('aria-current');
        });
    }

    /* ------------------------------------------------------------------
       Home: hovering / selecting a tile updates the banner
       ------------------------------------------------------------------ */
    var previewTimer = null, previewCache = {};
    function previewItem(id) {
        if (previewCache[id]) return previewCache[id];
        var a = api(), uid = a && userId(a);
        if (!uid) return Promise.resolve(null);
        previewCache[id] = a.getItem(uid, id).then(function (it) {
            if ((it.Type === 'Episode' || it.Type === 'Season') && it.SeriesId) return a.getItem(uid, it.SeriesId);
            return it;
        }).catch(function (e) { delete previewCache[id]; log(e); return null; });
        return previewCache[id];
    }
    function onCardPoint(e) {
        if (!PREVIEW_ON) return;
        var t = e.target;
        var card = t && t.closest ? t.closest('.homePage .card[data-id]') : null;
        if (!card) return;
        if (!/^(Movie|Series|Episode|Season)$/.test(card.getAttribute('data-type') || '')) return;
        var hero = document.querySelector('.sf-hero');
        if (!hero || !hero._sfPreview) return;
        var id = card.getAttribute('data-id');
        clearTimeout(previewTimer);
        previewTimer = setTimeout(function () {
            if (hero.getBoundingClientRect().bottom < 120) return;       // banner off screen: pointless
            previewItem(id).then(function (it) { if (it && document.body.contains(hero)) hero._sfPreview(it); });
        }, 350);
    }
    document.addEventListener('mouseover', onCardPoint, true);
    document.addEventListener('focusin', onCardPoint, true);

    /* ------------------------------------------------------------------
       "My List" (= Jellyfin favorites): clear message when it is empty,
       instead of a black page.
       ------------------------------------------------------------------ */
    var favSeen = 0;
    function enhanceFavorites() {
        var tab = document.querySelector('#favoritesTab');
        var old = document.querySelector('.sf-empty');
        if (!visible(tab)) { favSeen = 0; if (old) old.remove(); return; }
        if (tab.querySelector('.card, .listItem')) { if (old) old.remove(); favSeen = 0; return; }
        if (!favSeen) { favSeen = Date.now(); setTimeout(schedule, 1400); return; }
        if (Date.now() - favSeen < 1300 || old) return;          // leave time for loading
        var box = document.createElement('div');
        box.className = 'sf-empty';
        box.innerHTML = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" aria-hidden="true">' + RAIL_ICONS.list + '</svg>' +
            '<h2>' + esc(T.emptyTitle) + '</h2><p>' + esc(T.emptyText) + '</p>' +
            '<a class="sf-btn sf-btn-play" href="#/home">' + esc(T.emptyBtn) + '</a>';
        tab.appendChild(box);
    }

    /* ------------------------------------------------------------------
       Watching page changes (single-page app)
       ------------------------------------------------------------------ */
    var scheduled = false;
    function run() {
        scheduled = false;
        try { enhanceRail(); } catch (e) { log(e); }
        try { enhanceFavorites(); } catch (e) { log(e); }
        try { enhanceHome(); } catch (e) { log(e); }
        try { enhanceDetail(); } catch (e) { log(e); }
        try { enhanceBarLogo(); } catch (e) { log(e); }
        try { enhanceLogin(); } catch (e) { log(e); }
        try {
            var on = false, ps = document.querySelectorAll('.itemDetailPage');
            for (var i = 0; i < ps.length; i++) if (visible(ps[i]) && ps[i].querySelector('.sf-detail-backdrop')) on = true;
            document.body.classList.toggle('sf-on-detail', on);
        } catch (e) { log(e); }
    }
    function schedule() {
        if (scheduled) return;
        scheduled = true;
        setTimeout(run, 250);
    }

    window.addEventListener('hashchange', schedule);
    document.addEventListener('viewshow', schedule, true);
    window.addEventListener('resize', function () {
        var h = document.querySelector('.sf-hero');
        if (h && visible(h)) placeHero(h);
    });
    function start() {
        try {
            new MutationObserver(schedule).observe(document.body, { childList: true, subtree: true });
        } catch (e) { log(e); }
        schedule();
    }
    if (document.body) start(); else document.addEventListener('DOMContentLoaded', start);

    // Give up on auto-play if the details page does not load
    setInterval(function () {
        try {
            if (sessionStorage.getItem('sfAutoPlay') && !/details/.test(window.location.hash)) sessionStorage.removeItem('sfAutoPlay');
        } catch (e) { /* rien */ }
    }, 15000);
})();
