' Browse everything in Book Orbit across all libraries you can see.

sub init()
    m.menu = m.top.findNode("menu")
    m.grid = m.top.findNode("grid")
    m.empty = m.top.findNode("empty")
    m.info = m.top.findNode("info")
    m.statusLabel = m.top.findNode("status")

    m.views = [
        { id: "continue", label: "Continue" },
        { id: "audio", label: "Audiobooks" },
        { id: "ebook", label: "Ebooks" },
        { id: "comic", label: "Comics" },
        { id: "all", label: "Everything" },
        { id: "search", label: "Search..." },
        { id: "settings", label: "Settings" }
    ]
    menuContent = CreateObject("roSGNode", "ContentNode")
    for each v in m.views
        item = menuContent.CreateChild("ContentNode")
        item.title = v.label
    end for
    m.menu.content = menuContent
    m.menu.jumpToItem = 1
    m.viewIndex = 1
    m.query = ""
    m.items = invalid
    m.page = 0
    m.total = 0
    m.loading = false
    m.hasMore = false
    m.loadedSignature = ""
    m.coverTasks = []
    m.tasks = []
    m.generation = 0
    m.focusOnGrid = false
    m.dialog = invalid

    m.menu.observeField("itemFocused", "onMenuFocused")
    m.menu.observeField("itemSelected", "onMenuSelected")
    m.grid.observeField("itemSelected", "onGridSelected")
    m.grid.observeField("itemFocused", "onGridFocused")
end sub

function signature() as string
    g = m.global
    return g.serverUrl + "|" + g.authMode + "|" + g.username + "|" + Left(g.apiKey, 12) + "|" + Left(g.refreshToken, 8)
end function

sub activate()
    if m.loadedSignature <> signature() then
        m.loadedSignature = signature()
        m.statusLabel.text = m.global.serverUrl
        loadView(true)
    end if
    if m.grid.content <> invalid and m.grid.content.getChildCount() > 0 and m.focusOnGrid = true then
        m.grid.setFocus(true)
    else
        m.menu.setFocus(true)
    end if
end sub

sub deactivate()
end sub

sub stopCoverTasks()
    for each t in m.coverTasks
        t.control = "stop"
    end for
    m.coverTasks = []
end sub

function currentView() as object
    return m.views[m.viewIndex]
end function

sub onMenuFocused(event as object)
    ' nothing: selection happens with OK
end sub

sub onMenuSelected(event as object)
    idx = event.getData()
    view = m.views[idx]
    if view.id = "settings" then
        m.top.request = { action: "settings" }
        return
    end if
    if view.id = "search" then
        askSearch()
        return
    end if
    m.viewIndex = idx
    m.query = ""
    loadView(true)
    m.focusOnGrid = true
    m.grid.setFocus(true)
end sub

sub askSearch()
    dlg = CreateObject("roSGNode", "KeyboardDialog")
    dlg.title = "Search Book Orbit"
    dlg.message = ["Title, author, series..."]
    dlg.text = m.query
    dlg.buttons = ["Search", "Cancel"]
    dlg.observeFieldScoped("buttonSelected", "onSearchButton")
    m.dialog = dlg
    m.top.getScene().dialog = dlg
end sub

sub onSearchButton(event as object)
    idx = event.getData()
    text = m.dialog.text
    m.dialog.close = true
    m.dialog = invalid
    m.menu.setFocus(true)
    if idx <> 0 then return
    text = text.Trim()
    if text = "" then return
    m.viewIndex = 5
    m.menu.jumpToItem = 5
    m.query = text
    loadView(true)
    m.focusOnGrid = true
    m.grid.setFocus(true)
end sub

' ---------- loading ----------
function buildBody(page as integer) as object
    body = {
        "sort": [{ "field": "title", "dir": "asc" }],
        "pagination": { "page": page, "size": 60 }
    }
    view = currentView()
    rules = []
    if view.id = "continue" then
        body["sort"] = [{ "field": "lastReadAt", "dir": "desc" }]
        rules.Push({ "type": "rule", "field": "readProgress", "operator": "isInProgress" })
    else if view.id = "audio" then
        rules.Push({ "type": "rule", "field": "format", "operator": "includesAny", "value": audioFormats() })
    else if view.id = "ebook" then
        rules.Push({ "type": "rule", "field": "format", "operator": "includesAny", "value": ebookFormats() })
    else if view.id = "comic" then
        rules.Push({ "type": "rule", "field": "format", "operator": "includesAny", "value": comicFormats() })
    end if
    if m.query <> "" then
        body["q"] = m.query
        body["sort"] = [{ "field": "relevance", "dir": "desc" }]
    end if
    if rules.Count() > 0 then
        body["filter"] = { "type": "group", "join": "AND", "rules": rules }
    end if
    return body
end function

sub loadView(reset as boolean)
    if reset then
        m.generation = m.generation + 1
        stopCoverTasks()
        clearCoverFiles()
        m.items = CreateObject("roSGNode", "ContentNode")
        m.grid.content = invalid
        m.page = 0
        m.total = 0
        m.hasMore = false
        m.empty.visible = false
        m.info.text = ""
    end if
    m.loading = true
    label = currentView().label
    if m.query <> "" then label = "Search: " + m.query
    m.top.findNode("title").text = "Book Orbit  -  " + label
    request = { tag: "books", method: "POST", path: "/api/v1/books/query", body: buildBody(m.page), context: { gen: m.generation } }
    task = CreateObject("roSGNode", "ApiTask")
    task.request = request
    task.observeField("response", "onBooks")
    m.tasks.Push(task)
    task.control = "run"
end sub

sub clearCoverFiles()
    fs = CreateObject("roFileSystem")
    files = fs.GetDirectoryListing("tmp:/")
    if files = invalid then return
    for each f in files
        if Left(f, 8) = "bocover_" then fs.Delete("tmp:/" + f)
    end for
end sub

sub onBooks(event as object)
    res = event.getData()
    if res.context <> invalid and res.context.gen <> m.generation then return
    m.loading = false
    if not res.ok then
        if res.needsSignIn then
            m.empty.text = res.error + Chr(10) + "Press * (options) to open Settings."
        else
            m.empty.text = res.error
        end if
        m.empty.visible = (m.items.getChildCount() = 0)
        return
    end if

    j = res.json
    if j = invalid or j.items = invalid then
        m.empty.text = "Unexpected answer from the server."
        m.empty.visible = true
        return
    end if

    firstNew = m.items.getChildCount()
    for each card in j.items
        data = bookFromCard(card)
        item = CreateObject("roSGNode", "BookItem")
        item.bookData = data
        item.shortDescriptionLine1 = data.title
        sub2 = data.authors
        if data.progress > 0 and data.progress < 100 then
            sub2 = Int(data.progress).ToStr() + "% - " + data.authors
        end if
        item.shortDescriptionLine2 = sub2
        m.items.appendChild(item)
    end for
    if firstNew = 0 and m.items.getChildCount() > 0 then m.grid.content = m.items
    m.total = Int(numOr(j.total, m.items.getChildCount()))
    m.page = m.page + 1
    m.hasMore = (m.items.getChildCount() < m.total) and (j.items.Count() > 0)

    lastNew = m.items.getChildCount()
    if lastNew > firstNew then
        cover = CreateObject("roSGNode", "CoverTask")
        cover.items = m.items
        cover.fromIndex = firstNew
        cover.toIndex = lastNew
        m.coverTasks.Push(cover)
        cover.control = "run"
    end if

    if m.items.getChildCount() = 0 then
        if m.query <> "" then
            m.empty.text = "Nothing matched '" + m.query + "'."
        else
            m.empty.text = "Nothing here yet."
        end if
        m.empty.visible = true
    else
        m.empty.visible = false
        m.statusLabel.text = m.items.getChildCount().ToStr() + " of " + m.total.ToStr() + " - " + m.global.serverUrl
    end if
end sub

' ---------- grid ----------
sub onGridFocused(event as object)
    idx = event.getData()
    if m.items = invalid then return
    if idx < 0 or idx >= m.items.getChildCount() then return
    item = m.items.getChild(idx)
    d = item.bookData
    if d <> invalid then
        text = d.title
        if d.authors <> "" then text = text + "  -  " + d.authors
        text = text + "  (" + kindLabel(d.kind) + ")"
        m.info.text = text
    end if
    if m.hasMore and not m.loading and idx >= m.items.getChildCount() - 10 then
        loadView(false)
    end if
end sub

sub onGridSelected(event as object)
    idx = event.getData()
    item = m.items.getChild(idx)
    if item = invalid then return
    data = item.bookData
    ' remember the already-downloaded cover so the detail page can reuse it
    data.posterPath = item.HDPosterUrl
    m.top.request = { action: "openBook", book: data }
end sub

function onKeyEvent(key as string, press as boolean) as boolean
    if not press then return false
    if key = "options" then
        m.top.request = { action: "settings" }
        return true
    end if
    if m.menu.hasFocus() then
        if key = "right" and m.items <> invalid and m.items.getChildCount() > 0 then
            m.focusOnGrid = true
            m.grid.setFocus(true)
            return true
        end if
    else if m.grid.hasFocus() then
        if key = "left" or key = "back" then
            m.focusOnGrid = false
            m.menu.setFocus(true)
            return true
        end if
    end if
    return false
end function
