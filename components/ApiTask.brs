' One JSON request per task. request = { tag, method, path, body, kind }
' kind "login" signs in with { username, password } and stores the tokens.
' Anything else is a normal authenticated call.

sub init()
    m.top.functionName = "execute"
end sub

sub execute()
    req = m.top.request
    if req = invalid then return
    if req.kind = "login" then
        m.top.response = doLogin(req)
    else
        m.top.response = doCall(req)
    end if
end sub

function blankResponse(req as object) as object
    return { tag: req.tag, ok: false, status: 0, json: invalid, text: "", error: "", needsSignIn: false, context: req.context }
end function

function doLogin(req as object) as object
    res = blankResponse(req)
    g = m.global
    if g.serverUrl = "" then
        res.error = "No server address set"
        return res
    end if
    payload = {
        "username": req.username,
        "password": req.password,
        "clientKind": "native",
        "deviceLabel": "Roku"
    }
    r = httpDo("POST", g.serverUrl + "/api/v1/auth/login", jsonHeaders(false), FormatJson(payload), invalid, 20000)
    res.status = r.status
    if r.ok then
        j = ParseJson(r.body)
        if j <> invalid and j.accessToken <> invalid then
            storeCredentials(j)
            res.ok = true
            res.json = j
            return res
        end if
        res.error = "The server answered, but not like a Book Orbit server"
        return res
    end if
    serverMsg = serverErrorText(r.body)
    if serverMsg <> "" then
        res.error = serverMsg + " (HTTP " + r.status.ToStr() + ")"
    else if r.status = 401 then
        res.error = "Wrong username or password (or the account is locked for a few minutes)"
    else if r.status = 429 then
        res.error = "Too many sign-in attempts. Wait a minute and try again"
    else if r.status = 0 or r.status < 0 then
        res.error = "Can't reach the server: " + r.error
    else
        res.error = "Sign-in failed (HTTP " + r.status.ToStr() + ")"
    end if
    return res
end function

' Pulls a human message out of a JSON error body, or "" when there is none.
function serverErrorText(body as dynamic) as string
    if not isStr(body) or Len(body) = 0 then return ""
    j = ParseJson(body)
    if j = invalid or GetInterface(j, "ifAssociativeArray") = invalid then return ""
    if isStr(j.message) and j.message <> "" then return j.message
    if isStr(j.error) and j.error <> "" then return j.error
    if j.error <> invalid and GetInterface(j.error, "ifAssociativeArray") <> invalid then
        if isStr(j.error.message) then return j.error.message
    end if
    return ""
end function

function doCall(req as object) as object
    res = blankResponse(req)
    g = m.global
    if g.serverUrl = "" then
        res.error = "No server address set"
        res.needsSignIn = true
        return res
    end if
    minTtl = 60
    if req.minTtl <> invalid then minTtl = req.minTtl
    if not ensureAuth(minTtl) then
        res.error = "Sign in to Book Orbit first"
        res.needsSignIn = true
        return res
    end if

    method = "GET"
    if req.method <> invalid then method = req.method
    url = g.serverUrl + req.path
    bodyStr = invalid
    if req.body <> invalid then bodyStr = FormatJson(req.body)

    r = httpDo(method, url, jsonHeaders(true), bodyStr, invalid, 30000)
    if r.status = 401 and g.authMode = "password" then
        if refreshTokens() then
            r = httpDo(method, url, jsonHeaders(true), bodyStr, invalid, 30000)
        end if
    end if

    res.status = r.status
    print "BookOrbit api: " + method + " " + req.path + " -> " + r.status.ToStr()
    if r.ok then
        res.ok = true
        if req.raw = true then
            res.text = r.body
        else if Len(r.body) > 0 then
            res.json = ParseJson(r.body)
        end if
        return res
    end if
    if r.status = 401 then
        res.needsSignIn = true
        res.error = "Sign-in expired. Sign in again in Settings"
    else if r.status = 403 then
        res.error = "This account or key isn't allowed to do that (HTTP 403)"
    else if r.status = 404 then
        res.error = "Not found (HTTP 404)"
    else if r.status <= 0 then
        res.error = "Can't reach the server: " + r.error
    else
        res.error = "Server error (HTTP " + r.status.ToStr() + ")"
    end if
    return res
end function
