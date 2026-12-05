' One book: details, resume point, and the buttons that make sense for it.

sub init()
    m.cover = m.top.findNode("cover")
    m.titleLabel = m.top.findNode("title")
    m.authors = m.top.findNode("authors")
    m.meta = m.top.findNode("meta")
    m.description = m.top.findNode("description")
    m.buttons = m.top.findNode("buttons")
    m.status = m.top.findNode("status")
    m.tasks = []
    m.detail = invalid
    m.resume = invalid
    m.actions = []
    m.loaded = false
    m.buttons.observeField("buttonSelected", "onButton")
end sub

sub activate()
    if m.loaded then
        m.buttons.setFocus(true)
        refreshProgress()
        return
    end if
    m.loaded = true
    book = m.top.args.book
    m.book = book
    m.titleLabel.text = book.title
    m.authors.text = book.authors
    metaText = kindLabel(book.kind)
    if book.narrators <> "" then metaText = metaText + "   -   Narrated by " + book.narrators
    if book.series <> "" then metaText = metaText + "   -   " + book.series
    m.meta.text = metaText
    if book.posterPath <> invalid and book.posterPath <> "" then m.cover.uri = book.posterPath
    setButtons(["Back"], ["back"])
    m.description.text = "Loading description..."
    m.status.text = "Loading..."
    apiGet("detail", "/api/v1/books/" + idStr(book.id), "onDetail")
    refreshProgress()
    m.buttons.setFocus(true)
end sub

sub deactivate()
end sub

sub apiGet(tag as string, path as string, callback as string)
    task = CreateObject("roSGNode", "ApiTask")
    task.request = { tag: tag, method: "GET", path: path }
    task.observeField("response", callback)
    m.tasks.Push(task)
    task.control = "run"
end sub

sub refreshProgress()
    book = m.book
    if book = invalid then return
    if book.kind = "audio" then
        apiGet("progress", "/api/v1/books/" + idStr(book.id) + "/audio-progress", "onProgress")
    end if
end sub

sub onDetail(event as object)
    res = event.getData()
    print "BookOrbit detail: status=" + res.status.ToStr() + " ok=" + res.ok.ToStr()
    if not res.ok or res.json = invalid then
        m.status.text = res.error
        m.description.text = "Description unavailable."
        return
    end if
    m.detail = res.json
    m.status.text = ""
    desc = ""
    if isStr(m.detail.description) then desc = m.detail.description
    ' descriptions can contain simple html tags
    desc = stripTags(desc)
    if desc = "" then desc = "No description available for this book."
    print "BookOrbit detail: description chars=" + Len(desc).ToStr()
    m.description.text = desc
    buildButtons()
end sub

sub onProgress(event as object)
    res = event.getData()
    if res.ok then m.resume = res.json else m.resume = invalid
    buildButtons()
end sub

function stripTags(s as string) as string
    r = CreateObject("roRegex", "<[^>]*>", "")
    out = r.ReplaceAll(s, " ")
    out = out.Replace("&amp;", "&")
    out = out.Replace("&nbsp;", " ")
    out = out.Replace("&quot;", Chr(34))
    out = out.Replace("&#39;", "'")
    out = out.Replace("&lt;", "<")
    out = out.Replace("&gt;", ">")
    r2 = CreateObject("roRegex", "\s+", "")
    return r2.ReplaceAll(out, " ").Trim()
end function

sub setButtons(labels as object, actions as object)
    m.actions = actions
    m.buttons.buttons = labels
end sub

sub buildButtons()
    book = m.book
    files = book.files
    if m.detail <> invalid and m.detail.files <> invalid then files = m.detail.files
    labels = []
    actions = []

    hasAudio = firstFileOf(files, audioFormats()) <> invalid
    epub = firstFileOf(files, ["epub"])
    comic = firstFileOf(files, comicFormats())

    if hasAudio then
        posSec = 0
        pct = 0
        if m.resume <> invalid and m.resume.positionSeconds <> invalid then
            posSec = numOr(m.resume.positionSeconds, 0)
            pct = numOr(m.resume.percentage, 0)
        end if
        if pct > 0 and pct < 99.5 then
            labels.Push("Resume (" + Int(pct).ToStr() + "% listened)")
            actions.Push("resume")
            labels.Push("Start from the beginning")
            actions.Push("start")
        else
            labels.Push("Play")
            actions.Push("start")
        end if
    end if
    if epub <> invalid then
        labels.Push("Read (plain text)")
        actions.Push("epub")
    end if
    if comic <> invalid then
        labels.Push("Read comic")
        actions.Push("comic")
    end if
    labels.Push("Back")
    actions.Push("back")
    setButtons(labels, actions)
    if not hasAudio and epub = invalid and comic = invalid then
        kind = book.kind
        if kind = "pdf" then
            m.status.text = "PDFs can't be shown on a Roku. Open this one in the Book Orbit web reader."
        else
            m.status.text = "This format can't be opened on a Roku."
        end if
    end if
    m.buttons.setFocus(true)
end sub

sub onButton(event as object)
    idx = event.getData()
    if idx < 0 or idx >= m.actions.Count() then return
    action = m.actions[idx]
    book = m.book
    base = {
        bookId: book.id,
        title: book.title,
        authors: book.authors,
        posterPath: book.posterPath
    }
    if action = "back" then
        m.top.request = { action: "back" }
    else if action = "resume" or action = "start" then
        args = base
        args.startOver = (action = "start")
        args.resume = m.resume
        m.top.request = { action: "play", args: args }
    else if action = "epub" then
        file = firstFileOf(m.detail.files, ["epub"])
        base.fileId = file.id
        m.top.request = { action: "readEpub", args: base }
    else if action = "comic" then
        file = firstFileOf(m.detail.files, comicFormats())
        base.fileId = file.id
        m.top.request = { action: "readComic", args: base }
    end if
end sub

function onKeyEvent(key as string, press as boolean) as boolean
    if not press then return false
    ' Right moves into the description so long text can be scrolled; Left/Back returns to the buttons.
    if key = "right" and m.buttons.isInFocusChain() and not m.description.isInFocusChain() then
        m.description.setFocus(true)
        return true
    end if
    if m.description.isInFocusChain() and (key = "left" or key = "back") then
        m.buttons.setFocus(true)
        return true
    end if
    if key = "back" then
        m.top.request = { action: "back" }
        return true
    end if
    return false
end function
