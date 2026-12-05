' Downloads cover thumbnails (they need the Authorization header, which a
' Poster can't send) into tmp:/ and points each grid item at the local file.

sub init()
    m.top.functionName = "execute"
end sub

sub execute()
    items = m.top.items
    if items = invalid then return
    g = m.global
    if g.serverUrl = "" then return
    if not ensureAuth() then return

    fs = CreateObject("roFileSystem")
    count = items.getChildCount()
    first = m.top.fromIndex
    last = m.top.toIndex
    if last <= 0 or last > count then last = count

    for i = first to last - 1
        child = items.getChild(i)
        if child = invalid then exit for
        data = child.bookData
        if data <> invalid and data.hasCover = true then
            path = "tmp:/bocover_" + idStr(data.id) + ".jpg"
            if not fs.Exists(path) then
                headers = { "Authorization": authHeaderValue(), "Accept": "image/*" }
                url = g.serverUrl + "/api/v1/books/" + idStr(data.id) + "/thumbnail"
                r = httpDo("GET", url, headers, invalid, path, 20000)
                if not r.ok then
                    if fs.Exists(path) then fs.Delete(path)
                    path = ""
                end if
            end if
            if path <> "" then
                child.HDPosterUrl = path
                child.SDPosterUrl = path
            end if
        end if
    end for
end sub
