' Audiobook player with resume.
'  - plays the book's audio files as one playlist, starting at the saved spot
'  - saves progress to Book Orbit every 15 seconds, on pause, and on exit
'  - chapter list, +/- skips, sleep timer
' Streaming auth: the Authorization header is attached to each track. Access
' tokens last about 15 minutes, so on a playback error the screen refreshes the
' token and resumes from where it was. An API key never expires and avoids that.

sub init()
    m.audio = m.top.findNode("audio")
    m.cover = m.top.findNode("cover")
    m.titleLabel = m.top.findNode("title")
    m.authorsLabel = m.top.findNode("authors")
    m.chapterLabel = m.top.findNode("chapter")
    m.stateLabel = m.top.findNode("state")
    m.fill = m.top.findNode("trackFill")
    m.elapsed = m.top.findNode("elapsed")
    m.sleepInfo = m.top.findNode("sleepInfo")
    m.panel = m.top.findNode("panel")
    m.panelTitle = m.top.findNode("panelTitle")
    m.panelList = m.top.findNode("panelList")
    m.tick = m.top.findNode("tick")
    m.saveTimer = m.top.findNode("saveTimer")

    m.assets = []
    m.chapters = []
    m.totalSec = 0
    m.baseIndex = 0
    m.pendingSeek = 0
    m.seeked = true
    m.started = false
    m.panelMode = ""
    m.sleepAt = 0
    m.tasks = []
    m.errorCount = 0
    m.lastSavedPos = -1
    m.lastSavedIdx = -1
    m.lastKnownAbs = 0
    m.loaded = false
    m.finished = false

    m.audio.observeField("state", "onAudioState")
    m.audio.observeField("contentIndex", "onTrackChanged")
    m.tick.observeField("fire", "onTick")
    m.saveTimer.observeField("fire", "onSaveTimer")
    m.panelList.observeField("itemSelected", "onPanelSelected")
end sub

sub activate()
    if m.loaded then
        m.top.setFocus(true)
        return
    end if
    m.loaded = true
    print "BookOrbit player: opened book " + idStr(m.top.args.bookId)
    a = m.top.args
    m.bookId = a.bookId
    m.titleLabel.text = a.title
    m.authorsLabel.text = a.authors
    if a.posterPath <> invalid and a.posterPath <> "" then m.cover.uri = a.posterPath
    m.stateLabel.text = "Loading audiobook..."
    m.top.setFocus(true)

    task = CreateObject("roSGNode", "ApiTask")
    task.request = { tag: "manifest", method: "GET", path: "/api/v1/audiobooks/" + idStr(m.bookId) + "/manifest", minTtl: 780 }
    task.observeField("response", "onManifest")
    m.tasks.Push(task)
    task.control = "run"
end sub

sub deactivate()
    stopEverything()
end sub

sub stopEverything()
    m.tick.control = "stop"
    m.saveTimer.control = "stop"
    m.audio.control = "stop"
end sub

' ---------- manifest ----------
sub onManifest(event as object)
    res = event.getData()
    print "BookOrbit player: manifest status=" + res.status.ToStr() + " ok=" + res.ok.ToStr()
    if not res.ok then
        m.stateLabel.text = res.error
        return
    end if
    mf = res.json
    if mf = invalid or mf.assets = invalid or mf.assets.Count() = 0 then
        m.stateLabel.text = "This book has no playable audio files."
        return
    end if

    ' order by sequence
    list = []
    for each a in mf.assets
        list.Push(a)
    end for
    sorted = true
    for i = 1 to list.Count() - 1
        if numOr(list[i].sequence, i) < numOr(list[i - 1].sequence, i - 1) then sorted = false
    end for
    if not sorted then
        list.SortBy("sequence")
    end if

    m.assets = []
    cursor = 0.0
    allKnown = true
    for i = 0 to list.Count() - 1
        a = list[i]
        dur = 0.0
        if isNum(a.durationMs) then
            dur = a.durationMs / 1000.0
        else
            allKnown = false
        end if
        m.assets.Push({
            assetId: a.assetId,
            fileId: a.fileId,
            format: LCase(strOr(a.format, "")),
            durSec: dur,
            startAbs: cursor,
            label: "Part " + (i + 1).ToStr()
        })
        cursor = cursor + dur
    end for
    m.totalSec = cursor
    if isNum(mf.totalDurationMs) and mf.totalDurationMs > 0 then m.totalSec = mf.totalDurationMs / 1000.0
    m.revision = strOr(mf.revision, "")

    m.chapters = []
    if mf.chapters <> invalid then
        for each c in mf.chapters
            m.chapters.Push({
                title: strOr(c.title, "Chapter"),
                startSec: numOr(c.startMs, 0) / 1000.0,
                assetId: strOr(c.assetId, ""),
                offsetSec: numOr(c.assetOffsetMs, 0) / 1000.0
            })
        end for
    end if
    if m.chapters.Count() = 0 then
        for each a in m.assets
            m.chapters.Push({ title: a.label, startSec: a.startAbs, assetId: a.assetId, offsetSec: 0.0 })
        end for
    end if

    ' where to start
    idx = 0
    posSec = 0.0
    resume = m.top.args.resume
    if m.top.args.startOver <> true and resume <> invalid and resume.currentFileId <> invalid then
        for i = 0 to m.assets.Count() - 1
            if m.assets[i].fileId = resume.currentFileId then
                idx = i
                posSec = numOr(resume.positionSeconds, 0)
                exit for
            end if
        end for
    end if
    startPlayback(idx, posSec)
end sub

' ---------- playback ----------
' Starts (or jumps to) a track with a freshly checked access token, so the
' stream header stays valid for as long as possible.
sub beginAt(idx as integer, posSec as float)
    m.audio.control = "pause"
    m.stateLabel.text = "Jumping..."
    m.resumeIdx = idx
    m.resumePos = posSec
    task = CreateObject("roSGNode", "ApiTask")
    task.request = { tag: "ping", method: "GET", path: "/api/v1/auth/me", minTtl: 780 }
    task.observeField("response", "onBeginReady")
    m.tasks.Push(task)
    task.control = "run"
end sub

sub onBeginReady(event as object)
    res = event.getData()
    if res.ok then
        startPlayback(m.resumeIdx, m.resumePos)
    else
        m.stateLabel.text = res.error
    end if
end sub

function streamFormatFor(fmt as string) as string
    if fmt = "mp3" then return "mp3"
    if fmt = "m4a" or fmt = "m4b" then return "mp4"
    return ""
end function

sub startPlayback(idx as integer, posSec as float)
    if idx < 0 then idx = 0
    if idx >= m.assets.Count() then idx = m.assets.Count() - 1
    m.audio.control = "stop"
    m.baseIndex = idx
    m.pendingSeek = posSec
    m.seeked = (posSec < 1)
    m.finished = false

    g = m.global
    auth = authHeaderValue()
    root = CreateObject("roSGNode", "ContentNode")
    for i = idx to m.assets.Count() - 1
        a = m.assets[i]
        c = root.CreateChild("ContentNode")
        c.url = g.serverUrl + "/api/v1/audiobooks/" + idStr(m.bookId) + "/assets/" + a.assetId + "/content"
        c.title = m.top.args.title
        sf = streamFormatFor(a.format)
        if sf <> "" then c.streamFormat = sf
        if auth <> "" then c.HttpHeaders = ["Authorization:" + auth]
        c.ContentType = "audio"
    end for
    m.audio.contentIsPlaylist = true
    m.audio.content = root
    m.audio.control = "play"
    print "BookOrbit player: started playlist of " + (m.assets.Count() - idx).ToStr() + " track(s) from index " + idx.ToStr()
    m.stateLabel.text = "Starting..."
    m.tick.control = "start"
    m.saveTimer.control = "start"
    updateChapterLabel(m.assets[idx].startAbs + posSec)
end sub

function currentAssetIndex() as integer
    idx = m.baseIndex + m.audio.contentIndex
    if m.audio.contentIndex < 0 then idx = m.baseIndex
    if idx >= m.assets.Count() then idx = m.assets.Count() - 1
    if idx < 0 then idx = 0
    return idx
end function

function currentAbs() as float
    idx = currentAssetIndex()
    posSec = m.audio.position
    if posSec = invalid then posSec = 0
    return m.assets[idx].startAbs + posSec
end function

sub onAudioState(event as object)
    state = m.audio.state
    print "BookOrbit player: audio state=" + state
    if state = "playing" then
        m.errorCount = 0
        m.stateLabel.text = "Playing"
        if not m.seeked then
            m.seeked = true
            if m.pendingSeek >= 1 then m.audio.seek = m.pendingSeek
        end if
    else if state = "paused" then
        m.stateLabel.text = "Paused"
        saveProgress(false)
    else if state = "buffering" then
        m.stateLabel.text = "Buffering..."
    else if state = "finished" then
        m.finished = true
        m.stateLabel.text = "Finished"
        saveProgress(true)
        m.tick.control = "stop"
    else if state = "error" then
        handleError()
    end if
end sub

sub handleError()
    m.errorCount = m.errorCount + 1
    idx = currentAssetIndex()
    posSec = m.audio.position
    if posSec = invalid then posSec = 0
    print "BookOrbit player: audio error code=" + m.audio.errorCode.ToStr() + " msg=" + strOr(m.audio.errorMsg, "")
    if m.errorCount > 3 then
        m.stateLabel.text = "Playback failed: " + strOr(m.audio.errorMsg, "error") + " (code " + m.audio.errorCode.ToStr() + ")"
        return
    end if
    m.stateLabel.text = "Reconnecting..."
    m.resumeIdx = idx
    m.resumePos = posSec
    ' a stale access token is the usual cause: refresh it, then carry on
    task = CreateObject("roSGNode", "ApiTask")
    task.request = { tag: "ping", method: "GET", path: "/api/v1/auth/me", minTtl: 900 }
    task.observeField("response", "onReconnectReady")
    m.tasks.Push(task)
    task.control = "run"
end sub

sub onReconnectReady(event as object)
    res = event.getData()
    if res.ok then
        startPlayback(m.resumeIdx, m.resumePos)
    else
        m.stateLabel.text = res.error
    end if
end sub

sub onTrackChanged(event as object)
    saveProgress(false)
end sub

' ---------- ticking UI / sleep ----------
sub onTick(event as object)
    if m.assets.Count() = 0 then return
    absPos = currentAbs()
    m.lastKnownAbs = absPos
    total = m.totalSec
    if total > 0 then
        frac = absPos / total
        if frac > 1 then frac = 1
        if frac < 0 then frac = 0
        m.fill.width = Int(740 * frac)
        m.elapsed.text = fmtTime(absPos) + " / " + fmtTime(total) + "   (" + Int(frac * 100).ToStr() + "%)"
    else
        m.elapsed.text = fmtTime(absPos)
    end if
    updateChapterLabel(absPos)

    if m.sleepAt > 0 then
        remaining = m.sleepAt - nowSeconds()
        if remaining <= 0 then
            m.sleepAt = 0
            m.sleepInfo.text = ""
            m.audio.control = "pause"
        else
            m.sleepInfo.text = "Sleep timer: " + fmtTime(remaining) + " left"
        end if
    end if
end sub

sub updateChapterLabel(absPos as float)
    ch = chapterAt(absPos)
    if ch >= 0 then
        m.chapterLabel.text = m.chapters[ch].title
    end if
end sub

function chapterAt(absPos as float) as integer
    found = -1
    for i = 0 to m.chapters.Count() - 1
        if m.chapters[i].startSec <= absPos + 0.5 then found = i
    end for
    return found
end function

' ---------- saving ----------
sub onSaveTimer(event as object)
    if m.audio.state = "playing" then saveProgress(false)
end sub

sub saveProgress(finished as boolean)
    if m.assets.Count() = 0 then return
    if not m.started and m.audio.state <> "playing" and m.audio.state <> "paused" and not finished then return
    m.started = true
    idx = currentAssetIndex()
    asset = m.assets[idx]
    posSec = m.audio.position
    if posSec = invalid then posSec = 0
    pct = 0.0
    if m.totalSec > 0 then pct = (asset.startAbs + posSec) / m.totalSec * 100
    if finished then
        pct = 100
        posSec = asset.durSec
    end if
    if pct > 100 then pct = 100
    if pct < 0 then pct = 0
    if not finished and Abs(posSec - m.lastSavedPos) < 2 and idx = m.lastSavedIdx then return
    m.lastSavedPos = posSec
    m.lastSavedIdx = idx
    body = {
        "percentage": pct,
        "currentFileId": asset.fileId,
        "positionSeconds": posSec
    }
    req = { tag: "save", method: "PATCH", path: "/api/v1/books/" + idStr(m.bookId) + "/audio-progress", body: body }
    m.top.getScene().callFunc("queueRequest", req)
end sub

' ---------- keys ----------
function onKeyEvent(key as string, press as boolean) as boolean
    if not press then return false
    if m.panel.visible then
        if key = "back" or key = "options" then
            hidePanel()
            return true
        end if
        return false
    end if

    if key = "back" then
        saveProgress(false)
        m.top.request = { action: "back" }
        return true
    else if key = "OK" or key = "play" then
        state = m.audio.state
        if state = "playing" then
            m.audio.control = "pause"
        else if state = "paused" then
            m.audio.control = "resume"
        else if m.finished then
            beginAt(0, 0)
        end if
        return true
    else if key = "left" or key = "rewind" then
        skipBy(-15)
        return true
    else if key = "right" or key = "fastforward" then
        skipBy(30)
        return true
    else if key = "up" then
        jumpChapter(1)
        return true
    else if key = "down" then
        jumpChapter(-1)
        return true
    else if key = "options" then
        showPanel("menu")
        return true
    end if
    return false
end function

sub skipBy(delta as float)
    if m.assets.Count() = 0 then return
    idx = currentAssetIndex()
    posSec = m.audio.position
    if posSec = invalid then posSec = 0
    target = posSec + delta
    asset = m.assets[idx]
    if target < 0 then
        if idx > 0 then
            prev = m.assets[idx - 1]
            newPos = prev.durSec + target
            if newPos < 0 then newPos = 0
            beginAt(idx - 1, newPos)
        else
            m.audio.seek = 0
        end if
    else if asset.durSec > 0 and target >= asset.durSec - 1 then
        if idx < m.assets.Count() - 1 then
            beginAt(idx + 1, 0)
        else
            m.audio.control = "skipcontent"
        end if
    else
        m.audio.seek = target
    end if
end sub

sub jumpChapter(direction as integer)
    if m.chapters.Count() = 0 then return
    absPos = currentAbs()
    cur = chapterAt(absPos)
    if cur < 0 then cur = 0
    target = cur + direction
    if direction < 0 then
        ' first press goes to the start of this chapter, second to the one before
        if absPos - m.chapters[cur].startSec > 4 then target = cur
    end if
    if target < 0 then target = 0
    if target >= m.chapters.Count() then return
    playChapter(target)
end sub

sub playChapter(ci as integer)
    ch = m.chapters[ci]
    for i = 0 to m.assets.Count() - 1
        if m.assets[i].assetId = ch.assetId then
            posSec = ch.offsetSec
            if ch.assetId = "" then posSec = 0
            beginAt(i, posSec)
            return
        end if
    end for
    ' chapter without a known asset: find it on the book timeline
    for i = m.assets.Count() - 1 to 0 step -1
        if m.assets[i].startAbs <= ch.startSec then
            beginAt(i, ch.startSec - m.assets[i].startAbs)
            return
        end if
    end for
end sub

' ---------- chapter / sleep panel ----------
sub showPanel(mode as string)
    m.panelMode = mode
    content = CreateObject("roSGNode", "ContentNode")
    focusIdx = 0
    if mode = "menu" then
        m.panelTitle.text = "Options"
        addItem(content, "Chapters...")
        addItem(content, "Sleep timer: 15 minutes")
        addItem(content, "Sleep timer: 30 minutes")
        addItem(content, "Sleep timer: 60 minutes")
        addItem(content, "Sleep timer off")
        addItem(content, "Close")
    else
        m.panelTitle.text = "Chapters"
        cur = chapterAt(currentAbs())
        for i = 0 to m.chapters.Count() - 1
            label = m.chapters[i].title
            if i = cur then
                label = "> " + label
                focusIdx = i
            end if
            addItem(content, label)
        end for
    end if
    m.panelList.content = content
    m.panelList.jumpToItem = focusIdx
    m.panel.visible = true
    m.panelList.setFocus(true)
end sub

sub addItem(content as object, label as string)
    item = content.CreateChild("ContentNode")
    item.title = label
end sub

sub hidePanel()
    m.panel.visible = false
    m.top.setFocus(true)
end sub

sub onPanelSelected(event as object)
    idx = event.getData()
    if m.panelMode = "chapters" then
        hidePanel()
        playChapter(idx)
        return
    end if
    if idx = 0 then
        showPanel("chapters")
        return
    else if idx = 1 then
        m.sleepAt = nowSeconds() + 15 * 60
    else if idx = 2 then
        m.sleepAt = nowSeconds() + 30 * 60
    else if idx = 3 then
        m.sleepAt = nowSeconds() + 60 * 60
    else if idx = 4 then
        m.sleepAt = 0
        m.sleepInfo.text = ""
    end if
    hidePanel()
end sub
