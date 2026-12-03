import QtQuick
import QtQuick.Window
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "ReleaseLogic.js" as Logic

BarWidget {
  id: root
  moduleName: "akshad135.anisync"

  // Public Simkl client_id (identifies the AniSync app; not a secret).
  // Registered app: https://simkl.com/settings/developer/
  property string simklClientId: "d86082069c0ccbc190721239d90678e23b15bf4913f005c1f1fa72f3558ae5ff"

  // ------------------------------------------------------------- Settings & State
  property bool showAnime: true
  property bool showManga: true
  property string provider: "anilist"
  property string userName: ""
  property bool notifyOnRelease: true
  property bool notifyManga: true
  property int checkIntervalMins: 30
  property string tickerMode: "full" // "icon", "time", "full"
  onTickerModeChanged: root.updateTicker()

  // Simkl PIN flow state: idle -> awaiting (code shown) -> connected.
  // The token is long-lived (~5 years); only a revoke invalidates it.
  // The PIN code itself lives 15 minutes (expires_in: 900).
  property string simklToken: ""
  property string simklUserCode: ""
  property bool simklLinking: false
  property int simklPinExpiresAt: 0

  property var upcomingList: []
  property var watchingList: []
  property var readingManga: []
  property var searchResults: []
  property var seenDrops: ({ seen: {}, lastEp: {}, initialized: false })
  property var enrichMap: ({})

  // MAL sync pipeline state: null = pending, array = ok, false = failed
  property var pendingMALAnime: null
  property var pendingMALManga: null
  property var pendingEnrichTarget: null
  property var enrichQueue: []

  // Simkl pipeline state: watchlist (anime + shows) and the two public
  // calendars fetched in parallel; all must land before lists are applied.
  // Calendar failure is non-fatal, list failure keeps cached lists visible.
  property int simklGen: 0
  property var simklCalendarMap: {}
  property string pendingSimklRaw: ""
  property string pendingSimklShowsRaw: ""
  property bool simklAnimeDone: false
  property bool simklShowsDone: false
  property bool simklCalendarDone: false
  property bool simklTvCalendarDone: false

  property bool ready: false
  property bool settingsLoaded: false
  property bool cacheProcessed: false
  property string pendingCacheRaw: ""
  // Generation counter: incremented on every sync() and resetAccount(). Async
  // completions compare their dispatch generation against this and discard
  // results if a newer sync/account switch happened meanwhile.
  property int syncGen: 0
  property int aniListGen: 0
  property int malGen: 0
  property bool isFetching: false
  property bool isSearching: false
  property string lastSyncText: ""
  property string tickerText: "Anime"
  property string userAvatar: ""
  property string aniAvatar: ""
  property string malAvatar: ""
  property string syncError: ""
  property string userBanner: ""
  property string customBanner: ""
  property string rawUserAvatar: ""
  property string rawUserBanner: ""
  property var artworkLocalMap: ({})
  property var artworkFailedMap: ({})
  property var artworkBatchUrls: []

  // Popup controller
  property bool popupOpen: false
  function open() { popupOpen = true }
  function close() { popupOpen = false }
  function toggle() { popupOpen = !popupOpen }

  onPopupOpenChanged: {
    if (popupOpen) {
      // Discard abandoned draft edits from a previous popup session
      if (popupView.beginDrafts) popupView.beginDrafts()
    }
  }

  // ------------------------------------------------------------- Appearance
  readonly property color colForeground: Commons.Color.foreground
  readonly property color colAccent: Commons.Color.accent
  readonly property color colDim: Qt.darker(Commons.Color.foreground, 1.45)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

  readonly property string userAgent: "OmarchyAniSync/1.2.4"
  readonly property string stateDir: Quickshell.env("HOME") + "/.local/state/omarchy/plugins/akshad135.anisync"
  readonly property string artworkDir: stateDir + "/artwork"
  readonly property string settingsFilePath: stateDir + "/settings.json"
  readonly property string cacheFilePath: stateDir + "/cache.json"

  // ------------------------------------------------------------- State Persistence
  // stateDir holds the Simkl token; keep it owner-only. The default umask (022)
  // would otherwise leave the directory world-readable.
  Process {
    id: ensureDirProc
    command: ["sh", "-c",
      "umask 077; mkdir -p \"$1\" \"$1/artwork\" || exit 1; chmod 700 \"$1\" \"$1/artwork\" || exit 1; " +
      "[ ! -e \"$1/settings.json\" ] || chmod 600 \"$1/settings.json\" || exit 1",
      "anisync-state", root.stateDir]
    onExited: function(code) {
      settingsFile.reload()
      cacheFile.reload()
    }
  }

  Process {
    id: lockStateProc
    command: ["chmod", "600", root.settingsFilePath]
  }

  FileView {
    id: settingsFile
    path: root.settingsFilePath
    watchChanges: true
    printErrors: false
    // Another bar instance (one per monitor) may rewrite the file; converge on
    // it so a token cleared by one instance is not resurrected by another.
    onFileChanged: reload()
    // FileView writes atomically; chmod only after the rename has landed,
    // otherwise the chmod can hit the old inode.
    onSaved: lockStateProc.exec(["chmod", "600", root.settingsFilePath])
    onLoaded: {
      root.loadSettings(text())
      root.markSettingsLoaded()
    }
    onLoadFailed: root.markSettingsLoaded()
  }

  FileView {
    id: cacheFile
    path: root.cacheFilePath
    watchChanges: false
    printErrors: false
    onLoaded: {
      root.pendingCacheRaw = String(text() || "")
      root.cacheProcessed = true
      root.processStartup()
    }
    onLoadFailed: {
      root.cacheProcessed = true
      root.processStartup()
    }
  }

  function loadSettings(raw) {
    if (!raw) {
      root.saveSettings()
      return
    }
    try {
      var s = JSON.parse(raw)
      if (s.showAnime !== undefined) root.showAnime = s.showAnime
      if (s.showManga !== undefined) root.showManga = s.showManga
      if (s.notifyOnRelease !== undefined) root.notifyOnRelease = s.notifyOnRelease
      if (s.notifyManga !== undefined) root.notifyManga = s.notifyManga
      if (s.checkIntervalMins !== undefined) root.checkIntervalMins = s.checkIntervalMins
      if (s.tickerMode !== undefined) root.tickerMode = s.tickerMode
      if (s.customBanner !== undefined) root.customBanner = s.customBanner
      if (s.simklToken !== undefined) root.simklToken = String(s.simklToken || "")

      if (s.provider !== undefined && s.userName !== undefined) {
        root.provider = s.provider
        root.userName = s.userName
      } else if (s.aniListUser !== undefined || s.malUser !== undefined) {
        // Legacy single-provider migration: old settings had per-provider usernames
        var aniUser = String(s.aniListUser || "").trim()
        var malUser = String(s.malUser || "").trim()
        if (aniUser.length > 0) {
          root.provider = "anilist"
          root.userName = aniUser
        } else if (malUser.length > 0) {
          root.provider = "mal"
          root.userName = malUser
        }
        root.saveSettings()
      }
    } catch (e) {}
  }

  function saveSettings() {
    var payload = {
      showAnime: root.showAnime,
      showManga: root.showManga,
      provider: root.provider,
      userName: root.userName,
      customBanner: root.customBanner,
      notifyOnRelease: root.notifyOnRelease,
      notifyManga: root.notifyManga,
      checkIntervalMins: root.checkIntervalMins,
      tickerMode: root.tickerMode,
      simklToken: root.simklToken
    }
    settingsFile.setText(JSON.stringify(payload, null, 2) + "\n")
  }

  function applyAccount(newProvider, newUserName, newCustomBanner) {
    var p = String(newProvider || "anilist").trim()
    var u = String(newUserName || "").trim()
    var b = String(newCustomBanner || "").trim()

    root.provider = p
    root.customBanner = b

    if (p === "simkl") {
      root.userName = ""
    } else {
      root.userName = u
      // Switching to a non-Simkl provider clears any Simkl token
      root.simklToken = ""
      root.simklUserCode = ""
      root.simklPinExpiresAt = 0
      root.simklLinking = false
    }

    root.saveSettings()
    root.resetAccount()
    root.sync()
  }

  function updateSetting(key, val) {
    if (key === "showAnime") root.showAnime = val
    else if (key === "showManga") root.showManga = val
    else if (key === "customBanner") root.customBanner = val
    else if (key === "notifyOnRelease") root.notifyOnRelease = val
    else if (key === "notifyManga") root.notifyManga = val
    else if (key === "checkIntervalMins") root.checkIntervalMins = val
    else if (key === "tickerMode") {
      root.tickerMode = val
      root.updateTicker()
    }
    root.saveSettings()
  }

  function applySettings(settingsObj) {
    if (!settingsObj) return
    if (settingsObj.showAnime !== undefined) root.showAnime = settingsObj.showAnime
    if (settingsObj.showManga !== undefined) root.showManga = settingsObj.showManga
    if (settingsObj.notifyOnRelease !== undefined) root.notifyOnRelease = settingsObj.notifyOnRelease
    if (settingsObj.notifyManga !== undefined) root.notifyManga = settingsObj.notifyManga
    if (settingsObj.checkIntervalMins !== undefined) root.checkIntervalMins = settingsObj.checkIntervalMins
    if (settingsObj.tickerMode !== undefined) {
      root.tickerMode = settingsObj.tickerMode
      root.updateTicker()
    }
    root.saveSettings()
  }

  // ------------------------------------------------------------- Cache Snapshot
  // Cached items must never resurrect remote cover URLs; only local artwork is
  // rendered by the UI (see Artwork Cache Pipeline).
  function sanitizeCachedList(list) {
    if (!list || list.length === 0) return []
    var out = []
    for (var i = 0; i < list.length; i++) {
      var it = list[i]
      if (!it) continue
      var copy = Object.assign({}, it)
      if (copy.cover && String(copy.cover).indexOf("file://") !== 0) copy.cover = ""
      out.push(copy)
    }
    return out
  }

  function hydrateFromCache(raw) {
    if (!root.ready && raw) {
      try {
        var c = JSON.parse(raw)
        if (c && c.provider === root.provider && c.user === root.userName) {
          root.seenDrops = (c.tracker && typeof c.tracker === "object")
            ? c.tracker
            : { seen: {}, lastEp: {}, initialized: false }
          root.artworkLocalMap = (c.artworkMap && typeof c.artworkMap === "object") ? c.artworkMap : {}
          // Caches written before the artwork pipeline hold remote https URLs.
          // Never hand those to the QML shell: expose only local files and let
          // the next sync re-populate the rest through the artwork downloader.
          var cachedAvatar = typeof c.avatar === "string" ? c.avatar : ""
          var cachedBanner = typeof c.banner === "string" ? c.banner : ""
          root.rawUserAvatar = c.rawAvatar || ""
          root.rawUserBanner = c.rawBanner || ""
          root.watchingList = root.sanitizeCachedList(c.watchingAnime)
          root.readingManga = root.sanitizeCachedList(c.readingManga)
          root.upcomingList = root.sanitizeCachedList(c.upcomingAnime)
          root.enrichMap = c.malToAnilist || {}
          root.userAvatar = cachedAvatar.indexOf("file://") === 0 ? cachedAvatar : ""
          root.aniAvatar = root.provider === "anilist" ? root.userAvatar : ""
          root.malAvatar = root.provider === "mal" ? root.userAvatar : ""
          root.userBanner = cachedBanner.indexOf("file://") === 0 ? cachedBanner : ""
          root.lastSyncText = c.lastSyncText || ""
          root.updateTicker()
        }
      } catch (e) {}
    }
  }

  function markSettingsLoaded() {
    root.settingsLoaded = true
    root.processStartup()
  }

  // Runs once both settings and cache files have been processed (loaded or
  // failed). Guarantees hydration sees the real account before first sync.
  function processStartup() {
    if (root.ready || !root.settingsLoaded || !root.cacheProcessed) return
    root.hydrateFromCache(root.pendingCacheRaw)
    root.pendingCacheRaw = ""
    root.ready = true
    root.sync()
  }

  function saveCache() {
    var payload = {
      provider: root.provider,
      user: root.userName,
      rawAvatar: root.rawUserAvatar,
      rawBanner: root.rawUserBanner,
      avatar: root.userAvatar,
      banner: root.userBanner,
      artworkMap: root.artworkLocalMap,
      lastSyncText: root.lastSyncText,
      watchingAnime: root.watchingList,
      readingManga: root.readingManga,
      upcomingAnime: root.upcomingList,
      malToAnilist: root.enrichMap,
      tracker: root.seenDrops
    }
    cacheFile.setText(JSON.stringify(payload, null, 2) + "\n")
  }

  // Wipes all account-scoped state. Called when provider or userName changes.
  function resetAccount() {
    root.syncGen++
    if (artworkFetchProc.running) artworkFetchProc.running = false
    root.watchingList = []
    root.readingManga = []
    root.upcomingList = []
    root.seenDrops = { seen: {}, lastEp: {}, initialized: false }
    root.enrichMap = {}
    root.pendingMALAnime = null
    root.pendingMALManga = null
    root.pendingEnrichTarget = null
    root.enrichQueue = []
    root.simklCalendarMap = {}
    root.pendingSimklRaw = ""
    root.pendingSimklShowsRaw = ""
    root.simklAnimeDone = false
    root.simklShowsDone = false
    root.simklCalendarDone = false
    root.simklTvCalendarDone = false
    root.rawUserAvatar = ""
    root.rawUserBanner = ""
    root.artworkLocalMap = {}
    root.artworkFailedMap = {}
    root.artworkBatchUrls = []
    root.userAvatar = ""
    root.aniAvatar = ""
    root.malAvatar = ""
    root.userBanner = ""
    root.lastSyncText = ""
    root.syncError = ""
    root.isFetching = false
    root.tickerText = "Anime"
    root.saveCache()
  }

  // ------------------------------------------------------------- Data Fetching
  Process {
    id: aniListFetchProc
    running: false
    command: []
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        root.onAniListFetched(String(text || "").trim())
      }
    }
    onExited: function(exitCode) {
      root.isFetching = false
      if (exitCode === 63) {
        root.syncError = "AniList response exceeded size limit"
      } else if (exitCode !== 0 && !root.syncError) {
        root.syncError = "AniList API is down or unreachable"
      }
    }
  }

  Process {
    id: malFetchProc
    running: false
    command: []
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        root.onMALFetched(String(text || "").trim())
      }
    }
    onExited: function(exitCode) {
      if (exitCode === 63) {
        root.syncError = "MyAnimeList response exceeded size limit"
      }
      if (root.malGen === root.syncGen && root.pendingMALAnime === null) {
        if (exitCode !== 0 && !root.syncError) {
          root.syncError = "MyAnimeList is down or unreachable"
        }
        root.pendingMALAnime = false
        root.tryFinalizeMAL()
      }
    }
  }

  Process {
    id: malMangaFetchProc
    running: false
    command: []
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        root.onMALMangaFetched(String(text || "").trim())
      }
    }
    onExited: function(exitCode) {
      if (exitCode === 63) {
        root.syncError = "MyAnimeList response exceeded size limit"
      }
      if (root.malGen === root.syncGen && root.pendingMALManga === null) {
        root.pendingMALManga = false
        root.tryFinalizeMAL()
      }
    }
  }

  Process {
    id: malAvatarFetchProc
    running: false
    command: []
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        if (root.malGen !== root.syncGen) return
        var av = Logic.parseMALUserAvatar(String(text || ""))
        if (av) {
          root.rawUserAvatar = av
          root.malAvatar = root.artworkLocalMap[av] || ""
          if (!root.userAvatar) root.userAvatar = root.malAvatar
          root.queueArtworkFetch()
        }
      }
    }
  }

  Process {
    id: enrichProc
    running: false
    command: []
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        root.onEnrichFetched(String(text || "").trim())
      }
    }
    onExited: function(exitCode) {
      if (exitCode === 63) {
        root.syncError = "AniList response exceeded size limit"
      }
      if (exitCode !== 0 && root.malGen === root.syncGen && root.pendingEnrichTarget) {
        if (!root.syncError) {
          root.syncError = "AniList API is down or unreachable"
        }
        var target = root.pendingEnrichTarget
        root.pendingEnrichTarget = null
        root.enrichQueue = []
        if (target) root.finishMALSync(target.anime, target.manga)
      }
    }
  }

  Process {
    id: searchProc
    property int searchGen: 0
    running: false
    command: []
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var str = String(text || "")
        var nl = str.indexOf("\n")
        if (nl < 0) return
        var respGen = parseInt(str.substring(0, nl), 10)
        var body = str.substring(nl + 1).trim()
        root.onSearchFetched(body, respGen)
      }
    }
    onExited: function(exitCode) {
      if (!searchProc.running) {
        root.isSearching = false
      }
    }
  }

  // ------------------------------------------------------------- Artwork Cache Pipeline
  // Downloads remote covers, banners, and avatars in the background via curl with
  // strict transfer size limits (--max-filesize 2M) and proto=https enforcement,
  // storing them in owner-only stateDir/artwork/. Only verified local file://
  // paths are exposed to the UI shell to prevent unbounded network requests or
  // memory exhaustion during image decode.
  readonly property string artworkDownloadScript:
    "dir=\"$1\"; shift; " +
    "while [ \"$#\" -ge 2 ]; do " +
    "name=\"$1\"; url=\"$2\"; shift 2; " +
    "target=\"$dir/$name\"; " +
    "if [ -s \"$target\" ]; then printf '%s\\t%s\\n' \"$url\" \"$name\"; continue; fi; " +
    "tmp=\"$target.tmp.$$\"; " +
    "if curl -fsS --proto =https --max-time 10 --max-filesize 2M -o \"$tmp\" \"$url\" && mv \"$tmp\" \"$target\"; then " +
    "chmod 600 \"$target\" 2>/dev/null || true; " +
    "printf '%s\\t%s\\n' \"$url\" \"$name\"; " +
    "else rm -f \"$tmp\"; fi; " +
    "done"

  Process {
    id: artworkFetchProc
    running: false
    command: []
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        root.onArtworkBatchFinished(String(text || "").trim())
      }
    }
    onExited: function(exitCode) {
      artworkNextBatchTimer.restart()
    }
  }

  Timer {
    id: artworkNextBatchTimer
    interval: 50
    repeat: false
    onTriggered: root.queueArtworkFetch()
  }

  function artworkFilename(url) {
    if (!url || typeof url !== "string") return ""
    var h = 0
    for (var i = 0; i < url.length; i++) {
      h = ((h << 5) - h) + url.charCodeAt(i)
      h |= 0
    }
    var hex = (h >>> 0).toString(16)
    var ext = ".img"
    if (url.indexOf(".png") !== -1) ext = ".png"
    else if (url.indexOf(".webp") !== -1) ext = ".webp"
    else if (url.indexOf(".jpg") !== -1 || url.indexOf(".jpeg") !== -1) ext = ".jpg"
    return hex + ext
  }

  function queueArtworkFetch() {
    if (artworkFetchProc.running) return
    var toFetch = []
    var seen = {}
    var collect = function(u) {
      if (!u || typeof u !== "string" || u.indexOf("https://") !== 0 || seen[u]) return
      seen[u] = true
      if (root.artworkLocalMap && root.artworkLocalMap[u]) return
      if (root.artworkFailedMap && root.artworkFailedMap[u]) return
      var fn = artworkFilename(u)
      if (!fn) return
      toFetch.push(fn)
      toFetch.push(u)
    }

    if (root.rawUserAvatar) collect(root.rawUserAvatar)
    if (root.rawUserBanner) collect(root.rawUserBanner)
    if (root.customBanner && root.customBanner.indexOf("https://") === 0) collect(root.customBanner)

    var addFromList = function(list) {
      if (!list) return
      for (var i = 0; i < list.length; i++) {
        if (list[i] && list[i].rawCover) collect(list[i].rawCover)
      }
    }

    addFromList(root.watchingList)
    addFromList(root.readingManga)
    addFromList(root.upcomingList)
    addFromList(root.searchResults)

    if (toFetch.length === 0) return
    var batch = []
    for (var j = 1; j < toFetch.length; j += 2) {
      batch.push(toFetch[j])
    }
    root.artworkBatchUrls = batch
    artworkFetchProc.exec([
      "sh", "-c", root.artworkDownloadScript, "anisync-artwork", root.artworkDir
    ].concat(toFetch))
  }

  function onArtworkBatchFinished(rawText) {
    var lines = (rawText || "").split("\n")
    var updated = false
    var newMap = Object.assign({}, root.artworkLocalMap)
    var successMap = {}
    for (var i = 0; i < lines.length; i++) {
      var line = lines[i].trim()
      if (!line) continue
      var parts = line.split("\t")
      if (parts.length >= 2) {
        var u = parts[0]
        var name = parts[1]
        var localUrl = "file://" + root.artworkDir + "/" + name
        successMap[u] = true
        if (newMap[u] !== localUrl) {
          newMap[u] = localUrl
          updated = true
        }
      }
    }
    if (root.artworkBatchUrls && root.artworkBatchUrls.length > 0) {
      var newFailed = Object.assign({}, root.artworkFailedMap)
      for (var k = 0; k < root.artworkBatchUrls.length; k++) {
        var bUrl = root.artworkBatchUrls[k]
        if (!successMap[bUrl] && !newMap[bUrl]) {
          newFailed[bUrl] = true
        }
      }
      root.artworkFailedMap = newFailed
      root.artworkBatchUrls = []
    }
    if (updated) {
      root.artworkLocalMap = newMap
      root.applyLocalArtwork()
      root.saveCache()
    }
    artworkNextBatchTimer.restart()
  }

  function applyLocalArtwork() {
    if (root.rawUserAvatar) {
      var aLoc = root.artworkLocalMap[root.rawUserAvatar]
      root.userAvatar = aLoc ? aLoc : ""
      root.aniAvatar = root.userAvatar
      root.malAvatar = root.userAvatar
    }
    if (root.rawUserBanner) {
      var bLoc = root.artworkLocalMap[root.rawUserBanner]
      root.userBanner = bLoc ? bLoc : ""
    }
    root.watchingList = remapCovers(root.watchingList)
    root.readingManga = remapCovers(root.readingManga)
    root.upcomingList = remapCovers(root.upcomingList)
    root.searchResults = remapCovers(root.searchResults)
  }

  function remapCovers(list) {
    if (!list || list.length === 0) return []
    var out = []
    for (var i = 0; i < list.length; i++) {
      var it = list[i]
      var copy = Object.assign({}, it)
      if (it.rawCover) {
        copy.cover = root.artworkLocalMap[it.rawCover] || ""
      }
      out.push(copy)
    }
    return out
  }

  function prepList(list) {
    if (!list || list.length === 0) return []
    var out = []
    for (var i = 0; i < list.length; i++) {
      var it = list[i]
      var copy = Object.assign({}, it)
      copy.rawCover = it.cover || ""
      if (copy.cover && copy.cover.indexOf("file://") === 0) {
        // already local
      } else {
        copy.cover = root.artworkLocalMap[copy.rawCover] || ""
      }
      out.push(copy)
    }
    return out
  }

  // ------------------------------------------------------------- Simkl Processes
  Process {
    id: simklPinStartProc
    running: false
    command: []
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        if (!root.simklLinking) return
        var res = Logic.parseSimklPinStart(String(text || "").trim())
        if (!res.ok) {
          root.simklLinking = false
          root.syncError = res.error || "Could not start Simkl sign-in"
          return
        }
        root.simklUserCode = res.userCode
        root.simklPinExpiresAt = Math.floor(Date.now() / 1000) + res.expiresInSeconds
        pinPollTimer.interval = res.pollIntervalSecs * 1000
        pinPollTimer.restart()
        Quickshell.execDetached(["wl-copy", res.userCode])
        Quickshell.execDetached(["xdg-open", res.verificationUrl])
      }
    }
    onExited: function(exitCode) {
      if (!root.simklLinking) return
      if (exitCode === 63) {
        root.simklLinking = false
        root.syncError = "Simkl response exceeded size limit"
        return
      }
      if (exitCode !== 0 && !root.simklUserCode) {
        root.simklLinking = false
        if (!root.syncError) root.syncError = "Failed to connect to Simkl API"
      }
    }
  }

  Process {
    id: simklPinPollProc
    running: false
    command: []
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        if (!root.simklLinking || !root.simklUserCode) return
        var res = Logic.parseSimklPinPoll(String(text || "").trim())
        if (res.state === "authorized") {
          pinPollTimer.stop()
          root.simklLinking = false
          root.simklUserCode = ""
          root.simklPinExpiresAt = 0
          root.simklToken = res.accessToken
          root.provider = "simkl"
          root.userName = ""
          root.userAvatar = ""
          root.userBanner = ""
          root.saveSettings()
          root.resetAccount()
          Quickshell.execDetached([
            "omarchy-notification-send",
            "-g", "󰵪",
            "-u", "normal",
            "--app-name", "AniSync",
            "Simkl Connected!",
            "Your Simkl account is linked and synchronizing."
          ])
          root.sync()
        } else if (res.state === "expired") {
          root.stopSimklLink("Simkl code expired — try connecting again")
        }
        // pending: timer fires again
      }
    }
  }

  Timer {
    id: pinExpiryTimer
    interval: 1000
    repeat: true
    running: root.simklUserCode.length > 0
    onTriggered: {
      if (root.simklPinExpiresAt > 0 && Math.floor(Date.now() / 1000) >= root.simklPinExpiresAt) {
        root.stopSimklLink("Simkl code expired — try connecting again")
      }
    }
  }

  Timer {
    id: pinPollTimer
    interval: 5000
    repeat: true
    running: false
    onTriggered: {
      if (!root.simklUserCode || !root.simklClientId) return
      simklPinPollProc.exec([
        "curl", "-fsS", "--proto", "=https", "--max-time", "10",
        "--max-filesize", "1M",
        Logic.buildSimklPinPollUrl(root.simklUserCode, root.simklClientId)
      ])
    }
  }

  Process {
    id: simklProfileProc
    running: false
    command: []
    stdinEnabled: true
    onStarted: root.writeSimklToken(simklProfileProc)
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        if (root.simklGen !== root.syncGen) return
        var profile = Logic.parseSimklUserProfile(String(text || "").trim())
        if (profile.error) {
          root.syncError = profile.error
          return
        }
        root.userName = profile.userName
        if (profile.avatar) {
          root.rawUserAvatar = profile.avatar
          root.userAvatar = root.artworkLocalMap[profile.avatar] || ""
          root.queueArtworkFetch()
        }
        root.saveSettings()
        root.saveCache()
      }
    }
  }

  Process {
    id: simklCalendarProc
    running: false
    command: []
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        if (root.simklGen !== root.syncGen) return
        // Calendar is optional enrichment; failure yields an empty map.
        root.mergeSimklCalendar(String(text || "").trim())
        root.simklCalendarDone = true
        root.tryFinalizeSimkl()
      }
    }
    onExited: function(exitCode) {
      // curl failed entirely (offline etc.) — still mark done so the
      // pipeline isn't blocked; an empty calendar map is fine.
      if (!root.simklCalendarDone) {
        root.simklCalendarDone = true
        root.tryFinalizeSimkl()
      }
    }
  }

  Process {
    id: simklTvCalendarProc
    running: false
    command: []
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        if (root.simklGen !== root.syncGen) return
        root.mergeSimklCalendar(String(text || "").trim())
        root.simklTvCalendarDone = true
        root.tryFinalizeSimkl()
      }
    }
    onExited: function(exitCode) {
      if (!root.simklTvCalendarDone) {
        root.simklTvCalendarDone = true
        root.tryFinalizeSimkl()
      }
    }
  }

  function mergeSimklCalendar(rawText) {
    var map = Logic.parseSimklCalendar(rawText)
    for (var k in map) {
      if (Object.prototype.hasOwnProperty.call(map, k)) {
        if (Array.isArray(map[k])) {
          if (!root.simklCalendarMap[k]) {
            root.simklCalendarMap[k] = []
          }
          root.simklCalendarMap[k] = root.simklCalendarMap[k].concat(map[k])
          root.simklCalendarMap[k].sort(function(a, b) {
            return (a.airingAt || 0) - (b.airingAt || 0)
          })
        } else {
          root.simklCalendarMap[k] = map[k]
        }
      }
    }
  }

  Process {
    id: simklFetchProc
    running: false
    command: []
    stdinEnabled: true
    onStarted: root.writeSimklToken(simklFetchProc)
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        root.onSimklFetched(String(text || "").trim())
      }
    }
    onExited: function(exitCode) {
      if (root.simklGen !== root.syncGen) return
      if (exitCode === 63) {
        root.syncError = "Simkl response exceeded size limit"
      } else if (exitCode !== 0 && !root.syncError) {
        root.syncError = "Simkl API is down or unreachable"
      }
      if (!root.simklAnimeDone) {
        root.simklAnimeDone = true
        root.tryFinalizeSimkl()
      }
    }
  }

  Process {
    id: simklShowsFetchProc
    running: false
    command: []
    stdinEnabled: true
    onStarted: root.writeSimklToken(simklShowsFetchProc)
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        root.onSimklShowsFetched(String(text || "").trim())
      }
    }
    onExited: function(exitCode) {
      if (root.simklGen !== root.syncGen) return
      if (exitCode === 63) {
        root.syncError = "Simkl response exceeded size limit"
      } else if (exitCode !== 0 && !root.syncError) {
        root.syncError = "Simkl API is down or unreachable"
      }
      if (!root.simklShowsDone) {
        root.simklShowsDone = true
        root.tryFinalizeSimkl()
      }
    }
  }

  function startSimklLink() {
    if (!root.simklClientId) {
      root.syncError = "Simkl client ID not configured"
      return
    }
    root.simklUserCode = ""
    root.simklPinExpiresAt = 0
    root.simklLinking = true
    simklPinStartProc.exec([
      "curl", "-fsS", "--proto", "=https", "--max-time", "15",
      "--max-filesize", "1M",
      Logic.buildSimklPinStartUrl(root.simklClientId)
    ])
  }

  // Aborts an in-flight PIN link with an optional user-facing message.
  // Quickshell's Process has no kill(); setting running = false sends SIGTERM.
  function stopSimklLink(message) {
    pinPollTimer.stop()
    if (simklPinStartProc.running) simklPinStartProc.running = false
    if (simklPinPollProc.running) simklPinPollProc.running = false
    root.simklUserCode = ""
    root.simklPinExpiresAt = 0
    root.simklLinking = false
    if (message) root.syncError = message
  }

  function unlinkSimkl(message) {
    // Invalidate in-flight requests before clearing state: their callbacks
    // would otherwise overwrite the unlink result (revoked message, profile).
    root.syncGen++
    pinPollTimer.stop()
    if (simklPinStartProc.running) simklPinStartProc.running = false
    if (simklPinPollProc.running) simklPinPollProc.running = false
    if (simklFetchProc.running) simklFetchProc.running = false
    if (simklShowsFetchProc.running) simklShowsFetchProc.running = false
    if (simklCalendarProc.running) simklCalendarProc.running = false
    if (simklTvCalendarProc.running) simklTvCalendarProc.running = false
    if (simklProfileProc.running) simklProfileProc.running = false
    if (artworkFetchProc.running) artworkFetchProc.running = false
    root.simklToken = ""
    root.simklUserCode = ""
    root.simklPinExpiresAt = 0
    root.simklLinking = false
    root.userName = ""
    root.userAvatar = ""
    root.rawUserAvatar = ""
    root.rawUserBanner = ""
    root.saveSettings()
    if (message) {
      root.isFetching = false
      root.syncError = message
      root.updateTicker()
    } else {
      root.resetAccount()
    }
  }

  function openUrl(url) {
    if (!url) return
    var u = String(url).trim()
    if (u.indexOf("https://") !== 0 && u.indexOf("http://") !== 0) return
    Quickshell.execDetached(["xdg-open", u])
  }

  function copyUrl(url) {
    if (!url) return
    var u = String(url).trim()
    if (u.indexOf("https://") !== 0 && u.indexOf("http://") !== 0) return
    Quickshell.execDetached(["wl-copy", u])
  }

  function finalizeSync() {
    root.isFetching = false
    var now = new Date()
    var hours = now.getHours()
    var mins = now.getMinutes()
    var ampm = hours >= 12 ? "PM" : "AM"
    var h12 = hours % 12 || 12
    var mStr = mins < 10 ? "0" + mins : String(mins)
    root.lastSyncText = h12 + ":" + mStr + " " + ampm
    root.updateTicker()
    root.saveCache()
  }

  // Per-sync cap on drop notifications. Each notification is a detached
  // process plus a daemon message, so an unbounded show count must not
  // flood either; overflow is coalesced into one summary notice.
  readonly property int maxDropNotifications: 20

  // Groups new drops per show and sends one notification per show.
  // Drops from detectDrops are range-aggregated (episodeStart/episodeEnd/count).
  function notifyNewDrops(newDrops) {
    if (!root.notifyOnRelease || !newDrops || newDrops.length === 0) return
    if (!root.seenDrops.seen) root.seenDrops.seen = {}
    var groups = {}
    for (var i = 0; i < newDrops.length; i++) {
      var drop = newDrops[i]
      root.seenDrops.seen[drop.id] = Math.floor(Date.now() / 1000)
      var startEp = drop.episodeStart !== undefined ? drop.episodeStart : drop.episode
      var endEp = drop.episodeEnd !== undefined ? drop.episodeEnd : drop.episode
      var g = groups[drop.mediaId]
      if (!g) {
        g = groups[drop.mediaId] = {
          title: drop.title,
          cover: drop.cover,
          siteUrl: drop.siteUrl,
          count: 0,
          minEp: startEp,
          maxEp: endEp
        }
      }
      g.count += drop.count > 0 ? drop.count : 1
      if (startEp < g.minEp) g.minEp = startEp
      if (endEp > g.maxEp) g.maxEp = endEp
    }
    var mediaKeys = []
    for (var mediaKey in groups) {
      if (Object.prototype.hasOwnProperty.call(groups, mediaKey)) mediaKeys.push(mediaKey)
    }
    for (var n = 0; n < mediaKeys.length && n < root.maxDropNotifications; n++) {
      root.sendDropNotification(groups[mediaKeys[n]])
    }
    if (mediaKeys.length > root.maxDropNotifications) {
      root.sendOverflowNotification(mediaKeys.length - root.maxDropNotifications)
    }
  }

  function sync() {
    if (!root.ready) return
    // Anilist/MAL key off a public username; Simkl keys off the OAuth token.
    if (!root.userName && !(root.provider === "simkl" && root.simklToken)) return
    root.syncGen++
    root.isFetching = true
    root.syncError = ""
    root.pendingMALAnime = null
    root.pendingMALManga = null
    root.pendingEnrichTarget = null
    root.enrichQueue = []
    // Retry artwork that failed earlier (offline start, timeout, transient 404):
    // queueArtworkFetch skips failed URLs for the session otherwise.
    root.artworkFailedMap = {}

    if (root.provider === "anilist") {
      root.aniListGen = root.syncGen
      var payload = Logic.buildAniListUserQuery(root.userName)
      // exec() restarts the process if a previous sync is still in flight;
      // command= + running=true would silently no-op on a live process
      aniListFetchProc.exec([
        "curl", "-fsS", "--proto", "=https", "--max-time", "15",
        "--max-filesize", "10M",
        "-X", "POST", "https://graphql.anilist.co",
        "-H", "Content-Type: application/json",
        "-H", "User-Agent: " + root.userAgent,
        "-d", payload
      ])
    } else if (root.provider === "simkl") {
      if (!root.simklToken) {
        root.isFetching = false
        return
      }
      root.simklGen = root.syncGen
      simklAnimeDone = false
      simklShowsDone = false
      simklCalendarDone = false
      simklTvCalendarDone = false
      simklCalendarMap = {}
      pendingSimklRaw = ""
      pendingSimklShowsRaw = ""
      // Watchlist (anime + TV), public calendars and the profile refresh run in
      // parallel. The first four gate finalize; the profile refresh is
      // opportunistic. Cadence follows checkIntervalMins.
      simklFetchProc.exec(root.simklCurl([
        "--max-filesize", "10M",
        "-H", "User-Agent: " + root.userAgent,
        "-H", "simkl-api-key: " + root.simklClientId,
        "-w", "\\n%{http_code}",
        Logic.buildSimklListUrl("anime", root.simklClientId)
      ]))
      simklShowsFetchProc.exec(root.simklCurl([
        "--max-filesize", "10M",
        "-H", "User-Agent: " + root.userAgent,
        "-H", "simkl-api-key: " + root.simklClientId,
        "-w", "\\n%{http_code}",
        Logic.buildSimklListUrl("shows", root.simklClientId)
      ]))
      simklCalendarProc.exec([
        "curl", "-fsS", "--proto", "=https", "--max-time", "15",
        "--max-filesize", "10M",
        "-H", "User-Agent: " + root.userAgent,
        Logic.buildSimklCalendarUrl()
      ])
      // TV calendar is a second public CDN file, not a token-scoped call.
      simklTvCalendarProc.exec([
        "curl", "-fsS", "--proto", "=https", "--max-time", "15",
        "--max-filesize", "15M",
        "-H", "User-Agent: " + root.userAgent,
        Logic.buildSimklTvCalendarUrl()
      ])
      // Profile refresh is opportunistic (name/avatar may have changed).
      simklProfileProc.exec(root.simklCurl([
        "--max-filesize", "1M",
        "-X", "POST",
        "-H", "User-Agent: " + root.userAgent,
        "-H", "Content-Type: application/json",
        "-H", "simkl-api-key: " + root.simklClientId,
        "-d", "",
        Logic.buildSimklUserSettingsUrl(root.simklClientId)
      ]))
    } else {
      root.malGen = root.syncGen
      malFetchProc.exec([
        "curl", "-fsS", "--proto", "=https", "--max-time", "15",
        "--max-filesize", "10M",
        "-A", "Mozilla/5.0 (X11; Linux x86_64)",
        "https://myanimelist.net/animelist/" + encodeURIComponent(root.userName) + "/load.json?status=1"
      ])

      malMangaFetchProc.exec([
        "curl", "-fsS", "--proto", "=https", "--max-time", "15",
        "--max-filesize", "10M",
        "-A", "Mozilla/5.0 (X11; Linux x86_64)",
        "https://myanimelist.net/mangalist/" + encodeURIComponent(root.userName) + "/load.json?status=1"
      ])

      malAvatarFetchProc.exec([
        "curl", "-fsS", "--proto", "=https", "--max-time", "15",
        "--max-filesize", "2M",
        "-A", "Mozilla/5.0 (X11; Linux x86_64)",
        "https://myanimelist.net/profile/" + encodeURIComponent(root.userName)
      ])
    }
  }

  function onAniListFetched(rawText) {
    if (root.aniListGen !== root.syncGen) return
    root.isFetching = false
    if (!rawText) {
      if (!root.syncError) root.syncError = "AniList API is down or unreachable"
      return
    }

    var parsed = Logic.parseAniListResponse(rawText, root.seenDrops)
    if (parsed.error) {
      // Keep cached data visible; surface the error instead of wiping the UI
      root.syncError = parsed.error
      return
    }

    root.watchingList = root.prepList(parsed.watchingAnime)
    root.readingManga = root.prepList(parsed.readingManga)
    root.upcomingList = root.prepList(parsed.upcomingAnime)
    if (parsed.updatedTrackerState) {
      root.seenDrops = parsed.updatedTrackerState
    }
    if (parsed.userAvatar) {
      root.rawUserAvatar = parsed.userAvatar
      root.userAvatar = root.artworkLocalMap[parsed.userAvatar] || ""
      root.aniAvatar = root.userAvatar
    }
    if (parsed.userBanner) {
      root.rawUserBanner = parsed.userBanner
      root.userBanner = root.artworkLocalMap[parsed.userBanner] || ""
    }

    root.notifyNewDrops(parsed.newDrops)
    root.finalizeSync()
    root.queueArtworkFetch()
  }

  function onMALFetched(rawText) {
    if (root.malGen !== root.syncGen) return
    if (!rawText) {
      if (!root.syncError) root.syncError = "MyAnimeList is down or unreachable"
      root.pendingMALAnime = false
      root.tryFinalizeMAL()
      return
    }
    var malList = Logic.parseMALListResponse(rawText)
    root.pendingMALAnime = malList.error ? false : malList
    if (malList.error && !root.syncError) root.syncError = malList.error
    root.tryFinalizeMAL()
  }

  function onMALMangaFetched(rawText) {
    if (root.malGen !== root.syncGen) return
    if (!rawText) {
      root.pendingMALManga = false
      root.tryFinalizeMAL()
      return
    }
    var malMList = Logic.parseMALMangaResponse(rawText)
    root.pendingMALManga = malMList.error ? false : malMList
    if (malMList.error && !root.syncError) root.syncError = malMList.error
    root.tryFinalizeMAL()
  }

  function tryFinalizeMAL() {
    if (root.malGen !== root.syncGen) return
    if (root.pendingMALAnime === null || root.pendingMALManga === null) return

    // On provider fetch failure, keep previously cached lists visible
    var animeList = root.pendingMALAnime === false ? root.watchingList : root.pendingMALAnime
    var mangaList = root.pendingMALManga === false ? root.readingManga : root.pendingMALManga

    // Resolve missing or stale airing schedules via AniList (exact MAL ID lookup).
    // A cached RELEASING show is re-queried once its last known airing time passed,
    // so countdowns and drop detection keep advancing through the season.
    var nowSec = Math.floor(Date.now() / 1000)
    var needed = []
    if (root.pendingMALAnime !== false) {
      for (var i = 0; i < animeList.length; i++) {
        var it = animeList[i]
        if (it.status !== "RELEASING") continue
        var cached = root.enrichMap[String(it.mediaId)]
        var needsRefresh = !cached ||
          (cached.status === "RELEASING" && (!cached.airingAt || cached.airingAt <= nowSec))
        if (needsRefresh) {
          needed.push(it.mediaId)
        }
      }
    }

    if (needed.length > 0) {
      root.pendingEnrichTarget = { anime: animeList, manga: mangaList }
      // Chunk IDs into batches of 50 (AniList perPage cap); one request per chunk
      root.enrichQueue = []
      for (var c = 0; c < needed.length; c += 50) {
        root.enrichQueue.push(needed.slice(c, c + 50))
      }
      root.fetchNextEnrichChunk()
      return
    }

    root.finishMALSync(animeList, mangaList)
  }

  function fetchNextEnrichChunk() {
    var chunk = root.enrichQueue[0]
    enrichProc.exec([
      "curl", "-fsS", "--proto", "=https", "--max-time", "15",
      "--max-filesize", "2M",
      "-X", "POST", "https://graphql.anilist.co",
      "-H", "Content-Type: application/json",
      "-H", "User-Agent: " + root.userAgent,
      "-d", Logic.buildAniListMalEnrichQuery(chunk)
    ])
  }

  function onEnrichFetched(rawText) {
    if (root.malGen !== root.syncGen) return
    if (!rawText && !root.syncError) {
      root.syncError = "Could not reach AniList for airing schedules"
    }
    var map = Logic.parseEnrichResponse(rawText)
    if (map.error && !root.syncError) {
      root.syncError = map.error
    }
    for (var k in map) {
      if (k !== "error" && Object.prototype.hasOwnProperty.call(map, k)) {
        root.enrichMap[k] = map[k]
      }
    }
    root.enrichQueue.shift()
    if (root.enrichQueue.length > 0) {
      root.fetchNextEnrichChunk()
      return
    }
    var target = root.pendingEnrichTarget
    root.pendingEnrichTarget = null
    if (target) root.finishMALSync(target.anime, target.manga)
  }

  function finishMALSync(animeList, mangaList) {
    // Both provider fetches failed this cycle: keep the previous lists and
    // tracker untouched (no prune, no success timestamp, no cache write).
    if (root.pendingMALAnime === false && root.pendingMALManga === false) {
      root.isFetching = false
      root.updateTicker()
      return
    }

    if (root.pendingMALAnime !== false) {
      var res = Logic.applyEnrichment(animeList, root.enrichMap)
      root.watchingList = root.prepList(res.anime)
      root.upcomingList = root.prepList(res.upcoming)

      var drops = Logic.detectDrops(res.anime, root.seenDrops)
      root.seenDrops = drops.updatedTrackerState
      root.notifyNewDrops(drops.newDrops)
    }

    if (root.pendingMALManga !== false) {
      root.readingManga = root.prepList(mangaList)
    }

    root.finalizeSync()
    root.queueArtworkFetch()
  }

  // ------------------------------------------------------------- Simkl Sync Pipeline

  // The bearer token is never passed as a curl argument: /proc/<pid>/cmdline is
  // world-readable, so any local user could read the linked account token from
  // the command line. The token goes to this wrapper's stdin (Process.write)
  // and curl reads the header from stdin with -H @- instead.
  readonly property string simklCurlWrapper: "read -r _tok || exit 1; " +
    "printf '%s\\n' \"Authorization: Bearer $_tok\" | " +
    "curl -fsS --proto =https --max-time 15 -H @- \"$@\""

  function simklCurl(args) {
    return ["sh", "-c", root.simklCurlWrapper, "anisync-simkl"].concat(args)
  }

  // Line breaks would let a malformed stored token smuggle extra headers into
  // the stdin header stream; strip them before writing.
  function writeSimklToken(proc) {
    var tok = String(root.simklToken || "").replace(/[\r\n]/g, "")
    proc.write(tok + "\n")
  }

  function onSimklFetched(rawText) {
    if (root.simklGen !== root.syncGen) return
    var split = Logic.splitCurlHttpStatus(rawText)

    // 401 = token revoked from the Simkl dashboard: drop it and force re-link.
    if (split.status === "401" || split.status === "403") {
      unlinkSimkl("Simkl connection revoked — reconnect your account")
      return
    }

    if (split.status === "429") {
      if (!root.syncError) root.syncError = "Simkl rate limit reached — retry shortly"
    } else if (split.status && split.status.indexOf("5") === 0) {
      if (!root.syncError) root.syncError = "Simkl API is down or unreachable"
    }

    root.pendingSimklRaw = split.body || ""
    simklAnimeDone = true
    tryFinalizeSimkl()
  }

  function onSimklShowsFetched(rawText) {
    if (root.simklGen !== root.syncGen) return
    var split = Logic.splitCurlHttpStatus(rawText)
    if (split.status === "401" || split.status === "403") {
      unlinkSimkl("Simkl connection revoked — reconnect your account")
      return
    }

    if (split.status === "429") {
      if (!root.syncError) root.syncError = "Simkl rate limit reached — retry shortly"
    } else if (split.status && split.status.indexOf("5") === 0) {
      if (!root.syncError) root.syncError = "Simkl API is down or unreachable"
    }

    root.pendingSimklShowsRaw = split.body || ""
    simklShowsDone = true
    tryFinalizeSimkl()
  }

  function tryFinalizeSimkl() {
    if (root.simklGen !== root.syncGen) return
    if (!root.simklToken) return
    if (!simklAnimeDone || !simklShowsDone || !simklCalendarDone || !simklTvCalendarDone) return

    var animeRaw = root.pendingSimklRaw
    var showsRaw = root.pendingSimklShowsRaw
    root.pendingSimklRaw = ""
    root.pendingSimklShowsRaw = ""

    // Both list fetches failed (network etc.): keep cached lists visible.
    if (!animeRaw && !showsRaw) {
      finalizeSimklFailure(root.syncError || "Simkl API is down or unreachable")
      return
    }

    // Single parse pass with the full calendars available — schedules
    // resolve correctly regardless of which fetch landed first.
    var animeParsed = animeRaw ? Logic.parseSimklResponse(animeRaw, null, root.simklCalendarMap, "anime") : null
    var showsParsed = showsRaw ? Logic.parseSimklResponse(showsRaw, null, root.simklCalendarMap, "shows") : null

    if (animeParsed && animeParsed.error) animeParsed = null
    if (showsParsed && showsParsed.error) showsParsed = null

    if (!animeParsed && !showsParsed) {
      finalizeSimklFailure("Invalid Simkl response format")
      return
    }

    var combined = []
    var upcoming = []

    if (animeParsed) {
      combined = combined.concat(animeParsed.watchingAnime)
      upcoming = upcoming.concat(animeParsed.upcomingAnime)
    }
    if (showsParsed) {
      combined = combined.concat(showsParsed.watchingAnime)
      upcoming = upcoming.concat(showsParsed.upcomingAnime)
    }

    upcoming.sort(function(a, b) {
      return (a.airingAt || 0) - (b.airingAt || 0)
    })
    combined.sort(function(a, b) {
      var nowSec = Math.floor(Date.now() / 1000)
      var aHasAiring = (a.airingAt && a.airingAt > nowSec) ? 1 : 0
      var bHasAiring = (b.airingAt && b.airingAt > nowSec) ? 1 : 0
      if (aHasAiring !== bHasAiring) return bHasAiring - aHasAiring
      if (aHasAiring && bHasAiring) return a.airingAt - b.airingAt
      if (a.status === "RELEASING" && b.status !== "RELEASING") return -1
      if (b.status === "RELEASING" && a.status !== "RELEASING") return 1
      return String(a.title).localeCompare(String(b.title))
    })

    root.watchingList = root.prepList(combined)
    root.readingManga = []
    root.upcomingList = root.prepList(upcoming)

    var drops = Logic.detectDrops(combined, root.seenDrops)
    root.seenDrops = drops.updatedTrackerState
    root.notifyNewDrops(drops.newDrops)
    root.finalizeSync()
    root.queueArtworkFetch()
  }

  function finalizeSimklFailure(message) {
    if (!root.syncError) root.syncError = message
    root.isFetching = false
    root.updateTicker()
  }

  function search(query) {
    if (!query || query.trim().length === 0) {
      clearSearch()
      return
    }
    searchProc.searchGen++
    var reqGen = searchProc.searchGen
    root.isSearching = true
    var payload = Logic.buildAniListSearchQuery(query.trim())
    searchProc.exec([
      "sh", "-c", "printf '%s\\n' \"$1\"; exec curl -fsS --proto =https --max-time 10 --max-filesize 2M -X POST https://graphql.anilist.co -H 'Content-Type: application/json' -H 'User-Agent: " + root.userAgent + "' -d \"$2\"",
      "anisync-search", String(reqGen), payload
    ])
  }

  function clearSearch() {
    searchProc.searchGen++
    if (searchProc.running) {
      searchProc.running = false
    }
    root.searchResults = []
    root.isSearching = false
  }

  function onSearchFetched(rawText, reqGen) {
    if (reqGen !== searchProc.searchGen) return
    root.isSearching = false
    if (!rawText) return
    var list = Logic.parseSearchResponse(rawText)
    root.searchResults = root.prepList(list)
    root.queueArtworkFetch()
  }

  readonly property string notificationWrapperScript:
    "dir=\"$1\"; target=\"$2\"; url=\"$3\"; shift 3; " +
    "if [ ! -s \"$target\" ] && [ -n \"$url\" ]; then " +
    "mkdir -p \"$dir\" && chmod 700 \"$dir\" 2>/dev/null || true; " +
    "tmp=\"$target.tmp.$$\"; " +
    "if curl -fsS --proto =https --max-time 6 --max-filesize 2M -o \"$tmp\" \"$url\" && mv \"$tmp\" \"$target\"; then " +
    "chmod 600 \"$target\" 2>/dev/null || true; " +
    "else rm -f \"$tmp\"; fi; " +
    "fi; " +
    "if [ -s \"$target\" ]; then " +
    "exec omarchy-notification-send --image \"file://$target\" \"$@\"; " +
    "else " +
    "exec omarchy-notification-send \"$@\"; " +
    "fi"

  function sendDropNotification(drop) {
    var title
    if (drop.count > 1) {
      var epRange = drop.minEp === drop.maxEp
        ? "Ep " + drop.minEp
        : "Ep " + drop.minEp + "\u2013" + drop.maxEp
      title = drop.count + " New Episodes: " + drop.title + " (" + epRange + ")"
    } else {
      title = "New Episode: " + drop.title + " Ep " + drop.maxEp
    }
    var desc = "Now streaming! Click to open."
    var targetPath = ""
    var remoteUrl = ""
    if (drop.cover && typeof drop.cover === "string") {
      var c = drop.cover.trim()
      if (c.indexOf("file://") === 0) {
        targetPath = c.slice(7)
      } else if (c.indexOf("/") === 0) {
        targetPath = c
      } else if (c.indexOf("https://") === 0) {
        remoteUrl = c
        var fn = root.artworkFilename(c)
        if (fn) targetPath = root.artworkDir + "/" + fn
      }
    }

    var args = [
      "-g", "󰵪",
      "-u", "normal",
      "--app-name", "AniSync",
      title,
      desc
    ]
    if (drop.siteUrl && (String(drop.siteUrl).indexOf("https://") === 0 || String(drop.siteUrl).indexOf("http://") === 0)) {
      args.push("--exec", "xdg-open", String(drop.siteUrl))
    }

    Quickshell.execDetached([
      "sh", "-c", root.notificationWrapperScript,
      "anisync-drop-notif",
      root.artworkDir,
      targetPath,
      remoteUrl
    ].concat(args))
  }

  function testNotification() {
    Quickshell.execDetached([
      "omarchy-notification-send",
      "-g", "󰵪",
      "-u", "normal",
      "--app-name", "AniSync",
      "AniSync Connected!",
      "Notifications are active. You will receive alerts when new episodes air."
    ])
  }

  // One coalesced notice for shows beyond maxDropNotifications. All overflow
  // drops are already marked seen, so this is informational only.
  function sendOverflowNotification(remaining) {
    if (remaining <= 0) return
    Quickshell.execDetached([
      "omarchy-notification-send",
      "-g", "󰵪",
      "-u", "low",
      "--app-name", "AniSync",
      remaining + " more shows have new episodes",
      "Open your list to catch up."
    ])
  }

  readonly property string barIcon: "󰵪 "

  function updateTicker() {
    if (root.upcomingList && root.upcomingList.length > 0) {
      var next = root.upcomingList[0]
      if (root.tickerMode === "time") {
        root.tickerText = Logic.formatCountdown(next.airingAt)
      } else {
        root.tickerText = Logic.formatShortTicker(next)
      }
      return
    }
    if (root.watchingList && root.watchingList.length > 0) {
      root.tickerText = root.watchingList.length + " Watching"
      return
    }
    // Provider-aware idle label: "Anime" is wrong when tracking TV too.
    if (root.provider === "simkl") {
      root.tickerText = "Simkl"
      return
    }
    root.tickerText = "Anime"
  }

  // Groups new drops per show and sends one notification per show.

  // ------------------------------------------------------------- Periodic Timers
  Timer {
    id: autoSyncTimer
    interval: root.checkIntervalMins > 0 ? (root.checkIntervalMins * 60 * 1000) : 86400000
    repeat: true
    running: root.checkIntervalMins > 0
    onTriggered: root.sync()
  }

  Timer {
    id: tickerCountdownTimer
    interval: 30000 // Update countdown string every 30 seconds
    repeat: true
    running: true
    onTriggered: root.updateTicker()
  }

  // ------------------------------------------------------------- Top Bar UI
  // Left/right bars get a square icon-only slot: the ticker needs a horizontal
  // run of room and would clip in a bar only `barSize` wide. Hover still
  // carries the ticker text.
  implicitWidth: root.vertical ? root.barSize : button.implicitWidth
  implicitHeight: root.vertical ? root.barSize : button.implicitHeight
  visible: button.visible

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.vertical || root.tickerMode === "icon" ? "󰵪" : (root.barIcon + (root.tickerText || "Anime"))
    tooltipText: {
      if (root.upcomingList && root.upcomingList.length > 0) {
        return Logic.formatShortTicker(root.upcomingList[0])
      }
      return root.tickerText ? root.tickerText : "AniSync"
    }

    onPressed: function(b) {
      if (b === Qt.RightButton) {
        root.sync()
      } else {
        root.toggle()
      }
    }
  }

  // ------------------------------------------------------------- Popup Drawer Anchor
  KeyboardPanel {
    id: popup
    anchorItem: button
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: Style.space(440)
    contentHeight: Style.space(500)

    onOpenChanged: {
      if (root.popupOpen !== popup.open) {
        root.popupOpen = popup.open
      }
    }

    PopupView {
      id: popupView
      host: root
      anchors.fill: parent
    }
  }

  // ------------------------------------------------------------- IPC Handler
  IpcHandler {
    target: "akshad135.anisync"

    function open(): void { root.open() }
    function close(): void { root.close() }
    function toggle(): void { root.toggle() }
    function refresh(): void { root.sync() }
    function sync(): void { root.sync() }
  }

  Component.onCompleted: {
    ensureDirProc.running = true
  }
}
