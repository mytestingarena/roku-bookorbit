' Downloads one authenticated file to tmp:/. request = { path, dest, tag }

sub init()
    m.top.functionName = "execute"
end sub

sub execute()
    req = m.top.request
    res = { tag: req.tag, ok: false, status: 0, dest: req.dest, error: "", context: req.context }
    g = m.global
    if g.serverUrl = "" or not ensureAuth() then
        res.error = "Sign in to Book Orbit first"
        m.top.response = res
        return
    end if
    fs = CreateObject("roFileSystem")
    if isStr(req.clearPrefix) and req.clearPrefix <> "" then
        files = fs.GetDirectoryListing("tmp:/")
        if files <> invalid then
            for each f in files
                if Left(f, Len(req.clearPrefix)) = req.clearPrefix and "tmp:/" + f <> req.dest then fs.Delete("tmp:/" + f)
            end for
        end if
    end if
    if isStr(req.prune) and req.prune <> "" and req.prune <> req.dest then
        if fs.Exists(req.prune) then fs.Delete(req.prune)
    end if
    if fs.Exists(req.dest) then
        res.ok = true
        m.top.response = res
        return
    end if
    headers = { "Authorization": authHeaderValue(), "Accept": "*/*" }
    r = httpDo("GET", g.serverUrl + req.path, headers, invalid, req.dest, 30000)
    if r.status = 401 and refreshTokens() then
        headers["Authorization"] = authHeaderValue()
        r = httpDo("GET", g.serverUrl + req.path, headers, invalid, req.dest, 30000)
    end if
    res.status = r.status
    res.ok = r.ok
    if not r.ok then
        if fs.Exists(req.dest) then fs.Delete(req.dest)
        res.error = "Could not download (HTTP " + r.status.ToStr() + ")"
    end if
    m.top.response = res
end sub
