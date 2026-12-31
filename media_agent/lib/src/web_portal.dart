import 'dart:convert';
import 'models.dart';

/// Builds the branded mobile-first Web/PWA Customer Gallery & Dual-Video Portal.
String buildCustomerWebPortalHtml(VaultConfig config, {String? initialSlug}) {
  final studioNameEsc = const HtmlEscape().convert(config.studioName);
  final taglineEsc = const HtmlEscape().convert(config.studioTagline);
  final phoneEsc = const HtmlEscape().convert(config.studioPhone);
  final slugJson = jsonEncode(initialSlug ?? '');
  final studioJson = jsonEncode(config.studioName);

  return '''<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover" />
  <meta name="theme-color" content="#0D0D0F" />
  <meta name="apple-mobile-web-app-capable" content="yes" />
  <meta name="apple-mobile-web-app-status-bar-style" content="black-translucent" />
  <link rel="manifest" href="/manifest.webmanifest" />
  <title>$studioNameEsc — Wedding Gallery & Film Vault</title>
  <style>
    :root {
      --bg: #0D0D0F;
      --surface: #17171B;
      --card: #1F1F26;
      --border: #2E2E38;
      --gold: #D4AF37;
      --gold-soft: rgba(212, 175, 55, 0.14);
      --text: #F7F4EC;
      --muted: #9E9AA4;
      --ok: #22C55E;
      --warn: #F59E0B;
      --err: #EF4444;
    }
    * { box-sizing: border-box; }
    body {
      margin: 0;
      font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif;
      background: var(--bg);
      color: var(--text);
      -webkit-font-smoothing: antialiased;
    }
    header {
      position: sticky;
      top: 0;
      z-index: 30;
      background: rgba(13, 13, 15, 0.94);
      backdrop-filter: blur(12px);
      border-bottom: 1px solid var(--border);
      padding: 12px 16px;
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 12px;
    }
    .brand { display: flex; flex-direction: column; }
    .brand h1 { margin: 0; font-size: 18px; color: var(--gold); letter-spacing: 0.4px; }
    .brand span { font-size: 11px; color: var(--muted); }
    .container { max-width: 1140px; margin: 0 auto; padding: 16px; }
    .card {
      background: var(--card);
      border: 1px solid var(--border);
      border-radius: 16px;
      padding: 18px;
      margin-bottom: 16px;
    }
    input, textarea, select {
      width: 100%;
      padding: 12px 14px;
      border-radius: 10px;
      border: 1px solid var(--border);
      background: var(--surface);
      color: var(--text);
      font-size: 15px;
      outline: none;
    }
    input:focus, textarea:focus { border-color: var(--gold); }
    button {
      cursor: pointer;
      border: none;
      border-radius: 10px;
      padding: 11px 16px;
      font-weight: 600;
      font-size: 14px;
      transition: opacity 0.15s, transform 0.1s;
    }
    button:active { transform: scale(0.98); }
    .btn-gold { background: var(--gold); color: #111; }
    .btn-outline { background: transparent; border: 1px solid var(--border); color: var(--text); }
    .btn-ok { background: rgba(34, 197, 94, 0.18); color: #86EFAC; border: 1px solid rgba(34, 197, 94, 0.4); }
    .btn-warn { background: rgba(245, 158, 11, 0.16); color: #FCD34D; border: 1px solid rgba(245, 158, 11, 0.4); }
    .row { display: flex; gap: 10px; flex-wrap: wrap; align-items: center; }
    .tabs { display: flex; gap: 8px; flex-wrap: wrap; margin: 12px 0; }
    .tab {
      padding: 8px 14px;
      border-radius: 999px;
      background: var(--surface);
      border: 1px solid var(--border);
      color: var(--muted);
      font-size: 13px;
    }
    .tab.active { background: var(--gold-soft); border-color: var(--gold); color: var(--gold); }
    .grid {
      display: grid;
      grid-template-columns: repeat(auto-fill, minmax(158px, 1fr));
      gap: 10px;
    }
    .photo-card {
      position: relative;
      border-radius: 12px;
      overflow: hidden;
      background: var(--surface);
      border: 2px solid transparent;
      aspect-ratio: 4 / 3;
    }
    .photo-card.selected { border-color: var(--gold); box-shadow: 0 0 0 2px rgba(212,175,55,0.25); }
    .photo-card img { width: 100%; height: 100%; object-fit: cover; display: block; cursor: zoom-in; }
    .pick-btn {
      position: absolute;
      top: 8px;
      right: 8px;
      width: 34px;
      height: 34px;
      border-radius: 50%;
      display: flex;
      align-items: center;
      justify-content: center;
      background: rgba(13, 13, 15, 0.78);
      color: #fff;
      font-size: 17px;
      border: 1px solid rgba(255,255,255,0.25);
      padding: 0;
    }
    .photo-card.selected .pick-btn { background: var(--gold); color: #111; border-color: var(--gold); }
    .photo-note-badge {
      position: absolute;
      bottom: 6px;
      left: 6px;
      background: rgba(13,13,15,0.8);
      color: var(--gold);
      font-size: 11px;
      padding: 2px 7px;
      border-radius: 6px;
    }
    .video-card {
      background: var(--surface);
      border: 1px solid var(--border);
      border-radius: 14px;
      padding: 14px;
      margin-bottom: 12px;
    }
    video {
      width: 100%;
      max-height: 480px;
      border-radius: 12px;
      background: #000;
      margin-top: 10px;
    }
    .modal {
      position: fixed;
      inset: 0;
      z-index: 60;
      background: rgba(0,0,0,0.92);
      display: none;
      flex-direction: column;
      padding: 14px;
    }
    .modal.open { display: flex; }
    .modal-body {
      flex: 1;
      display: flex;
      align-items: center;
      justify-content: center;
      overflow: hidden;
    }
    .modal-body img { max-width: 100%; max-height: 100%; object-fit: contain; border-radius: 10px; }
    .pill {
      display: inline-block;
      padding: 4px 10px;
      border-radius: 999px;
      font-size: 12px;
      background: var(--gold-soft);
      color: var(--gold);
      border: 1px solid rgba(212,175,55,0.35);
    }
    .muted { color: var(--muted); font-size: 13px; }
    .hidden { display: none !important; }
  </style>
</head>
<body>
  <header>
    <div class="brand">
      <h1>$studioNameEsc</h1>
      <span>$taglineEsc</span>
    </div>
    <div class="row" id="headerControls">
      <select id="weddingSwitcher" class="hidden" style="width:auto;max-width:210px;padding:7px 10px;font-size:13px"></select>
      <button class="btn-outline" id="addWeddingBtn" onclick="showLogin()">+ Open Wedding</button>
    </div>
  </header>

  <div class="container">
    <!-- Login Card -->
    <div id="loginView" class="card" style="max-width:460px;margin:28px auto;">
      <h2 style="margin-top:0;color:var(--gold)">Access Wedding Vault</h2>
      <p class="muted">Enter your Wedding Code and PIN shared by $studioNameEsc via WhatsApp to select album photos, play films online, or download full-quality files.</p>
      <div style="margin-bottom:12px;">
        <label class="muted">Wedding Code / Slug</label>
        <input id="codeInput" placeholder="e.g. rohit-priya" />
      </div>
      <div style="margin-bottom:14px;">
        <label class="muted">Secret PIN</label>
        <input id="pinInput" type="password" inputmode="numeric" placeholder="Enter PIN" />
      </div>
      <button class="btn-gold" style="width:100%" onclick="loginWithCredentials()">Open My Wedding Gallery</button>
      <p id="loginError" style="color:var(--err);font-size:13px;margin-top:10px;"></p>
    </div>

    <!-- Main Gallery View -->
    <div id="galleryView" class="hidden">
      <div class="card">
        <div class="row" style="justify-content:space-between;">
          <div>
            <h2 id="coupleHeading" style="margin:0 0 4px 0;color:var(--gold)"></h2>
            <div id="weddingMeta" class="muted"></div>
          </div>
          <div class="row">
            <span id="selectionCounter" class="pill">0 / 250 Selected</span>
            <button id="submitBtn" class="btn-ok" onclick="submitSelections()">Finalize Album Selection</button>
          </div>
        </div>
        <div class="tabs">
          <button class="tab active" id="tabPhotos" onclick="switchSection('photos')">Photos</button>
          <button class="tab" id="tabVideos" onclick="switchSection('videos')">Wedding Films & Download</button>
          <button class="tab" id="tabSelected" onclick="switchSection('selected')">Only Selected</button>
        </div>
      </div>

      <div id="photosSection">
        <div id="folderTabs" class="tabs"></div>
        <div id="photoGrid" class="grid"></div>
      </div>

      <div id="videosSection" class="hidden">
        <div id="videoList"></div>
      </div>
    </div>

    <p class="muted" style="text-align:center;margin-top:24px;">
      Hosted by $studioNameEsc ${phoneEsc.isNotEmpty ? '• WhatsApp/Call: $phoneEsc' : ''}
    </p>
  </div>

  <!-- Lightbox Modal -->
  <div id="lightboxModal" class="modal">
    <div class="row" style="justify-content:space-between;margin-bottom:10px;">
      <div id="lbTitle" style="font-weight:600;"></div>
      <div class="row">
        <button id="lbPickBtn" class="btn-gold" onclick="toggleCurrentLightboxSelect()">Select Photo</button>
        <button class="btn-outline" onclick="closeLightbox()">Close</button>
      </div>
    </div>
    <div class="modal-body">
      <img id="lbImage" src="" alt="Preview" />
    </div>
    <div class="row" style="margin-top:10px;">
      <input id="lbNoteInput" placeholder="Optional retouch/print note (e.g. bright face / 12x18 print)..." />
      <button class="btn-ok" onclick="saveLightboxNote()">Save Note</button>
    </div>
  </div>

  <script>
    const INITIAL_SLUG = $slugJson;
    const STUDIO_NAME = $studioJson;
    const STORAGE_KEY = 'gopal_studio_saved_weddings_v1';

    let savedWeddings = JSON.parse(localStorage.getItem(STORAGE_KEY) || '{}');
    let currentSession = null;
    let allPhotos = [];
    let activeSection = 'photos';
    let activeFolder = 'ALL';
    let lightboxPhoto = null;

    function formatBytes(bytes) {
      if (!bytes || bytes <= 0) return 'Unknown size';
      const units = ['B', 'KB', 'MB', 'GB'];
      let i = 0, val = bytes;
      while (val >= 1024 && i < units.length - 1) { val /= 1024; i++; }
      return val.toFixed(i >= 2 ? 2 : 0) + ' ' + units[i];
    }

    function showLogin() {
      document.getElementById('loginView').classList.remove('hidden');
      document.getElementById('galleryView').classList.add('hidden');
    }

    function saveWalletSession(s) {
      savedWeddings[s.wedding.id] = s;
      localStorage.setItem(STORAGE_KEY, JSON.stringify(savedWeddings));
      renderSwitcher();
    }

    function renderSwitcher() {
      const select = document.getElementById('weddingSwitcher');
      const items = Object.values(savedWeddings);
      if (items.length <= 1) {
        select.classList.add('hidden');
        return;
      }
      select.classList.remove('hidden');
      select.innerHTML = items.map(s =>
        `<option value="\${s.wedding.id}" \${currentSession && currentSession.wedding.id === s.wedding.id ? 'selected' : ''}>\${s.wedding.coupleTitle}</option>`
      ).join('');
      select.onchange = () => {
        const picked = savedWeddings[select.value];
        if (picked) openSession(picked);
      };
    }

    async function loginWithCredentials() {
      const code = document.getElementById('codeInput').value.trim();
      const pin = document.getElementById('pinInput').value.trim();
      await performLogin({ code, pin });
    }

    async function performLogin(payload) {
      document.getElementById('loginError').textContent = '';
      try {
        const res = await fetch('/api/public/login', {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify(payload)
        });
        const data = await res.json();
        if (!res.ok) {
          document.getElementById('loginError').textContent = data.error || 'Login failed';
          return;
        }
        saveWalletSession(data);
        await openSession(data);
      } catch (e) {
        document.getElementById('loginError').textContent = 'Cannot reach studio server: ' + e;
      }
    }

    async function openSession(session) {
      currentSession = session;
      renderSwitcher();
      document.getElementById('loginView').classList.add('hidden');
      document.getElementById('galleryView').classList.remove('hidden');
      const w = session.wedding;
      document.getElementById('coupleHeading').textContent = w.coupleTitle;
      document.getElementById('weddingMeta').textContent =
        (w.eventDate ? w.eventDate + ' • ' : '') + 'Quota: ' + w.albumQuota + ' album photos';

      const res = await fetch('/api/public/weddings/' + encodeURIComponent(w.id) + '/photos', {
        headers: { 'Authorization': 'Bearer ' + session.token }
      });
      if (res.status === 401) {
        delete savedWeddings[w.id];
        localStorage.setItem(STORAGE_KEY, JSON.stringify(savedWeddings));
        showLogin();
        return;
      }
      const pData = await res.json();
      allPhotos = pData.photos || [];
      if (pData.wedding) currentSession.wedding = pData.wedding;
      if (pData.videos) currentSession.videos = pData.videos;
      updateCounter();
      renderFolders();
      renderPhotos();
      renderVideos();
    }

    function updateCounter() {
      const selectedCount = allPhotos.filter(p => p.selected).length;
      const quota = currentSession.wedding.albumQuota || 250;
      document.getElementById('selectionCounter').textContent = selectedCount + ' / ' + quota + ' Selected';
    }

    function switchSection(sec) {
      activeSection = sec;
      document.getElementById('tabPhotos').classList.toggle('active', sec === 'photos');
      document.getElementById('tabVideos').classList.toggle('active', sec === 'videos');
      document.getElementById('tabSelected').classList.toggle('active', sec === 'selected');
      document.getElementById('photosSection').classList.toggle('hidden', sec === 'videos');
      document.getElementById('videosSection').classList.toggle('hidden', sec !== 'videos');
      renderPhotos();
    }

    function renderFolders() {
      const folders = ['ALL', ...Array.from(new Set(allPhotos.map(p => p.folderName)))];
      const host = document.getElementById('folderTabs');
      host.innerHTML = folders.map(f =>
        `<button class="tab \${f === activeFolder ? 'active' : ''}" onclick="setFolder(\${JSON.stringify(f).replace(/"/g, '&quot;')})">\${f === 'ALL' ? 'All Folders (' + allPhotos.length + ')' : f}</button>`
      ).join('');
    }

    function setFolder(f) {
      activeFolder = f;
      renderFolders();
      renderPhotos();
    }

    function renderPhotos() {
      const grid = document.getElementById('photoGrid');
      const filtered = allPhotos.filter(p => {
        if (activeSection === 'selected' && !p.selected) return false;
        if (activeFolder !== 'ALL' && p.folderName !== activeFolder) return false;
        return true;
      });
      if (filtered.length === 0) {
        grid.innerHTML = '<div class="card muted" style="grid-column:1/-1;text-align:center;">No photos found in this filter.</div>';
        return;
      }
      grid.innerHTML = filtered.map(p => `
        <div class="photo-card \${p.selected ? 'selected' : ''}" id="card_\${p.id}">
          <img loading="lazy" src="\${p.thumbUrl}" alt="\${p.fileName}" onclick="openLightbox('\${p.id}')" />
          <button class="pick-btn" onclick="event.stopPropagation();toggleSelect('\${p.id}')">\${p.selected ? '♥' : '♡'}</button>
          \${p.comment ? '<span class="photo-note-badge">Note</span>' : ''}
        </div>
      `).join('');
    }

    async function toggleSelect(photoId) {
      const photo = allPhotos.find(p => p.id === photoId);
      if (!photo) return;
      photo.selected = !photo.selected;
      updateCounter();
      renderPhotos();
      await saveSelectionPatch([{ photoId: photo.id, selected: photo.selected }]);
    }

    async function saveSelectionPatch(updates, status) {
      await fetch('/api/public/weddings/' + encodeURIComponent(currentSession.wedding.id) + '/selections', {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer ' + currentSession.token
        },
        body: JSON.stringify({ updates, selectionStatus: status })
      });
    }

    async function submitSelections() {
      const selectedCount = allPhotos.filter(p => p.selected).length;
      if (!confirm('Submit ' + selectedCount + ' selected photos to ' + STUDIO_NAME + ' for album designing?')) return;
      await saveSelectionPatch([], 'submitted');
      alert('Selection submitted to ' + STUDIO_NAME + '!');
    }

    function openLightbox(photoId) {
      const p = allPhotos.find(x => x.id === photoId);
      if (!p) return;
      lightboxPhoto = p;
      document.getElementById('lbTitle').textContent = p.folderName + ' / ' + p.fileName;
      document.getElementById('lbImage').src = p.previewUrl;
      document.getElementById('lbNoteInput').value = p.comment || '';
      document.getElementById('lbPickBtn').textContent = p.selected ? 'Selected ♥' : 'Select ♡';
      document.getElementById('lightboxModal').classList.add('open');
    }

    function closeLightbox() {
      document.getElementById('lightboxModal').classList.remove('open');
    }

    async function toggleCurrentLightboxSelect() {
      if (!lightboxPhoto) return;
      await toggleSelect(lightboxPhoto.id);
      document.getElementById('lbPickBtn').textContent = lightboxPhoto.selected ? 'Selected ♥' : 'Select ♡';
    }

    async function saveLightboxNote() {
      if (!lightboxPhoto) return;
      const comment = document.getElementById('lbNoteInput').value.trim();
      lightboxPhoto.comment = comment;
      renderPhotos();
      await saveSelectionPatch([{ photoId: lightboxPhoto.id, comment }]);
      alert('Note saved for ' + lightboxPhoto.fileName);
    }

    function renderVideos() {
      const list = document.getElementById('videoList');
      const videos = currentSession.videos || [];
      const w = currentSession.wedding;
      if (videos.length === 0) {
        list.innerHTML = '<div class="card muted">No wedding films uploaded for this wedding yet.</div>';
        return;
      }
      list.innerHTML = videos.map(v => `
        <div class="video-card">
          <div class="row" style="justify-content:space-between;">
            <div>
              <strong style="font-size:16px;color:var(--gold);">\${v.title}</strong>
              <div class="muted">\${v.category} • \${v.hasSlimFile ? 'Slim HD: ' + formatBytes(v.slimSizeBytes) + ' • ' : ''}Studio Original: \${formatBytes(v.originalSizeBytes)}</div>
            </div>
            <div class="row">
              <button class="btn-gold" onclick="playVideo('\${v.id}', '\${v.streamUrl}')">Play Online</button>
              \${v.hasSlimFile ? `<a href="\${v.slimDownloadUrl}" download style="text-decoration:none;"><button class="btn-ok">Download Slim HD (\${formatBytes(v.slimSizeBytes)})</button></a>` : ''}
              \${w.originalDownloadLocked
                ? `<button class="btn-warn" onclick="alert(\${JSON.stringify(w.originalLockMessage).replace(/"/g, '&quot;')})">Original Locked</button>`
                : `<a href="\${v.originalDownloadUrl}" download style="text-decoration:none;"><button class="btn-outline">Download Original (\${formatBytes(v.originalSizeBytes)})</button></a>`
              }
            </div>
          </div>
          <div id="playerWrap_\${v.id}"></div>
        </div>
      `).join('');
    }

    function playVideo(vidId, streamUrl) {
      const wrap = document.getElementById('playerWrap_' + vidId);
      wrap.innerHTML = `<video controls playsinline autoplay src="\${streamUrl}"></video>`;
    }

    window.addEventListener('load', async () => {
      const params = new URLSearchParams(window.location.search);
      const tokenParam = params.get('share') || params.get('t');
      if (tokenParam) {
        await performLogin({ shareToken: tokenParam });
        return;
      }
      if (INITIAL_SLUG) {
        document.getElementById('codeInput').value = INITIAL_SLUG;
      }
      const existing = Object.values(savedWeddings);
      if (existing.length > 0 && !INITIAL_SLUG) {
        await openSession(existing[0]);
      } else if (INITIAL_SLUG) {
        const match = existing.find(s => s.wedding.slug === INITIAL_SLUG);
        if (match) await openSession(match);
      }
      renderSwitcher();
    });
  </script>
</body>
</html>
''';
}

String buildPwaManifestJson(VaultConfig config) {
  return encodePrettyJson({
    'name': '${config.studioName} Wedding Vault',
    'short_name': config.studioName,
    'description': config.studioTagline,
    'start_url': '/',
    'display': 'standalone',
    'background_color': '#0D0D0F',
    'theme_color': '#D4AF37',
    'icons': <Map<String, String>>[],
  });
}
