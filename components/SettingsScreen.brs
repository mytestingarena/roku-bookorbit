' Server address + sign-in. The password is typed on demand and never stored;
' after a password sign-in only the (revocable) refresh token is kept.

sub init()
    m.list = m.top.findNode("list")
    m.status = m.top.findNode("status")
    m.title = m.top.findNode("title")
    m.rowKeys = []
    m.tasks = []
    m.busy = false
    m.list.observeField("itemSelected", "onRowSelected")
end sub

sub activate()
    if m.top.args <> invalid and m.top.args.firstRun = true then
        m.title.text = "Welcome to Book Orbit - connect to your server"
    end if
    buildRows()
    m.list.setFocus(true)
end sub

sub deactivate()
end sub

function maskKey(k as string) as string
    if k = "" then return "(not set)"
    if Len(k) <= 8 then return "********"
    return Left(k, 4) + "..." + Right(k, 4)
end function

sub buildRows()
    g = m.global
    root = CreateObject("roSGNode", "ContentNode")
    m.rowKeys = []
    addRow(root, "server", "Server address:  " + valueOr(g.serverUrl, "(not set, e.g. http://192.168.1.50:3000)"))
    if g.authMode = "apikey" then
        addRow(root, "mode", "Sign-in method:  API key")
        addRow(root, "apikey", "API key:  " + maskKey(g.apiKey))
    else
        addRow(root, "mode", "Sign-in method:  Username and password")
        addRow(root, "username", "Username:  " + valueOr(g.username, "(not set)"))
        addRow(root, "password", "Sign in with password...")
    end if
    addRow(root, "test", "Test connection")
    addRow(root, "signout", "Sign out and forget this Roku's sign-in")
    addRow(root, "done", "Done")
    m.list.content = root
end sub

function valueOr(v as string, fallback as string) as string
    if v = "" then return fallback
    return v
end function

sub addRow(root as object, key as string, label as string)
    item = root.CreateChild("ContentNode")
    item.title = label
    m.rowKeys.Push(key)
end sub

sub setStatus(text as string)
    m.status.text = text
end sub

sub onRowSelected(event as object)
    idx = event.getData()
    if idx < 0 or idx >= m.rowKeys.Count() then return
    key = m.rowKeys[idx]
    g = m.global
    if m.busy then return

    if key = "server" then
        askText("Server address", "Example: http://192.168.1.50:3000", g.serverUrl, false, "server")
    else if key = "mode" then
        if g.authMode = "apikey" then g.authMode = "password" else g.authMode = "apikey"
        regSet("authMode", g.authMode)
        buildRows()
    else if key = "username" then
        askText("Username", "Your Book Orbit username", g.username, false, "username")
    else if key = "password" then
        if g.username = "" then
            setStatus("Enter your username first.")
        else if g.serverUrl = "" then
            setStatus("Enter the server address first.")
        else
            askText("Password", "Typed here, sent to your server, never saved", "", true, "password")
        end if
    else if key = "apikey" then
        askText("API key", "Starts with bok_", g.apiKey, false, "apikey")
    else if key = "test" then
        testConnection()
    else if key = "signout" then
        signOut()
    else if key = "done" then
        finish()
    end if
end sub

sub askText(title as string, message as string, initial as string, secure as boolean, tag as string)
    dlg = CreateObject("roSGNode", "KeyboardDialog")
    dlg.title = title
    dlg.message = [message]
    dlg.text = initial
    dlg.buttons = ["OK", "Cancel"]
    editBox = dlg.textEditBox
    if editBox <> invalid and secure then editBox.secureMode = true
    dlg.observeFieldScoped("buttonSelected", "onDialogButton")
    m.dialog = dlg
    m.dialogTag = tag
    m.top.getScene().dialog = dlg
end sub

sub onDialogButton(event as object)
    idx = event.getData()
    text = m.dialog.text
    tag = m.dialogTag
    m.dialog.close = true
    m.dialog = invalid
    m.list.setFocus(true)
    if idx <> 0 then return

    g = m.global
    if tag = "server" then
        g.serverUrl = normalizeServerUrl(text)
        regSet("serverUrl", g.serverUrl)
        buildRows()
    else if tag = "username" then
        g.username = text.Trim()
        regSet("username", g.username)
        buildRows()
    else if tag = "apikey" then
        g.apiKey = text.Trim()
        regSet("apiKey", g.apiKey)
        buildRows()
    else if tag = "password" then
        signInWithPassword(text)
    end if
end sub

sub signInWithPassword(password as string)
    if password = "" then
        setStatus("No password entered.")
        return
    end if
    m.busy = true
    setStatus("Signing in...")
    runTask({ tag: "login", kind: "login", username: m.global.username, password: password }, "onLoginDone")
end sub

sub testConnection()
    g = m.global
    if g.serverUrl = "" then
        setStatus("Enter the server address first.")
        return
    end if
    if g.authMode = "apikey" and g.apiKey = "" then
        setStatus("Enter your API key first.")
        return
    end if
    if g.authMode = "password" and g.refreshToken = "" then
        setStatus("Not signed in yet. Choose 'Sign in with password...'.")
        return
    end if
    m.busy = true
    setStatus("Checking...")
    runTask({ tag: "me", method: "GET", path: "/api/v1/auth/me" }, "onMeDone")
end sub

sub runTask(req as object, callback as string)
    task = CreateObject("roSGNode", "ApiTask")
    task.request = req
    task.observeField("response", callback)
    m.tasks.Push(task)
    task.control = "run"
end sub

sub onLoginDone(event as object)
    m.busy = false
    res = event.getData()
    if res.ok then
        name = ""
        if res.json.user <> invalid and res.json.user.name <> invalid then name = res.json.user.name
        setStatus("Signed in" + iff(name <> "", " as " + name, "") + ". Choose Done to open your library.")
        buildRows()
    else
        setStatus(res.error)
    end if
end sub

sub onMeDone(event as object)
    m.busy = false
    res = event.getData()
    if res.ok then
        who = ""
        if res.json <> invalid and res.json.username <> invalid then who = res.json.username
        setStatus("Connected" + iff(who <> "", " as " + who, "") + ". Choose Done to open your library.")
    else
        setStatus(res.error)
    end if
end sub

function iff(cond as boolean, a as string, b as string) as string
    if cond then return a
    return b
end function

sub signOut()
    g = m.global
    g.accessToken = ""
    g.refreshToken = ""
    g.accessExp = 0
    g.apiKey = ""
    regDel("accessToken")
    regDel("refreshToken")
    regDel("accessExp")
    regDel("apiKey")
    setStatus("Signed out. Nothing is stored on this Roku any more.")
    buildRows()
end sub

sub finish()
    g = m.global
    configured = false
    if g.serverUrl <> "" then
        if g.authMode = "apikey" and g.apiKey <> "" then configured = true
        if g.authMode = "password" and g.refreshToken <> "" then configured = true
    end if
    if configured then
        m.top.request = { action: "connected" }
    else if m.top.args <> invalid and m.top.args.firstRun = true then
        setStatus("Finish the connection first: server address, then sign in.")
    else
        m.top.request = { action: "back" }
    end if
end sub

function onKeyEvent(key as string, press as boolean) as boolean
    if not press then return false
    if key = "back" then
        if m.top.args <> invalid and m.top.args.firstRun = true then
            return false
        end if
        m.top.request = { action: "back" }
        return true
    end if
    return false
end function
