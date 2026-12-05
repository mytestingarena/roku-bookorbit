' Plain-text EPUB reader. Roku can't render HTML, so each chapter is fetched,
' reduced to text, and cut into pages. Images, tables and layout are lost.
' The place is remembered on this Roku only; it is not synced to the server
' (so it can't disturb the position the web reader or Kobo uses).

sub init()
    m.header = m.top.findNode("header")
    m.text = m.top.findNode("text")
    m.tasks = []
    m.spine = []
    m.section = 0
    m.pages = []
    m.pageIndex = 0
    m.loaded = false
    m.loadingSection = -1
    m.pageChars = 950
    m.gotoLast = false
end sub

sub activate()
    if m.loaded then
        m.top.setFocus(true)
        return
    end if
    m.loaded = true
    m.top.setFocus(true)
    a = m.top.args
    m.bookId = a.bookId
    m.fileId = a.fileId
    m.header.text = a.title
    m.text.text = "Loading..."
    task = CreateObject("roSGNode", "ApiTask")
    task.request = {
        tag: "info",
        method: "GET",
        path: "/api/v1/epub/" + idStr(m.bookId) + "/info?fileId=" + idStr(m.fileId)
    }
    task.observeField("response", "onInfo")
    m.tasks.Push(task)
    task.control = "run"
end sub

sub deactivate()
end sub

sub onInfo(event as object)
    res = event.getData()
    if not res.ok or res.json = invalid or res.json.spine = invalid then
        m.text.text = res.error
        if res.error = "" then m.text.text = "Could not open this book."
        return
    end if
    m.spine = []
    for each item in res.json.spine
        if item.linear <> false then m.spine.Push(item.href)
    end for
    if m.spine.Count() = 0 then
        m.text.text = "This book has no readable chapters."
        return
    end if
    saved = regGet("ep_" + idStr(m.bookId), "0,0")
    parts = saved.Split(",")
    sec = 0
    pg = 0
    if parts.Count() = 2 then
        sec = Int(Val(parts[0]))
        pg = Int(Val(parts[1]))
    end if
    if sec < 0 or sec >= m.spine.Count() then
        sec = 0
        pg = 0
    end if
    m.startPage = pg
    loadSection(sec)
end sub

sub loadSection(idx as integer)
    m.loadingSection = idx
    m.text.text = "Loading chapter " + (idx + 1).toStr() + "..."
    task = CreateObject("roSGNode", "ApiTask")
    task.request = {
        tag: "section",
        method: "GET",
        raw: true,
        path: "/api/v1/epub/" + idStr(m.bookId) + "/file/" + urlEncPath(m.spine[idx]) + "?fileId=" + idStr(m.fileId),
        context: { index: idx }
    }
    task.observeField("response", "onSection")
    m.tasks.Push(task)
    task.control = "run"
end sub

sub onSection(event as object)
    res = event.getData()
    idx = res.context.index
    if idx <> m.loadingSection then return
    if not res.ok then
        m.text.text = res.error
        return
    end if
    m.section = idx
    paragraphs = htmlToParagraphs(res.text)
    m.pages = paginate(paragraphs)
    if m.pages.Count() = 0 then m.pages = ["(empty chapter)"]
    if m.gotoLast then
        m.pageIndex = m.pages.Count() - 1
        m.gotoLast = false
    else
        m.pageIndex = m.startPage
        m.startPage = 0
    end if
    if m.pageIndex >= m.pages.Count() then m.pageIndex = m.pages.Count() - 1
    if m.pageIndex < 0 then m.pageIndex = 0
    showPage()
end sub

sub showPage()
    m.text.text = m.pages[m.pageIndex]
    m.header.text = m.top.args.title + "   -   chapter " + (m.section + 1).toStr() + " of " + m.spine.Count().toStr() + "   -   page " + (m.pageIndex + 1).toStr() + " of " + m.pages.Count().toStr()
    regSet("ep_" + idStr(m.bookId), m.section.toStr() + "," + m.pageIndex.toStr())
end sub

sub nextPage()
    if m.pageIndex < m.pages.Count() - 1 then
        m.pageIndex = m.pageIndex + 1
        showPage()
    else if m.section < m.spine.Count() - 1 then
        m.startPage = 0
        loadSection(m.section + 1)
    end if
end sub

sub prevPage()
    if m.pageIndex > 0 then
        m.pageIndex = m.pageIndex - 1
        showPage()
    else if m.section > 0 then
        m.gotoLast = true
        loadSection(m.section - 1)
    end if
end sub

' ---------- html -> text ----------
function htmlToParagraphs(html as string) as object
    s = html
    s = regexReplace(s, "<head[\s\S]*?</head>", "")
    s = regexReplace(s, "<script[\s\S]*?</script>", "")
    s = regexReplace(s, "<style[\s\S]*?</style>", "")
    s = regexReplace(s, "<br\s*/?>", Chr(10))
    s = regexReplace(s, "</(p|div|h[1-6]|li|tr|blockquote|section)>", Chr(10) + Chr(10))
    s = regexReplace(s, "<[^>]*>", "")
    s = decodeEntities(s)
    out = []
    for each para in s.Split(Chr(10))
        t = regexReplace(para, "\s+", " ").Trim()
        if t <> "" then out.Push(t)
    end for
    return out
end function

function regexReplace(s as string, pattern as string, replacement as string) as string
    r = CreateObject("roRegex", pattern, "i")
    return r.ReplaceAll(s, replacement)
end function

function decodeEntities(s as string) as string
    s = s.Replace("&nbsp;", " ")
    s = s.Replace("&lt;", "<")
    s = s.Replace("&gt;", ">")
    s = s.Replace("&quot;", Chr(34))
    s = s.Replace("&apos;", "'")
    s = s.Replace("&#8217;", "'")
    s = s.Replace("&#8216;", "'")
    s = s.Replace("&#8220;", Chr(34))
    s = s.Replace("&#8221;", Chr(34))
    s = s.Replace("&#8212;", "-")
    s = s.Replace("&#8211;", "-")
    s = s.Replace("&hellip;", "...")
    s = s.Replace("&mdash;", "-")
    s = s.Replace("&ndash;", "-")
    s = s.Replace("&amp;", "&")
    ' leftover numeric entities
    s = regexReplace(s, "&#[0-9]+;", "")
    s = regexReplace(s, "&#x[0-9a-f]+;", "")
    return s
end function

function paginate(paragraphs as object) as object
    pages = []
    current = ""
    for each para in paragraphs
        while Len(para) > m.pageChars
            cut = m.pageChars
            while cut > 1 and Mid(para, cut, 1) <> " "
                cut = cut - 1
            end while
            if cut <= 1 then cut = m.pageChars
            piece = Left(para, cut)
            para = Mid(para, cut + 1).Trim()
            current = addToPage(pages, current, piece)
        end while
        if para <> "" then current = addToPage(pages, current, para)
    end for
    if current <> "" then pages.Push(current)
    return pages
end function

function addToPage(pages as object, current as string, piece as string) as string
    if current = "" then return piece
    if Len(current) + Len(piece) + 90 > m.pageChars then
        pages.Push(current)
        return piece
    end if
    return current + Chr(10) + Chr(10) + piece
end function

function onKeyEvent(key as string, press as boolean) as boolean
    if not press then return false
    if key = "back" then
        m.top.request = { action: "back" }
        return true
    else if key = "right" or key = "OK" or key = "fastforward" then
        nextPage()
        return true
    else if key = "left" or key = "rewind" then
        prevPage()
        return true
    else if key = "down" then
        if m.section < m.spine.Count() - 1 then
            m.startPage = 0
            loadSection(m.section + 1)
        end if
        return true
    else if key = "up" then
        if m.section > 0 then
            m.startPage = 0
            loadSection(m.section - 1)
        end if
        return true
    end if
    return false
end function
