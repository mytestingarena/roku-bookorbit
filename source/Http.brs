' HTTP + auth plumbing used by the task threads. Needs Util.brs.
' Auth state lives in m.global: serverUrl, authMode ("password" | "apikey"),
' apiKey, accessToken, refreshToken, accessExp (epoch seconds).

function httpDo(method as string, url as string, headers as object, bodyStr as dynamic, destFile as dynamic, timeoutMs as integer) as object
    result = { status: 0, body: "", ok: false, error: "" }
    xfer = CreateObject("roUrlTransfer")
    port = CreateObject("roMessagePort")
    xfer.SetMessagePort(port)
    xfer.SetUrl(url)
    if LCase(Left(url, 5)) = "https" then
        xfer.SetCertificatesFile("common:/certs/ca-bundle.crt")
        xfer.InitClientCertificates()
    end if
    xfer.EnableEncodings(true)
    xfer.RetainBodyOnError(true)
    for each key in headers
        xfer.AddHeader(key, headers[key])
    end for

    started = false
    if destFile <> invalid then
        started = xfer.AsyncGetToFile(destFile)
    else if UCase(method) = "GET" then
        started = xfer.AsyncGetToString()
    else
        xfer.SetRequest(UCase(method))
        if bodyStr = invalid then bodyStr = ""
        started = xfer.AsyncPostFromString(bodyStr)
    end if

    if not started then
        result.error = "Could not start the request"
        return result
    end if

    msg = wait(timeoutMs, port)
    if type(msg) = "roUrlEvent" then
        result.status = msg.GetResponseCode()
        if destFile = invalid then result.body = msg.GetString()
        result.ok = (result.status >= 200 and result.status < 300)
        if result.status < 0 then result.error = msg.GetFailureReason()
    else
        xfer.AsyncCancel()
        result.error = "The server did not answer in time"
    end if
    return result
end function

function jsonHeaders(withAuth as boolean) as object
    h = { "Accept": "application/json", "Content-Type": "application/json" }
    if withAuth then
        auth = authHeaderValue()
        if auth <> "" then h["Authorization"] = auth
    end if
    return h
end function

' "Bearer <token>" for the current sign-in, or "" when signed out.
function authHeaderValue() as string
    g = m.global
    if g.authMode = "apikey" then
        if g.apiKey <> "" then return "Bearer " + g.apiKey
        return ""
    end if
    if g.accessToken <> "" then return "Bearer " + g.accessToken
    return ""
end function

' Saves a login/refresh response (accessToken, refreshToken, expiry fields).
sub storeCredentials(j as object)
    g = m.global
    if j.accessToken <> invalid then
        g.accessToken = j.accessToken
        regSet("accessToken", j.accessToken)
    end if
    if j.refreshToken <> invalid then
        g.refreshToken = j.refreshToken
        regSet("refreshToken", j.refreshToken)
    end if
    expiresAt = nowSeconds() + 840
    if j.accessTokenExpiresAt <> invalid then
        parsed = isoToSeconds(j.accessTokenExpiresAt)
        if parsed > 0 then expiresAt = parsed
    end if
    g.accessExp = expiresAt
    regSet("accessExp", expiresAt.ToStr())
end sub

' Exchanges the refresh token for a new access token. One task at a time.
function refreshTokens(force = false as boolean) as boolean
    g = m.global
    if g.authMode <> "password" then return false
    if g.refreshToken = "" then return false

    waited = 0
    while g.refreshing and waited < 20
        sleep(250)
        waited = waited + 1
    end while
    if waited > 0 then
        ' somebody else refreshed while we waited
        if g.accessToken <> "" and g.accessExp - nowSeconds() > 600 then return true
    end if

    g.refreshing = true
    ok = false
    usedToken = g.refreshToken
    body = FormatJson({ "refreshToken": g.refreshToken })
    r = httpDo("POST", g.serverUrl + "/api/v1/auth/refresh", jsonHeaders(false), body, invalid, 15000)
    if r.ok then
        j = ParseJson(r.body)
        if j <> invalid then
            storeCredentials(j)
            ok = true
        end if
    else if (r.status = 401 or r.status = 403) and g.refreshToken <> usedToken and g.refreshToken <> "" then
        ' Another task refreshed (and rotated the token) while this one was in flight: not an expiry.
        ok = true
    else if r.status = 401 or r.status = 403 then
        ' The sign-in expired for good; make the user sign in again.
        g.accessToken = ""
        g.refreshToken = ""
        regDel("refreshToken")
        regDel("accessToken")
    end if
    g.refreshing = false
    return ok
end function

' Makes sure a usable access token exists before a request goes out.
function ensureAuth(minTtl = 60 as integer) as boolean
    g = m.global
    if g.serverUrl = "" then return false
    if g.authMode = "apikey" then return g.apiKey <> ""
    if g.accessToken <> "" and g.accessExp - nowSeconds() > minTtl then return true
    return refreshTokens(true)
end function
