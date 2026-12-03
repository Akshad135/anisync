import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "ReleaseLogic.js" as Logic

Item {
  id: root
  focus: true
  Keys.priority: Keys.AfterItem
  Keys.onPressed: function(event) {
    if (event.key === Qt.Key_Escape) {
      if (root.isSettingsOpen) {
        root.isSettingsOpen = false
      } else if (host && host.close) {
        host.close()
      }
      event.accepted = true
    }
  }

  Component.onCompleted: root.forceActiveFocus()

  // Injected from BarWidget host
  property var host: null
  property bool showAnime: host ? host.showAnime : true
  property bool showManga: host ? host.showManga : true
  property var upcomingList: host ? host.upcomingList : []
  property var watchingList: host ? host.watchingList : []
  property var readingManga: host ? host.readingManga : []
  property var searchResults: host ? host.searchResults : []
  property bool isFetching: host ? host.isFetching : false
  property bool isSearching: host ? host.isSearching : false
  property string lastSyncText: host ? host.lastSyncText : ""
  property string provider: host ? host.provider : "anilist"
  property string userName: host ? host.userName : ""
  property string userAvatar: host ? host.userAvatar : ""
  property string userBanner: host ? host.userBanner : ""
  property string customBanner: host ? host.customBanner : ""
  property string syncError: host ? host.syncError : ""
  property string simklToken: host ? host.simklToken : ""
  property string simklUserCode: host ? host.simklUserCode : ""
  property bool simklLinking: host ? host.simklLinking : false
  property int simklPinExpiresAt: host ? host.simklPinExpiresAt : 0
  property bool notifyOnRelease: host ? host.notifyOnRelease : true
  property bool notifyManga: host ? host.notifyManga : true
  property int checkIntervalMins: host ? host.checkIntervalMins : 30
  property string tickerMode: host ? (host.tickerMode || "full") : "full"

  // Tick every 15s to refresh countdown strings
  property int tickCounter: 0
  Timer {
    interval: 15000
    running: true
    repeat: true
    onTriggered: root.tickCounter++
  }

  // Computed properties
  // Simkl connects via PIN (token), not username — "Sync" is
  // enabled whenever a token exists even though userName is fetched automatically.
  readonly property bool canSync: (root.draftProvider === "simkl" ? root.simklToken.length > 0 : root.draftUserName.trim().length > 0)
  // Header display name: the connected account's name; for Simkl it arrives
  // asynchronously from /users/settings, so fall back cleanly until then.
  readonly property string displayUserName: {
    if (root.userName.trim().length > 0) return root.userName.trim()
    if (root.provider === "simkl") return "Simkl"
    return "AniSync"
  }

  // Simkl has no manga tracking: hide the Manga tab while that provider is active.
  readonly property bool mangaAvailable: root.provider !== "simkl"

  readonly property string activeBanner: {
    var cb = root.customBanner ? root.customBanner.trim() : ""
    if (cb.length > 0) {
      if (cb.indexOf("file://") === 0) return cb
      if (cb.indexOf("/") === 0) return "file://" + cb
      // Remote banners are only used once the artwork pipeline cached them;
      // until then fall through to account artwork instead of a blank header.
      if (cb.indexOf("https://") === 0 && host && host.artworkLocalMap && host.artworkLocalMap[cb]) {
        return host.artworkLocalMap[cb]
      }
    }
    if (root.userBanner && root.userBanner.trim().length > 0) return root.userBanner.trim()
    if (root.watchingList && root.watchingList.length > 0 && root.watchingList[0].cover) {
      return root.watchingList[0].cover
    }
    return ""
  }

  // Main panels: Library (anime + TV), Manga, Explore
  readonly property var mainTabsModel: {
    var list = []
    if (root.showAnime) list.push({ id: "anime", label: "Library", icon: "󰿎" })
    if (root.showManga && root.mangaAvailable) list.push({ id: "manga", label: "Manga", icon: "󰂿" })
    list.push({ id: "explore", label: "Explore", icon: "󰍉" })
    return list
  }

  property string activeTabId: "anime"
  property string previousTabId: "anime"
  property bool isSettingsOpen: false
  property string selectedProviderTab: root.provider || "anilist"

  // Draft form state: edited freely in Settings, only committed on "Save & Sync".
  // Browsing tabs or typing never touches the live provider/userName state.
  property string draftProvider: root.provider
  property string draftUserName: root.userName
  property string draftCustomBanner: root.customBanner
  property bool draftShowAnime: root.showAnime
  property bool draftShowManga: root.showManga
  property bool draftNotifyOnRelease: root.notifyOnRelease
  property bool draftNotifyManga: root.notifyManga
  property string draftTickerMode: root.tickerMode
  property int draftCheckIntervalMins: root.checkIntervalMins

  // Re-syncs drafts from committed state. Called when the settings panel opens
  // and whenever the whole popup reopens, so abandoned edits never leak.
  function beginDrafts() {
    if (root.simklLinking || root.simklUserCode.length > 0) {
      root.selectedProviderTab = "simkl"
    } else {
      root.selectedProviderTab = root.provider || "anilist"
    }
    root.draftProvider = root.selectedProviderTab
    settingsPanelItem.activeAccountTab = root.selectedProviderTab
    if (root.selectedProviderTab === "simkl") {
      root.draftUserName = ""
      userInput.text = ""
    } else {
      var u = (root.selectedProviderTab === root.provider) ? root.userName : ""
      root.draftUserName = u
      userInput.text = u
    }
    root.draftCustomBanner = root.customBanner
    bannerInput.text = root.customBanner
    root.draftShowAnime = root.showAnime
    root.draftShowManga = root.showManga
    root.draftNotifyOnRelease = root.notifyOnRelease
    root.draftNotifyManga = root.notifyManga
    root.draftTickerMode = root.tickerMode
    root.draftCheckIntervalMins = root.checkIntervalMins
  }

  onProviderChanged: {
    root.selectedProviderTab = root.provider || "anilist"
    root.draftProvider = root.provider
    if (root.provider === "simkl") {
      settingsPanelItem.activeAccountTab = "simkl"
      root.draftUserName = ""
      userInput.text = ""
    } else {
      root.draftUserName = root.userName
      userInput.text = root.userName
      settingsPanelItem.activeAccountTab = root.provider
    }
  }

  onUserNameChanged: {
    if (root.provider !== "simkl") {
      root.draftUserName = root.userName
      userInput.text = root.userName
    }
  }

  onIsSettingsOpenChanged: {
    if (root.isSettingsOpen) root.beginDrafts()
  }

  onShowAnimeChanged: {
    if (!root.showAnime && root.activeTabId === "anime") {
      root.activeTabId = (root.showManga && root.mangaAvailable) ? "manga" : "explore"
    }
  }

  onShowMangaChanged: {
    if (!root.showManga && root.activeTabId === "manga") {
      root.activeTabId = root.showAnime ? "anime" : "explore"
    }
  }

  onMangaAvailableChanged: {
    if (!root.mangaAvailable && root.activeTabId === "manga") {
      root.activeTabId = root.showAnime ? "anime" : "explore"
    }
  }

  readonly property color colForeground: Commons.Color.foreground
  readonly property color colAccent: Commons.Color.accent
  readonly property color colDim: Qt.darker(Commons.Color.foreground, 1.4)
  readonly property color colMuted: Qt.darker(Commons.Color.foreground, 1.7)
  readonly property color colCardBg: Style.normalFillFor(Commons.Color.foreground, Commons.Color.accent)
  readonly property color colBorder: Style.normalBorderFor(Commons.Color.foreground, Commons.Color.accent)
  readonly property string fontFamily: host && host.bar ? host.bar.fontFamily : Style.font.family

  implicitWidth: Style.space(430)
  implicitHeight: Style.space(490)

  ColumnLayout {
    anchors.fill: parent
    spacing: Style.space(8)

    // ------------------------------------------------------------- Header with Dynamic Banner Backdrop
    Rectangle {
      Layout.fillWidth: true
      Layout.preferredHeight: Style.space(48)
      radius: Style.cornerRadius
      clip: true
      color: "transparent"
      border.color: Util.alpha(colBorder, 0.25)
      border.width: 1

      // 1) Dynamic Themed Gradient (always active, harmonizes with current theme colors)
      Rectangle {
        anchors.fill: parent
        gradient: Gradient {
          orientation: Gradient.Horizontal
          GradientStop { position: 0.0; color: Util.alpha(colAccent, 0.22) }
          GradientStop { position: 0.45; color: Util.alpha(colAccent, 0.08) }
          GradientStop { position: 1.0; color: Util.alpha(colForeground, 0.03) }
        }
      }

      // 2) Banner Background Image (Custom -> AniList User Banner -> Top Watching Anime Fallback)
      Image {
        anchors.fill: parent
        source: root.activeBanner
        fillMode: Image.PreserveAspectCrop
        sourceSize: Qt.size(Style.space(440), Style.space(160))
        asynchronous: true
        opacity: 0.32
        visible: root.activeBanner.length > 0
      }

      // 3) Soft Darkening Scrim Overlay for 100% text legibility
      Rectangle {
        anchors.fill: parent
        visible: root.activeBanner.length > 0
        color: Qt.rgba(0.04, 0.05, 0.07, 0.45)
      }

      // Header Row: [Avatar] [User Name/Status] (----space----) [Settings] [✕]
      RowLayout {
        anchors.fill: parent
        anchors.leftMargin: Style.space(8)
        anchors.rightMargin: Style.space(8)
        spacing: Style.space(8)

        // 1) SINGLE AVATAR (provider-aware)
        Rectangle {
          width: Style.space(32)
          height: Style.space(32)
          radius: width / 2
          clip: true
          color: Util.alpha(colAccent, 0.2)
          border.color: Util.alpha(colAccent, 0.6)
          border.width: 1

          Image {
            anchors.fill: parent
            source: root.userAvatar
            fillMode: Image.PreserveAspectCrop
            sourceSize: Qt.size(Style.space(64), Style.space(64))
            visible: root.userAvatar.length > 0
            asynchronous: true
          }

          Image {
            anchors.centerIn: parent
            visible: !root.userAvatar || root.userAvatar.length === 0
            source: root.provider === "mal" ? Qt.resolvedUrl("assets/myanimelist.svg") : (root.provider === "simkl" ? Qt.resolvedUrl("assets/simkl.svg") : (root.userName.length > 0 ? Qt.resolvedUrl("assets/anilist.svg") : Qt.resolvedUrl("assets/anisync.svg")))
            width: Style.space(18)
            height: Style.space(18)
            sourceSize: Qt.size(18, 18)
          }
        }

        // User Name + Status
        ColumnLayout {
          spacing: 0

          RowLayout {
            spacing: Style.space(4)

            Text {
              text: root.displayUserName
              font.family: root.fontFamily
              font.pixelSize: Style.font.subtitle
              font.bold: true
              color: colForeground
              elide: Text.ElideRight
              Layout.maximumWidth: Style.space(220)
            }

            // Provider Tag
            Rectangle {
              height: Style.space(16)
              width: providerTagText.implicitWidth + Style.space(8)
              radius: 4
              color: Util.alpha(colAccent, 0.15)
              border.color: Util.alpha(colAccent, 0.4)
              border.width: 1
              visible: root.userName.trim().length > 0 || (root.provider === "simkl" && root.simklToken.length > 0)

              Text {
                id: providerTagText
                anchors.centerIn: parent
                text: root.provider === "mal" ? "MAL" : (root.provider === "simkl" ? "Simkl" : "AniList")
                font.family: root.fontFamily
                font.pixelSize: 9
                font.bold: true
                color: colAccent
              }
            }
          }

          Text {
            text: isFetching
              ? "Syncing..."
              : (lastSyncText.length > 0
                  ? ("Updated " + lastSyncText)
                  : "Ready")
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            color: isFetching ? colAccent : colDim
          }
        }

        // Space
        Item {
          Layout.fillWidth: true
        }

        // Settings Button (Top-right)
        Rectangle {
          width: Style.space(28)
          height: Style.space(28)
          radius: Style.cornerRadius
          color: root.isSettingsOpen 
            ? Util.alpha(colAccent, 0.35) 
            : (settingsHover.containsMouse ? Util.alpha(Commons.Color.background, 0.8) : Util.alpha(Commons.Color.background, 0.45))
          border.color: root.isSettingsOpen ? colAccent : (settingsHover.containsMouse ? colBorder : "transparent")
          border.width: 1

          Text {
            anchors.centerIn: parent
            text: "󰒓"
            font.family: root.fontFamily
            font.pixelSize: Style.font.body
            color: root.isSettingsOpen ? colAccent : (settingsHover.containsMouse ? colForeground : colDim)
          }

          MouseArea {
            id: settingsHover
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
              if (root.isSettingsOpen) {
                root.isSettingsOpen = false
                root.activeTabId = root.previousTabId || "anime"
              } else {
                root.previousTabId = root.activeTabId
                root.isSettingsOpen = true
              }
            }
          }
        }

        // Close Button
        Rectangle {
          width: Style.space(28)
          height: Style.space(28)
          radius: Style.cornerRadius
          color: closeHover.containsMouse ? Util.alpha(Commons.Color.background, 0.8) : Util.alpha(Commons.Color.background, 0.45)
          border.color: closeHover.containsMouse ? colBorder : "transparent"
          border.width: 1

          Text {
            anchors.centerIn: parent
            text: "✕"
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
            color: closeHover.containsMouse ? colForeground : colDim
          }

          MouseArea {
            id: closeHover
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
              if (host && host.close) host.close()
            }
          }
        }
      }
    }

    // ------------------------------------------------------------- Sync Error Banner
    Rectangle {
      Layout.fillWidth: true
      height: syncErrorText.implicitHeight + Style.space(10)
      radius: Style.cornerRadius
      color: Util.alpha("#f87171", 0.12)
      border.color: Util.alpha("#f87171", 0.4)
      border.width: 1
      visible: root.syncError.length > 0 && !root.isSettingsOpen

      Text {
        id: syncErrorText
        anchors.centerIn: parent
        width: parent.width - Style.space(16)
        text: "⚠ " + root.syncError
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        color: "#f87171"
        elide: Text.ElideRight
      }
    }

    // ------------------------------------------------------------- Segmented Tabs Bar: Anime, Manga, Explore
    Rectangle {
      Layout.fillWidth: true
      Layout.preferredHeight: Style.space(32)
      radius: Style.cornerRadius
      color: Util.alpha(colForeground, 0.06)
      visible: !root.isSettingsOpen

      RowLayout {
        anchors.fill: parent
        anchors.margins: Style.space(3)
        spacing: Style.space(3)

        Repeater {
          model: root.mainTabsModel

          delegate: Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: Style.cornerRadius - 1
            color: (!root.isSettingsOpen && root.activeTabId === modelData.id)
              ? colAccent
              : (tabMouse.containsMouse ? Util.alpha(colForeground, 0.08) : "transparent")

            RowLayout {
              anchors.centerIn: parent
              spacing: Style.space(6)

              Text {
                text: modelData.icon
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
                color: (!root.isSettingsOpen && root.activeTabId === modelData.id) ? "#12131a" : (tabMouse.containsMouse ? colForeground : colDim)
              }

              Text {
                text: modelData.label
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
                font.bold: (!root.isSettingsOpen && root.activeTabId === modelData.id)
                color: (!root.isSettingsOpen && root.activeTabId === modelData.id) ? "#12131a" : (tabMouse.containsMouse ? colForeground : colDim)
              }
            }

            MouseArea {
              id: tabMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: {
                root.isSettingsOpen = false
                root.activeTabId = modelData.id
              }
            }
          }
        }
      }
    }

    // Settings Header Banner (when in settings)
    RowLayout {
      Layout.fillWidth: true
      visible: root.isSettingsOpen
      spacing: Style.space(6)

      Text {
        text: "⚙ Settings"
        font.family: root.fontFamily
        font.pixelSize: Style.font.subtitle
        font.bold: true
        color: colForeground
      }

      Item { Layout.fillWidth: true }

      Rectangle {
        Layout.preferredHeight: Style.space(24)
        Layout.preferredWidth: backText.implicitWidth + 16
        radius: Style.cornerRadius
        color: backHover.containsMouse ? Util.alpha(colForeground, 0.1) : "transparent"

        Text {
          id: backText
          anchors.centerIn: parent
          text: "← Back"
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.bold: true
          color: backHover.containsMouse ? colAccent : colDim
        }

        MouseArea {
          id: backHover
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: {
            root.isSettingsOpen = false
            root.activeTabId = root.previousTabId || "anime"
          }
        }
      }
    }

    // Divider
    Rectangle {
      Layout.fillWidth: true
      height: 1
      color: Util.alpha(colBorder, 0.4)
    }

    // ------------------------------------------------------------- Panels Content

    // ============================================================= LIBRARY PANEL (anime + TV)
    Item {
      visible: !root.isSettingsOpen && root.activeTabId === "anime"
      Layout.fillWidth: true
      Layout.fillHeight: true

      ListView {
        id: animeListView
        anchors.fill: parent
        clip: true
        spacing: Style.space(6)
        model: root.watchingList

        delegate: Rectangle {
          id: animeCard
          readonly property bool hasAiring: modelData.nextEpisode !== null && modelData.nextEpisode !== undefined && modelData.airingAt > 0
          width: animeListView.width
          height: animeCard.hasAiring ? Style.space(68) : Style.space(56)
          radius: Style.cornerRadius
          color: animeCardMouse.containsMouse ? Util.alpha(colAccent, 0.12) : "transparent"
          border.color: animeCardMouse.containsMouse ? Util.alpha(colAccent, 0.3) : "transparent"
          border.width: 1

          property bool copied: false
          Timer {
            id: animeCopyTimer
            interval: 1500
            onTriggered: animeCard.copied = false
          }

          RowLayout {
            anchors.fill: parent
            anchors.margins: Style.space(6)
            spacing: Style.space(8)

            // Cover Image
            Rectangle {
              width: Style.space(36)
              height: animeCard.hasAiring ? Style.space(54) : Style.space(44)
              radius: 4
              clip: true
              color: Util.alpha(colForeground, 0.08)

              Image {
                anchors.fill: parent
                source: modelData.cover || ""
                fillMode: Image.PreserveAspectCrop
                sourceSize: Qt.size(Style.space(72), Style.space(108))
                asynchronous: true
              }

              Text {
                visible: !modelData.cover
                anchors.centerIn: parent
                text: "󰿎"
                font.family: root.fontFamily
                color: colDim
              }
            }

            // Info
            ColumnLayout {
              Layout.fillWidth: true
              spacing: Style.space(2)

              // Title
              Text {
                Layout.fillWidth: true
                text: modelData.title
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
                font.bold: true
                color: colForeground
                elide: Text.ElideRight
              }

              // Progress + Score
              RowLayout {
                Layout.fillWidth: true
                spacing: Style.space(6)

                Text {
                  text: "Watched " + modelData.progress + (modelData.totalEpisodes ? (" / " + modelData.totalEpisodes) : " eps")
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  color: colAccent
                  font.bold: true
                }

                Text {
                  text: modelData.score > 0 ? ("★ " + modelData.score) : ""
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  color: "#f5c518"
                  visible: modelData.score > 0
                }

                Text {
                  visible: false
                  text: "AniList+MAL"
                  font.family: root.fontFamily
                  font.pixelSize: 9
                  color: colDim
                }
              }

              // Next Airing Countdown Chip & Schedule
              RowLayout {
                visible: animeCard.hasAiring
                spacing: Style.space(6)

                Rectangle {
                  radius: 3
                  color: Util.alpha(colAccent, 0.22)
                  implicitWidth: epBadge.implicitWidth + 8
                  implicitHeight: epBadge.implicitHeight + 3

                  Text {
                    id: epBadge
                    anchors.centerIn: parent
                    text: {
                      var dummy = root.tickCounter
                      return "Ep " + modelData.nextEpisode + " " + Logic.formatCountdown(modelData.airingAt)
                    }
                    font.family: root.fontFamily
                    font.pixelSize: 10
                    font.bold: true
                    color: colAccent
                  }
                }

                Text {
                  text: Logic.formatAiringTime(modelData.airingAt)
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  color: colMuted
                  elide: Text.ElideRight
                }
              }

              // Status for finished shows without upcoming episodes
              Text {
                visible: !animeCard.hasAiring
                text: modelData.status === "FINISHED" ? ("Completed · " + (modelData.totalEpisodes || modelData.progress) + " eps") : (modelData.status || "")
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                color: colMuted
              }
            }

            // Copy Link Button
            Rectangle {
              width: Style.space(28)
              height: Style.space(28)
              radius: Style.cornerRadius
              color: animeCopyHover.containsMouse ? Util.alpha(colAccent, 0.2) : "transparent"
              border.color: animeCopyHover.containsMouse ? Util.alpha(colAccent, 0.4) : "transparent"
              border.width: 1

              Text {
                anchors.centerIn: parent
                text: animeCard.copied ? "✓" : "󰌹"
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
                color: animeCard.copied ? colAccent : (animeCopyHover.containsMouse ? colForeground : colDim)
              }

              MouseArea {
                id: animeCopyHover
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: function(mouse) {
                  mouse.accepted = true
                  if (modelData.siteUrl && host && host.copyUrl) {
                    host.copyUrl(modelData.siteUrl)
                    animeCard.copied = true
                    animeCopyTimer.restart()
                  }
                }
              }
            }
          }

          // Card Click (Opens in Browser)
          MouseArea {
            id: animeCardMouse
            anchors.fill: parent
            z: -1
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
              if (modelData.siteUrl && host && host.openUrl) {
                host.openUrl(modelData.siteUrl)
              }
            }
          }
        }

        // Empty state
        Item {
          anchors.fill: parent
          visible: animeListView.count === 0 && !root.isFetching

          ColumnLayout {
            anchors.centerIn: parent
            spacing: Style.space(8)
            width: parent.width - Style.space(40)

            Text {
              Layout.alignment: Qt.AlignHCenter
              text: "󰿎"
              font.family: root.fontFamily
              font.pixelSize: Style.font.displayLarge
              color: colBorder
            }

            Text {
              Layout.alignment: Qt.AlignHCenter
              Layout.fillWidth: true
              horizontalAlignment: Text.AlignHCenter
              wrapMode: Text.Wrap
              text: {
                if (root.syncError.length > 0) return "⚠ " + root.syncError
                if (root.provider === "simkl") {
                  return root.simklToken.length > 0
                    ? "Nothing in your Simkl watching list.\nAdd anime or shows at simkl.com and sync."
                    : "Connect your Simkl account in Settings to start tracking."
                }
                return root.userName.trim().length > 0
                  ? "No currently watching anime found."
                  : "Set your username in Settings to get started."
              }
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
              color: root.syncError.length > 0 ? "#f87171" : colDim
            }

            Button {
              Layout.alignment: Qt.AlignHCenter
              text: (root.userName.trim().length > 0 || (root.provider === "simkl" && root.simklToken.length > 0)) ? "Refresh" : "Open Settings"
              onClicked: {
                if (root.userName.trim().length > 0 || (root.provider === "simkl" && root.simklToken.length > 0)) {
                  if (host && host.sync) host.sync()
                } else {
                  root.isSettingsOpen = true
                }
              }
            }
          }
        }
      }
    }

    // ============================================================= MANGA PANEL
    Item {
      visible: !root.isSettingsOpen && root.activeTabId === "manga"
      Layout.fillWidth: true
      Layout.fillHeight: true

      ListView {
        id: mangaListView
        anchors.fill: parent
        clip: true
        spacing: Style.space(6)
        model: root.readingManga

        delegate: Rectangle {
          id: mangaCard
          width: mangaListView.width
          height: Style.space(56)
          radius: Style.cornerRadius
          color: mangaCardMouse.containsMouse ? Util.alpha(colAccent, 0.12) : "transparent"
          border.color: mangaCardMouse.containsMouse ? Util.alpha(colAccent, 0.3) : "transparent"
          border.width: 1

          property bool copied: false
          Timer {
            id: mangaCopyTimer
            interval: 1500
            onTriggered: mangaCard.copied = false
          }

          RowLayout {
            anchors.fill: parent
            anchors.margins: Style.space(6)
            spacing: Style.space(8)

            Rectangle {
              width: Style.space(36)
              height: Style.space(44)
              radius: 4
              clip: true
              color: Util.alpha(colForeground, 0.08)

              Image {
                anchors.fill: parent
                source: modelData.cover || ""
                fillMode: Image.PreserveAspectCrop
                sourceSize: Qt.size(Style.space(72), Style.space(108))
                asynchronous: true
              }

              Text {
                visible: !modelData.cover
                anchors.centerIn: parent
                text: "󰂿"
                font.family: root.fontFamily
                color: colDim
              }
            }

            ColumnLayout {
              Layout.fillWidth: true
              spacing: Style.space(2)

              Text {
                Layout.fillWidth: true
                text: modelData.title
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
                font.bold: true
                color: colForeground
                elide: Text.ElideRight
              }

              RowLayout {
                Layout.fillWidth: true
                spacing: Style.space(6)

                Text {
                  text: "Progress: Ch. " + modelData.progress + (modelData.totalChapters ? (" / " + modelData.totalChapters) : "")
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  color: colAccent
                  font.bold: true
                }

                Text {
                  text: modelData.score > 0 ? ("★ " + modelData.score) : ""
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  color: "#f5c518"
                  visible: modelData.score > 0
                }

                Rectangle {
                  visible: modelData.status === "RELEASING"
                  radius: 3
                  color: Util.alpha(colAccent, 0.15)
                  implicitWidth: mangaPubText.implicitWidth + 6
                  implicitHeight: mangaPubText.implicitHeight + 2

                  Text {
                    id: mangaPubText
                    anchors.centerIn: parent
                    text: "Publishing"
                    font.family: root.fontFamily
                    font.pixelSize: 9
                    font.bold: true
                    color: colAccent
                  }
                }
              }
            }

            // Copy Link Button
            Rectangle {
              width: Style.space(28)
              height: Style.space(28)
              radius: Style.cornerRadius
              color: mangaCopyHover.containsMouse ? Util.alpha(colAccent, 0.2) : "transparent"
              border.color: mangaCopyHover.containsMouse ? Util.alpha(colAccent, 0.4) : "transparent"
              border.width: 1

              Text {
                anchors.centerIn: parent
                text: mangaCard.copied ? "✓" : "󰌹"
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
                color: mangaCard.copied ? colAccent : (mangaCopyHover.containsMouse ? colForeground : colDim)
              }

              MouseArea {
                id: mangaCopyHover
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: function(mouse) {
                  mouse.accepted = true
                  if (modelData.siteUrl && host && host.copyUrl) {
                    host.copyUrl(modelData.siteUrl)
                    mangaCard.copied = true
                    mangaCopyTimer.restart()
                  }
                }
              }
            }
          }

          // Card Click (Opens in Browser)
          MouseArea {
            id: mangaCardMouse
            anchors.fill: parent
            z: -1
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
              if (modelData.siteUrl && host && host.openUrl) {
                host.openUrl(modelData.siteUrl)
              }
            }
          }
        }

        // Empty state
        Item {
          anchors.fill: parent
          visible: mangaListView.count === 0 && !root.isFetching

          ColumnLayout {
            anchors.centerIn: parent
            spacing: Style.space(6)

            Text {
              Layout.alignment: Qt.AlignHCenter
              text: "󰂿"
              font.family: root.fontFamily
              font.pixelSize: Style.font.displayLarge
              color: colBorder
            }

            Text {
              Layout.alignment: Qt.AlignHCenter
              Layout.fillWidth: true
              horizontalAlignment: Text.AlignHCenter
              wrapMode: Text.Wrap
              text: {
                if (root.syncError.length > 0) return "⚠ " + root.syncError
                return root.userName.trim().length > 0 ? "No currently reading manga found." : "Set your username in Settings to get started."
              }
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
              color: root.syncError.length > 0 ? "#f87171" : colDim
            }
          }
        }
      }
    }

    // ============================================================= EXPLORE PANEL
    Item {
      visible: !root.isSettingsOpen && root.activeTabId === "explore"
      Layout.fillWidth: true
      Layout.fillHeight: true

      ColumnLayout {
        anchors.fill: parent
        spacing: Style.space(6)

        TextField {
          id: searchField
          Layout.fillWidth: true
          placeholderText: "Search anime or manga (e.g. Frieren, Solo Leveling)..."
          activeFocusOnPress: true

          onTextEdited: {
            if (text.trim().length < 2) {
              searchDebounce.stop()
              if (host && host.clearSearch) host.clearSearch()
            } else {
              searchDebounce.restart()
            }
          }

          onAccepted: {
            searchDebounce.stop()
            if (text.trim().length >= 2) {
              if (host && host.search) host.search(text.trim())
            } else {
              if (host && host.clearSearch) host.clearSearch()
            }
          }

          Keys.priority: Keys.BeforeItem
          Keys.onPressed: function(event) {
            if (event.key === Qt.Key_Escape) {
              if (text.length > 0) {
                text = ""
                if (host && host.clearSearch) host.clearSearch()
              } else if (host && host.close) {
                host.close()
              }
              event.accepted = true
            }
          }
        }

        Timer {
          id: searchDebounce
          interval: 400
          repeat: false
          onTriggered: {
            if (searchField.text.trim().length >= 2 && host && host.search) {
              host.search(searchField.text.trim())
            }
          }
        }

        ListView {
          id: searchListView
          Layout.fillWidth: true
          Layout.fillHeight: true
          clip: true
          spacing: Style.space(4)
          model: root.searchResults

          delegate: Rectangle {
            id: resultCard
            width: searchListView.width
            height: Style.space(56)
            radius: Style.cornerRadius
            color: resCardMouse.containsMouse ? Util.alpha(colAccent, 0.12) : "transparent"
            border.color: resCardMouse.containsMouse ? Util.alpha(colAccent, 0.3) : "transparent"
            border.width: 1

            property bool copied: false
            Timer {
              id: resCopyTimer
              interval: 1500
              onTriggered: resultCard.copied = false
            }

            RowLayout {
              anchors.fill: parent
              anchors.margins: Style.space(6)
              spacing: Style.space(8)

              Rectangle {
                width: Style.space(36)
                height: Style.space(44)
                radius: 4
                clip: true
                color: Util.alpha(colForeground, 0.08)

                Image {
                  anchors.fill: parent
                  source: modelData.cover || ""
                  fillMode: Image.PreserveAspectCrop
                  sourceSize: Qt.size(Style.space(72), Style.space(108))
                  asynchronous: true
                }
              }

              ColumnLayout {
                Layout.fillWidth: true
                spacing: Style.space(1)

                Text {
                  Layout.fillWidth: true
                  text: modelData.title
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.bodySmall
                  font.bold: true
                  color: colForeground
                  elide: Text.ElideRight
                }

                RowLayout {
                  spacing: Style.space(6)

                  Rectangle {
                    radius: 3
                    color: Util.alpha(colAccent, 0.15)
                    implicitWidth: typeText.implicitWidth + 6
                    implicitHeight: typeText.implicitHeight + 2

                    Text {
                      id: typeText
                      anchors.centerIn: parent
                      text: (modelData.type || "ANIME") + (modelData.format ? (" · " + modelData.format) : "")
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.caption
                      color: colAccent
                      font.bold: true
                    }
                  }

                  Text {
                    text: {
                      var dummy = root.tickCounter
                      var hasAiring = modelData.nextEpisode !== null && modelData.nextEpisode !== undefined && modelData.airingAt > 0
                      return hasAiring ? ("Ep " + modelData.nextEpisode + " " + Logic.formatCountdown(modelData.airingAt)) : (modelData.status || "")
                    }
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                    color: colDim
                  }
                }
              }

              // Copy Link Button
              Rectangle {
                width: Style.space(28)
                height: Style.space(28)
                radius: Style.cornerRadius
                color: resCopyHover.containsMouse ? Util.alpha(colAccent, 0.2) : "transparent"
                border.color: resCopyHover.containsMouse ? Util.alpha(colAccent, 0.4) : "transparent"
                border.width: 1

                Text {
                  anchors.centerIn: parent
                  text: resultCard.copied ? "✓" : "󰌹"
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.bodySmall
                  color: resultCard.copied ? colAccent : (resCopyHover.containsMouse ? colForeground : colDim)
                }

                MouseArea {
                  id: resCopyHover
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: function(mouse) {
                    mouse.accepted = true
                    if (modelData.siteUrl && host && host.copyUrl) {
                      host.copyUrl(modelData.siteUrl)
                      resultCard.copied = true
                      resCopyTimer.restart()
                    }
                  }
                }
              }
            }

            // Card Click (Opens in Browser)
            MouseArea {
              id: resCardMouse
              anchors.fill: parent
              z: -1
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: {
                if (modelData.siteUrl && host && host.openUrl) {
                  host.openUrl(modelData.siteUrl)
                }
              }
            }
          }

          Item {
            anchors.fill: parent
            visible: searchListView.count === 0

            ColumnLayout {
              anchors.centerIn: parent
              spacing: Style.space(6)

              Text {
                Layout.alignment: Qt.AlignHCenter
                text: "󰍉"
                font.family: root.fontFamily
                font.pixelSize: Style.font.displayLarge
                color: colBorder
              }

              Text {
                Layout.alignment: Qt.AlignHCenter
                text: searchField.text.length > 0 ? (root.isSearching ? "Searching..." : "No results found") : "Type to search on AniList"
                font.family: root.fontFamily
                font.pixelSize: Style.font.body
                color: colDim
              }
            }
          }
        }
      }
    }

    // ============================================================= SETTINGS PANEL
    Item {
      id: settingsPanelItem
      visible: root.isSettingsOpen
      Layout.fillWidth: true
      Layout.fillHeight: true

      property string activeAccountTab: root.provider || "anilist"

      Flickable {
        anchors.fill: parent
        contentHeight: settingsCol.implicitHeight + Style.space(12)
        clip: true

        ColumnLayout {
          id: settingsCol
          width: parent.width
          spacing: Style.space(10)

          // --------------------------------------------- SECTION 1: Accounts & Profile (Sub-Tabs)
          ColumnLayout {
            Layout.fillWidth: true
            spacing: Style.space(6)

            RowLayout {
              spacing: Style.space(6)
              Text {
                text: "󰀉"
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
                color: colAccent
              }
              Text {
                text: "Accounts & Profile"
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
                font.bold: true
                color: colForeground
              }
            }

            // Provider selector: dropdown-style row (AniList | MAL | Simkl),
            // extensible for future providers.
            Rectangle {
              Layout.fillWidth: true
              height: Style.space(32)
              radius: Style.cornerRadius
              color: Util.alpha(colForeground, 0.06)

              RowLayout {
                anchors.fill: parent
                anchors.margins: Style.space(3)
                spacing: Style.space(4)

                Repeater {
                  model: [
                    { id: "anilist", label: "AniList", iconSource: "assets/anilist.svg" },
                    { id: "mal", label: "MAL", iconSource: "assets/myanimelist.svg" },
                    { id: "simkl", label: "Simkl", iconSource: "assets/simkl.svg" }
                  ]

                  delegate: Rectangle {
                    id: providerCell
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    radius: Style.cornerRadius - 1
                    property bool isActive: (settingsPanelItem.activeAccountTab === modelData.id)
                    color: isActive
                      ? colAccent
                      : (providerCellHover.containsMouse ? Util.alpha(colForeground, 0.08) : "transparent")

                    RowLayout {
                      anchors.centerIn: parent
                      spacing: Style.space(5)

                      // Logo (bundled SVG asset per provider)
                      Image {
                        visible: modelData.iconSource !== ""
                        source: modelData.iconSource !== "" ? Qt.resolvedUrl(modelData.iconSource) : ""
                        width: Style.space(13)
                        height: Style.space(13)
                        sourceSize: Qt.size(13, 13)
                        fillMode: Image.PreserveAspectFit
                      }

                      Text {
                        text: modelData.label
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.caption
                        font.bold: providerCell.isActive
                        color: providerCell.isActive ? "#12131a" : (providerCellHover.containsMouse ? colForeground : colDim)
                      }

                      Rectangle {
                        width: 5
                        height: 5
                        radius: 2.5
                        color: providerCell.isActive ? "#12131a" : "#4ade80"
                        // Green dot marks providers with an active connection
                        visible: {
                          if (modelData.id === "simkl") return root.provider === "simkl" && root.simklToken.length > 0
                          return root.provider === modelData.id && root.userName.trim().length > 0
                        }
                      }
                    }

                    MouseArea {
                      id: providerCellHover
                      anchors.fill: parent
                      hoverEnabled: true
                      cursorShape: Qt.PointingHandCursor
                      onClicked: {
                        root.selectedProviderTab = modelData.id
                        settingsPanelItem.activeAccountTab = modelData.id
                        root.draftProvider = modelData.id
                        if (modelData.id === "simkl") {
                          root.draftUserName = ""
                          userInput.text = ""
                        } else {
                          var u = (modelData.id === root.provider) ? root.userName : ""
                          root.draftUserName = u
                          userInput.text = u
                        }
                      }
                    }
                  }
                }
              }
            }

            // Active Provider Form
            // 1) Username field (AniList / MAL — public-profile providers)
            ColumnLayout {
              Layout.fillWidth: true
              spacing: Style.space(3)
              visible: settingsPanelItem.activeAccountTab === "anilist" || settingsPanelItem.activeAccountTab === "mal"

              TextField {
                id: userInput
                Layout.fillWidth: true
                text: root.draftUserName
                placeholderText: root.draftProvider === "mal"
                  ? "Enter MyAnimeList username (e.g. Xinil)"
                  : "Enter AniList username (e.g. frizzy135)"
                activeFocusOnPress: true

                onTextEdited: {
                  root.draftUserName = text.trim()
                }

                Keys.onPressed: function(event) {
                  if (event.key === Qt.Key_Escape) {
                    root.isSettingsOpen = false
                    event.accepted = true
                  }
                }
              }

              Text {
                Layout.fillWidth: true
                text: {
                  var committed = root.draftProvider === root.provider && root.draftUserName === root.userName
                  if (root.syncError.length > 0 && committed) return "⚠ " + root.syncError
                  if (committed && root.draftUserName.trim().length > 0) {
                    return root.draftProvider === "mal"
                      ? "✓ Connected · Live countdowns & alerts via AniList schedule lookup"
                      : "✓ Connected · Syncs countdown schedules, covers & banner"
                  }
                  if (!committed && root.draftUserName.trim().length > 0) {
                    return "Click \"Save & Sync\" to apply this account"
                  }
                  return root.draftProvider === "mal"
                    ? "Syncs your MAL watchlist; airing times resolved from AniList"
                    : "Syncs your watching/reading lists and exact countdowns"
                }
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                color: {
                  var committed = root.draftProvider === root.provider && root.draftUserName === root.userName
                  if (root.syncError.length > 0 && committed) return "#f87171"
                  return root.draftUserName.trim().length > 0 ? colAccent : Qt.lighter(colDim, 1.25)
                }
              }
            }

            // 2) Simkl connect row (PIN flow — no username, no key paste)
            ColumnLayout {
              Layout.fillWidth: true
              spacing: Style.space(6)
              visible: settingsPanelItem.activeAccountTab === "simkl"

              // Connected state: avatar + name + disconnect button
              RowLayout {
                Layout.fillWidth: true
                visible: root.simklToken.length > 0 && !root.simklLinking
                spacing: Style.space(8)

                Rectangle {
                  width: Style.space(28)
                  height: Style.space(28)
                  radius: width / 2
                  clip: true
                  color: Util.alpha(colAccent, 0.2)
                  border.color: Util.alpha(colAccent, 0.6)
                  border.width: 1

                  Image {
                    anchors.fill: parent
                    source: root.userAvatar
                    visible: root.userAvatar.length > 0
                    fillMode: Image.PreserveAspectCrop
                    sourceSize: Qt.size(Style.space(56), Style.space(56))
                  }

                  Image {
                    anchors.centerIn: parent
                    visible: !root.userAvatar || root.userAvatar.length === 0
                    source: Qt.resolvedUrl("assets/simkl.svg")
                    width: Style.space(16)
                    height: Style.space(16)
                    sourceSize: Qt.size(16, 16)
                  }
                }

                ColumnLayout {
                  Layout.fillWidth: true
                  spacing: 0

                  Text {
                    Layout.fillWidth: true
                    text: {
                      var name = root.userName.trim().length > 0 ? root.userName.trim() : ""
                      return name.length > 0 ? "Connected as " + name : "Connected to Simkl"
                    }
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                    font.bold: true
                    color: colForeground
                    elide: Text.ElideRight
                  }

                  Text {
                    Layout.fillWidth: true
                    text: root.syncError.length > 0
                      ? "⚠ " + root.syncError
                      : "✓ Connected · Syncs anime and TV watchlists"
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption - 1
                    color: root.syncError.length > 0 ? "#f87171" : colAccent
                    elide: Text.ElideRight
                  }
                }

                Rectangle {
                  height: Style.space(26)
                  implicitWidth: disconnectLabel.implicitWidth + Style.space(16)
                  radius: Style.cornerRadius - 1
                  color: unlinkHover.containsMouse ? "#f87171" : Util.alpha(colForeground, 0.08)
                  border.color: unlinkHover.containsMouse ? "#f87171" : colBorder
                  border.width: 1

                  Text {
                    id: disconnectLabel
                    anchors.centerIn: parent
                    text: "Disconnect"
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                    color: unlinkHover.containsMouse ? "#12131a" : colForeground
                  }

                  MouseArea {
                    id: unlinkHover
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                      if (host && host.unlinkSimkl) host.unlinkSimkl()
                    }
                  }
                }
              }

              // Linking state: GitHub-style code display + single site link.
              // Hard-hidden the moment a token exists — stale flags must
              // never resurrect it after a successful connect.
              ColumnLayout {
                Layout.fillWidth: true
                visible: !root.simklToken && (root.simklLinking || root.simklUserCode.length > 0)
                spacing: Style.space(8)

                // Instruction line with live expiry countdown
                Text {
                  Layout.fillWidth: true
                  horizontalAlignment: Text.AlignHCenter
                  text: {
                    var dummy = root.tickCounter
                    var base = root.simklUserCode.length > 0
                      ? "Enter this code at"
                      : "Requesting a code from Simkl…"
                    if (root.simklUserCode.length === 0) return base
                    var secsLeft = root.simklPinExpiresAt - Math.floor(Date.now() / 1000)
                    if (secsLeft <= 0) return base
                    var mins = Math.floor(secsLeft / 60)
                    var secs = secsLeft % 60
                    return base + " (expires in " + mins + ":" + (secs < 10 ? "0" : "") + secs + ")"
                  }
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  color: colDim
                }

                // Prominent PIN Code Box with mouse text selection & instant copy button
                Rectangle {
                  Layout.alignment: Qt.AlignHCenter
                  Layout.preferredWidth: Style.space(240)
                  Layout.preferredHeight: Style.space(48)
                  radius: Style.cornerRadius
                  color: Util.alpha(colForeground, 0.06)
                  border.color: Util.alpha(colAccent, 0.4)
                  border.width: 1

                  RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: Style.space(16)
                    anchors.rightMargin: Style.space(8)
                    spacing: Style.space(10)

                    TextInput {
                      id: pinCodeInput
                      Layout.fillWidth: true
                      text: root.simklUserCode
                      readOnly: true
                      selectByMouse: true
                      horizontalAlignment: TextInput.AlignHCenter
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.title
                      font.bold: true
                      font.letterSpacing: 4
                      color: colForeground
                      selectionColor: Util.alpha(colAccent, 0.35)
                      selectedTextColor: colForeground
                      activeFocusOnPress: true
                    }

                    Rectangle {
                      id: pinCopyBtn
                      width: Style.space(32)
                      height: Style.space(32)
                      radius: Style.cornerRadius - 1
                      color: pinCopyHover.containsMouse ? Util.alpha(colAccent, 0.25) : Util.alpha(colForeground, 0.08)
                      border.color: pinCopyHover.containsMouse ? colAccent : colBorder
                      border.width: 1

                      property bool copied: false
                      Timer {
                        id: pinCopyTimer
                        interval: 1500
                        onTriggered: pinCopyBtn.copied = false
                      }

                      Text {
                        anchors.centerIn: parent
                        text: pinCopyBtn.copied ? "✓" : "󰆏"
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.bodySmall
                        font.bold: pinCopyBtn.copied
                        color: pinCopyBtn.copied ? "#4ade80" : colAccent
                      }

                      MouseArea {
                        id: pinCopyHover
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                          Quickshell.execDetached(["wl-copy", root.simklUserCode])
                          pinCopyBtn.copied = true
                          pinCopyTimer.restart()
                        }
                      }
                    }
                  }
                }

                // Copied feedback + manual hint
                Text {
                  Layout.fillWidth: true
                  horizontalAlignment: Text.AlignHCenter
                  visible: root.simklUserCode.length > 0
                  text: "Copied to clipboard · Paste at simkl.com/pin"
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  color: colAccent
                }

                // The one link: open the verification page
                Rectangle {
                  Layout.fillWidth: true
                  height: Style.space(34)
                  radius: Style.cornerRadius
                  color: openPinHover.containsMouse ? Util.alpha(colAccent, 0.25) : Util.alpha(colForeground, 0.08)
                  border.color: openPinHover.containsMouse ? colAccent : colBorder
                  border.width: 1

                  RowLayout {
                    anchors.centerIn: parent
                    spacing: Style.space(6)

                    Text {
                      text: "󰌹"
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.bodySmall
                      color: colAccent
                    }

                    Text {
                      text: "Open simkl.com/pin"
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.caption
                      font.bold: true
                      color: colForeground
                    }
                  }

                  MouseArea {
                    id: openPinHover
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                      Quickshell.execDetached(["xdg-open", "https://simkl.com/pin"])
                    }
                  }
                }

                // Cancel while awaiting approval
                Rectangle {
                  Layout.fillWidth: true
                  height: Style.space(28)
                  radius: Style.cornerRadius - 1
                  color: cancelLinkHover.containsMouse ? "#f87171" : "transparent"
                  border.color: cancelLinkHover.containsMouse ? "#f87171" : Util.alpha(colBorder, 0.4)
                  border.width: 1

                  Text {
                    anchors.centerIn: parent
                    text: "Cancel"
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                    color: cancelLinkHover.containsMouse ? "#12131a" : colDim
                  }

                  MouseArea {
                    id: cancelLinkHover
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                      if (host && host.stopSimklLink) host.stopSimklLink("")
                    }
                  }
                }
              }

              // Disconnected state: connect button + hint
              ColumnLayout {
                Layout.fillWidth: true
                visible: !root.simklToken && !root.simklLinking && root.simklUserCode.length === 0
                spacing: Style.space(3)

                Rectangle {
                  Layout.fillWidth: true
                  height: Style.space(34)
                  radius: Style.cornerRadius
                  color: connectBtnHover.containsMouse ? Qt.lighter(colAccent, 1.1) : colAccent

                  RowLayout {
                    anchors.centerIn: parent
                    spacing: Style.space(6)

                    Text {
                      text: ""
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.bodySmall
                      color: "#12131a"
                    }

                    Text {
                      text: "Connect Simkl Account"
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.caption
                      font.bold: true
                      color: "#12131a"
                    }
                  }

                  MouseArea {
                    id: connectBtnHover
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                      if (host && host.startSimklLink) host.startSimklLink()
                    }
                  }
                }

                Text {
                  Layout.fillWidth: true
                  text: {
                    if (root.syncError.length > 0) return "⚠ " + root.syncError
                    return "Click Connect — a code appears here and your browser opens at simkl.com/pin. No password needed."
                  }
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  wrapMode: Text.Wrap
                  color: root.syncError.length > 0 ? "#f87171" : Qt.lighter(colDim, 1.25)
                }
              }
            }
          }

          // Section Divider
          Rectangle {
            Layout.fillWidth: true
            height: 1
            color: Util.alpha(colBorder, 0.2)
          }

          // --------------------------------------------- SECTION 2 & 3: 2-COLUMN GRID (Sections & Alerts)
          RowLayout {
            Layout.fillWidth: true
            spacing: Style.space(10)

            // Col 1: Display Sections (Library visible for all, Manga hidden for Simkl)
            ColumnLayout {
              Layout.fillWidth: true
              Layout.preferredWidth: 1
              spacing: Style.space(5)

              RowLayout {
                spacing: Style.space(4)
                Text { text: "󰿎"; font.family: root.fontFamily; font.pixelSize: Style.font.bodySmall; color: colAccent }
                Text { text: "Sections"; font.family: root.fontFamily; font.pixelSize: Style.font.bodySmall; font.bold: true; color: colForeground }
              }

              // Anime Toggle Tile
              Rectangle {
                Layout.fillWidth: true
                height: Style.space(36)
                radius: Style.cornerRadius
                color: Util.alpha(colForeground, 0.04)
                border.color: root.draftShowAnime ? Util.alpha(colAccent, 0.4) : Util.alpha(colBorder, 0.2)
                border.width: 1

                RowLayout {
                  anchors.fill: parent
                  anchors.margins: Style.space(7)
                  spacing: Style.space(6)

                  Text { text: "󰿎"; font.family: root.fontFamily; font.pixelSize: Style.font.bodySmall; color: root.draftShowAnime ? colAccent : colDim }
                  Text { Layout.fillWidth: true; text: "Library"; font.family: root.fontFamily; font.pixelSize: Style.font.caption; font.bold: true; color: colForeground }

                  Rectangle {
                    width: Style.space(30)
                    height: Style.space(16)
                    radius: 8
                    color: root.draftShowAnime ? colAccent : Util.alpha(colForeground, 0.15)

                    Rectangle {
                      width: Style.space(12)
                      height: Style.space(12)
                      radius: 6
                      color: root.draftShowAnime ? "#12131a" : colDim
                      anchors.verticalCenter: parent.verticalCenter
                      x: root.draftShowAnime ? (parent.width - width - 2) : 2
                      Behavior on x { NumberAnimation { duration: 120 } }
                    }
                  }
                }

                MouseArea {
                  anchors.fill: parent
                  cursorShape: Qt.PointingHandCursor
                  onClicked: {
                    root.draftShowAnime = !root.draftShowAnime
                  }
                }
              }

              // Manga Toggle Tile
              Rectangle {
                visible: settingsPanelItem.activeAccountTab !== "simkl"
                Layout.fillWidth: true
                height: Style.space(36)
                radius: Style.cornerRadius
                color: Util.alpha(colForeground, 0.04)
                border.color: root.draftShowManga ? Util.alpha(colAccent, 0.4) : Util.alpha(colBorder, 0.2)
                border.width: 1

                RowLayout {
                  anchors.fill: parent
                  anchors.margins: Style.space(7)
                  spacing: Style.space(6)

                  Text { text: "󰂿"; font.family: root.fontFamily; font.pixelSize: Style.font.bodySmall; color: root.draftShowManga ? colAccent : colDim }
                  Text { Layout.fillWidth: true; text: "Manga"; font.family: root.fontFamily; font.pixelSize: Style.font.caption; font.bold: true; color: colForeground }

                  Rectangle {
                    width: Style.space(30)
                    height: Style.space(16)
                    radius: 8
                    color: root.draftShowManga ? colAccent : Util.alpha(colForeground, 0.15)

                    Rectangle {
                      width: Style.space(12)
                      height: Style.space(12)
                      radius: 6
                      color: root.draftShowManga ? "#12131a" : colDim
                      anchors.verticalCenter: parent.verticalCenter
                      x: root.draftShowManga ? (parent.width - width - 2) : 2
                      Behavior on x { NumberAnimation { duration: 120 } }
                    }
                  }
                }

                MouseArea {
                  anchors.fill: parent
                  cursorShape: Qt.PointingHandCursor
                  onClicked: {
                    root.draftShowManga = !root.draftShowManga
                  }
                }
              }
            }

            // Col 2: Release Alerts (50% equal width or full width when Simkl)
            ColumnLayout {
              Layout.fillWidth: true
              Layout.preferredWidth: 1
              spacing: Style.space(5)

              RowLayout {
                spacing: Style.space(4)
                Text { text: "󰂚"; font.family: root.fontFamily; font.pixelSize: Style.font.bodySmall; color: colAccent }
                Text { text: "Alerts"; font.family: root.fontFamily; font.pixelSize: Style.font.bodySmall; font.bold: true; color: colForeground }
              }

              // Anime Alerts Toggle Tile
              Rectangle {
                Layout.fillWidth: true
                height: Style.space(36)
                radius: Style.cornerRadius
                color: Util.alpha(colForeground, 0.04)
                border.color: root.draftNotifyOnRelease ? Util.alpha(colAccent, 0.4) : Util.alpha(colBorder, 0.2)
                border.width: 1

                RowLayout {
                  anchors.fill: parent
                  anchors.margins: Style.space(7)
                  spacing: Style.space(6)

                  Text { text: "󰿎"; font.family: root.fontFamily; font.pixelSize: Style.font.bodySmall; color: root.draftNotifyOnRelease ? colAccent : colDim }
                  Text { Layout.fillWidth: true; text: "Episodes"; font.family: root.fontFamily; font.pixelSize: Style.font.caption; font.bold: true; color: colForeground }

                  Rectangle {
                    width: Style.space(30)
                    height: Style.space(16)
                    radius: 8
                    color: root.draftNotifyOnRelease ? colAccent : Util.alpha(colForeground, 0.15)

                    Rectangle {
                      width: Style.space(12)
                      height: Style.space(12)
                      radius: 6
                      color: root.draftNotifyOnRelease ? "#12131a" : colDim
                      anchors.verticalCenter: parent.verticalCenter
                      x: root.draftNotifyOnRelease ? (parent.width - width - 2) : 2
                      Behavior on x { NumberAnimation { duration: 120 } }
                    }
                  }
                }

                MouseArea {
                  anchors.fill: parent
                  cursorShape: Qt.PointingHandCursor
                  onClicked: {
                    root.draftNotifyOnRelease = !root.draftNotifyOnRelease
                  }
                }
              }

              // Manga Alerts Toggle Tile (Hidden for Simkl)
              Rectangle {
                visible: settingsPanelItem.activeAccountTab !== "simkl"
                Layout.fillWidth: true
                height: Style.space(36)
                radius: Style.cornerRadius
                color: Util.alpha(colForeground, 0.04)
                border.color: root.draftNotifyManga ? Util.alpha(colAccent, 0.4) : Util.alpha(colBorder, 0.2)
                border.width: 1

                RowLayout {
                  anchors.fill: parent
                  anchors.margins: Style.space(7)
                  spacing: Style.space(6)

                  Text { text: "󰂿"; font.family: root.fontFamily; font.pixelSize: Style.font.bodySmall; color: root.draftNotifyManga ? colAccent : colDim }
                  Text { Layout.fillWidth: true; text: "Chapters"; font.family: root.fontFamily; font.pixelSize: Style.font.caption; font.bold: true; color: colForeground }

                  Rectangle {
                    width: Style.space(30)
                    height: Style.space(16)
                    radius: 8
                    color: root.draftNotifyManga ? colAccent : Util.alpha(colForeground, 0.15)

                    Rectangle {
                      width: Style.space(12)
                      height: Style.space(12)
                      radius: 6
                      color: root.draftNotifyManga ? "#12131a" : colDim
                      anchors.verticalCenter: parent.verticalCenter
                      x: root.draftNotifyManga ? (parent.width - width - 2) : 2
                      Behavior on x { NumberAnimation { duration: 120 } }
                    }
                  }
                }

                MouseArea {
                  anchors.fill: parent
                  cursorShape: Qt.PointingHandCursor
                  onClicked: {
                    root.draftNotifyManga = !root.draftNotifyManga
                  }
                }
              }
            }
          }

          // Section Divider
          Rectangle {
            Layout.fillWidth: true
            height: 1
            color: Util.alpha(colBorder, 0.2)
          }

          // --------------------------------------------- SECTION: Top Bar Display
          ColumnLayout {
            Layout.fillWidth: true
            spacing: Style.space(6)

            RowLayout {
              spacing: Style.space(4)
              Text {
                text: "󰵪"
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
                color: colAccent
              }
              Text {
                text: "Top Bar Display"
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
                font.bold: true
                color: colForeground
              }
            }

            Rectangle {
              Layout.fillWidth: true
              height: Style.space(32)
              radius: Style.cornerRadius
              color: Util.alpha(colForeground, 0.06)

              RowLayout {
                anchors.fill: parent
                anchors.margins: Style.space(3)
                spacing: Style.space(4)

                Repeater {
                  model: [
                    { id: "icon", label: "Icon Only" },
                    { id: "time", label: "Time Only" },
                    { id: "full", label: "Full" }
                  ]

                    delegate: Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    radius: Style.cornerRadius - 1
                    color: (root.draftTickerMode === modelData.id) 
                      ? colAccent 
                      : (modeHover.containsMouse ? Util.alpha(colForeground, 0.08) : "transparent")

                    Text {
                      anchors.centerIn: parent
                      text: modelData.label
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.caption
                      font.bold: (root.draftTickerMode === modelData.id)
                      color: (root.draftTickerMode === modelData.id) ? "#12131a" : (modeHover.containsMouse ? colForeground : colDim)
                    }

                    MouseArea {
                      id: modeHover
                      anchors.fill: parent
                      hoverEnabled: true
                      cursorShape: Qt.PointingHandCursor
                      onClicked: {
                        root.draftTickerMode = modelData.id
                      }
                    }
                  }
                }
              }
            }

            Text {
              Layout.fillWidth: true
              text: {
                if (root.draftTickerMode === "icon") return "Shows only the plugin glyph (󰵪) on the top bar"
                if (root.draftTickerMode === "time") return "Shows icon + time until next episode (e.g. 󰵪 in 2h)"
                return "Shows icon + show name + countdown (e.g. 󰵪 One Piece Ep 1175 · in 2h)"
              }
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              color: Qt.lighter(colDim, 1.25)
            }
          }

          // Section Divider
          Rectangle {
            Layout.fillWidth: true
            height: 1
            color: Util.alpha(colBorder, 0.2)
          }

          // Background Sync Interval (Full Width Segmented Bar)
          ColumnLayout {
            Layout.fillWidth: true
            spacing: Style.space(6)

            RowLayout {
              spacing: Style.space(4)
              Text {
                text: "󰑐"
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
                color: colAccent
              }
              Text {
                text: "Sync Frequency"
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
                font.bold: true
                color: colForeground
              }
            }

            Rectangle {
              Layout.fillWidth: true
              height: Style.space(32)
              radius: Style.cornerRadius
              color: Util.alpha(colForeground, 0.06)

              RowLayout {
                anchors.fill: parent
                anchors.margins: Style.space(3)
                spacing: Style.space(4)

                Repeater {
                  model: [
                    { label: "15m", val: 15 },
                    { label: "30m", val: 30 },
                    { label: "1h", val: 60 },
                    { label: "2h", val: 120 },
                    { label: "Manual", val: 0 }
                  ]

                  delegate: Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    radius: Style.cornerRadius - 1
                    color: (root.draftCheckIntervalMins === modelData.val) 
                      ? colAccent 
                      : (intHover.containsMouse ? Util.alpha(colForeground, 0.08) : "transparent")

                    Text {
                      anchors.centerIn: parent
                      text: modelData.label
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.caption
                      font.bold: (root.draftCheckIntervalMins === modelData.val)
                      color: (root.draftCheckIntervalMins === modelData.val) ? "#12131a" : (intHover.containsMouse ? colForeground : colDim)
                    }

                    MouseArea {
                      id: intHover
                      anchors.fill: parent
                      hoverEnabled: true
                      cursorShape: Qt.PointingHandCursor
                      onClicked: {
                        root.draftCheckIntervalMins = modelData.val
                      }
                    }
                  }
                }
              }
            }
          }

          // --------------------------------------------- SECTION 4: Custom Banner (own bottom field)
          ColumnLayout {
            Layout.fillWidth: true
            spacing: Style.space(6)

            RowLayout {
              spacing: Style.space(4)
              Text {
                text: "󰸭"
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
                color: colAccent
              }
              Text {
                text: "Custom Banner"
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
                font.bold: true
                color: colForeground
              }
            }

            TextField {
              id: bannerInput
              Layout.fillWidth: true
              text: root.draftCustomBanner
              placeholderText: "Banner image URL or local file path"
              activeFocusOnPress: true

              onTextEdited: {
                root.draftCustomBanner = text.trim()
              }

              Keys.onPressed: function(event) {
                if (event.key === Qt.Key_Escape) {
                  root.isSettingsOpen = false
                  event.accepted = true
                }
              }
            }

            Text {
              Layout.fillWidth: true
              text: root.draftCustomBanner.trim().length > 0
                ? "✓ Custom banner image configured"
                : "Leave empty to auto-sync your account profile banner"
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              color: root.draftCustomBanner.trim().length > 0 ? colAccent : Qt.lighter(colDim, 1.25)
            }
          }

          // --------------------------------------------- SECTION 5: Actions (Test | Save & Sync)
          RowLayout {
            Layout.fillWidth: true
            spacing: Style.space(10)

            // Test Button
            Rectangle {
              Layout.fillWidth: true
              height: Style.space(36)
              radius: Style.cornerRadius
              color: testNotifHover.containsMouse ? Util.alpha(colAccent, 0.25) : Util.alpha(colForeground, 0.08)
              border.color: testNotifHover.containsMouse ? colAccent : colBorder
              border.width: 1

              RowLayout {
                anchors.centerIn: parent
                spacing: Style.space(6)

                Text {
                  text: "󰂚"
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.bodySmall
                  color: colAccent
                }

                Text {
                  text: "Test Notification"
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  font.bold: true
                  color: colForeground
                }
              }

              MouseArea {
                id: testNotifHover
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                  if (host && host.testNotification) host.testNotification()
                }
              }
            }

            // Sync Button (Enabled ONLY if account present)
            Rectangle {
              Layout.fillWidth: true
              height: Style.space(36)
              radius: Style.cornerRadius
              color: root.canSync ? (syncBtnHover.containsMouse ? Qt.lighter(colAccent, 1.1) : colAccent) : Util.alpha(colForeground, 0.08)
              border.color: root.canSync ? colAccent : colBorder
              border.width: 1
              opacity: root.canSync ? 1.0 : 0.4

              RowLayout {
                anchors.centerIn: parent
                spacing: Style.space(6)

                Text {
                  text: "󰑐"
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.bodySmall
                  color: root.canSync ? "#12131a" : colDim
                }

                Text {
                  text: (root.draftProvider === "simkl" && root.simklToken.length > 0) ? "Sync" : "Save & Sync"
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  font.bold: true
                  color: root.canSync ? "#12131a" : colDim
                }
              }

              MouseArea {
                id: syncBtnHover
                anchors.fill: parent
                hoverEnabled: root.canSync
                cursorShape: root.canSync ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: {
                  if (root.canSync && host) {
                    if (host.applySettings) {
                      host.applySettings({
                        showAnime: root.draftShowAnime,
                        showManga: root.draftShowManga,
                        notifyOnRelease: root.draftNotifyOnRelease,
                        notifyManga: root.draftNotifyManga,
                        tickerMode: root.draftTickerMode,
                        checkIntervalMins: root.draftCheckIntervalMins
                      })
                    }
                    var accountChanged = (root.draftProvider !== root.provider) ||
                                         (root.draftProvider !== "simkl" && root.draftUserName !== root.userName) ||
                                         (root.draftCustomBanner !== root.customBanner)
                    if (accountChanged) {
                      if (host.applyAccount) {
                        host.applyAccount(root.draftProvider, root.draftUserName, root.draftCustomBanner)
                      }
                    } else {
                      if (host.sync) host.sync()
                    }
                    root.isSettingsOpen = false
                  }
                }
              }
            }
          }
        }
      }
    }
  }
}
