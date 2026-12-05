' Very simple comic page viewer: Right/OK next page, Left previous.
' The page number is remembered on this Roku only (not synced to the server).

sub init()
    m.page = m.top.findNode("page")
    m.status = m.top.findNode("status")
    m.counter = m.top.findNode("counter")
    m.tasks = []
    m.count = 0
    m.index = 0
    m.loaded = false
    m.wanted = -1
end sub

sub activate()
    if m.loaded then
        m.top.setFocus(true)
        return
    end if
    m.loaded = true
    m.top.setFocus(true)
    a = m.top.args
    m.fileId = a.fileId
    m.status.text = "Loading..."
    task = CreateObject("roSGNode", "ApiTask")
    task.request = { tag: "pages", method: "GET", path: "/api/v1/cbz/files/" + idStr(m.fileId) + "/pages" }
    task.observeField("response", "onPages")
    m.tasks.Push(task)
    task.control = "run"
end sub

sub deactivate()
    clearFiles()
end sub

sub clearFiles()
    fs = CreateObject("roFileSystem")
    files = fs.GetDirectoryListing("tmp:/")
    if files = invalid then return
    for each f in files
        if Left(f, 7) = "bopage_" then fs.Delete("tmp:/" + f)
    end for
end sub

sub onPages(event as object)
    res = event.getData()
    if not res.ok or res.json = invalid then
        m.status.text = res.error
        if m.status.text = "" then m.status.text = "Could not read this comic."
        return
    end if
    m.count = numOr(res.json.pageCount, 0)
    if m.count < 1 then
        m.status.text = "This comic has no readable pages."
        return
    end if
    m.index = Int(Val(regGet("cm_" + idStr(m.top.args.bookId), "0")))
    if m.index < 0 or m.index >= m.count then m.index = 0
    showPage(m.index)
end sub

function pagePath(i as integer) as string
    return "tmp:/bopage_" + idStr(m.top.args.bookId) + "_" + i.toStr() + ".img"
end function

sub showPage(i as integer)
    m.index = i
    m.wanted = i
    m.counter.text = (i + 1).toStr() + " / " + m.count.toStr()
    m.status.text = "Loading page..."
    fetch(i)
    regSet("cm_" + idStr(m.top.args.bookId), i.toStr())
end sub

sub fetch(i as integer)
    if i < 0 or i >= m.count then return
    task = CreateObject("roSGNode", "FileTask")
    task.request = {
        tag: "page",
        path: "/api/v1/cbz/files/" + idStr(m.fileId) + "/pages/" + i.toStr(),
        dest: pagePath(i),
        context: { index: i }
    }
    task.observeField("response", "onPageFile")
    m.tasks.Push(task)
    task.control = "run"
end sub

sub onPageFile(event as object)
    res = event.getData()
    i = res.context.index
    if i = m.wanted then
        if res.ok then
            m.page.uri = res.dest
            m.status.text = ""
            ' warm the next page and drop the one two behind us
            fetch(i + 1)
            fs = CreateObject("roFileSystem")
            if i - 2 >= 0 and fs.Exists(pagePath(i - 2)) then fs.Delete(pagePath(i - 2))
        else
            m.status.text = res.error
        end if
    end if
end sub

function onKeyEvent(key as string, press as boolean) as boolean
    if not press then return false
    if key = "back" then
        m.top.request = { action: "back" }
        return true
    else if key = "right" or key = "OK" or key = "fastforward" then
        if m.index < m.count - 1 then showPage(m.index + 1)
        return true
    else if key = "left" or key = "rewind" then
        if m.index > 0 then showPage(m.index - 1)
        return true
    end if
    return false
end function
