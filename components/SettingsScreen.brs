' One-screen sign-in: Server address, Username, Password, Sign In.
' The password is typed on demand, kept in memory only for retries, and never
' stored; after a successful sign-in only the (revocable) tokens are kept.

sub init()
    m.list = m.top.findNode("list")
    m.status = m.top.findNode("status")
    m.title = m.top.findNode("title")
    m.rowKeys = []
    m.tasks = []
    m.busy = false
    m.password = ""
    m.dialog = invalid
    m.list.observeField("itemSelected", "onRowSelected")
end sub

sub activate()
    g = m.global
    if g.serverUrl = "" then g.serverUrl = defaultServerUrl()
    m.serverText = g.serverUrl
    m.userText = g.username
    if m.top.args <> invalid and m.top.args.firstRun = true then
        m.title.text = "Welcome to Book Orbit - sign in"
    else
        m.title.text = "Book Orbit - sign in"
    end if
    buildRows()
    m.list.setFocus(true)
end sub

sub deactivate()
end sub

sub buildRows()
    root = CreateObject("roSGNode", "ContentNode")
    m.rowKeys = []
    addRow(root, "server", "Server address:  " + valueOr(m.serverText, "(not set, e.g. http://192.168.4.10:3000)"))
    addRow(root, "username", "Username:  " + valueOr(m.userText, "(not set)"))
    pw = "(not entered)"
    if m.password <> "" then pw = String(Len(m.password), "*")
    addRow(root, "password", "Password:  " + pw)
    addRow(root, "signin", "Sign In")
    if m.global.refreshToken <> "" or m.global.accessToken <> "" then
        addRow(root, "signout", "Sign out (forget this Roku's saved sign-in)")
    end if
    focused = m.list.itemFocused
    m.list.content = root
    if focused <> invalid and focused > 0 and focused < m.rowKeys.Count() then m.list.jumpToItem = focused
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
    if m.busy then return
    key = m.rowKeys[idx]
    if key = "server" then
        askText("Server address", "Example: http://192.168.4.10:3000", m.serverText, false, "server")
    else if key = "username" then
        askText("Username", "Your Book Orbit username (capital letters matter)", m.userText, false, "username")
    else if key = "password" then
        askText("Password", "Sent to your server, never saved on the Roku", m.password, true, "password")
    else if key = "signin" then
        signIn()
    else if key = "signout" then
        clearSession()
        m.password = ""
        m.top.request = { action: "signedOut" }
    end if
end sub

sub askText(title as string, message as string, initial as string, secure as boolean, tag as string)
    dlg = CreateObject("roSGNode", "KeyboardDialog")
    dlg.title = title
    dlg.message = [message]
    dlg.text = initial
    dlg.buttons = ["OK", "Cancel"]
    if secure then
        ' KeyboardDialog keeps its TextEditBox inside the keyboard node.
        if dlg.keyboard <> invalid and dlg.keyboard.textEditBox <> invalid then dlg.keyboard.textEditBox.secureMode = true
    end if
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

    if tag = "server" then
        m.serverText = normalizeServerUrl(text)
    else if tag = "username" then
        m.userText = text.Trim()
    else if tag = "password" then
        m.password = text
    end if
    setStatus("")
    buildRows()
    ' after typing the password, move straight to the Sign In button
    if tag = "password" and m.password <> "" then m.list.jumpToItem = 3
end sub

sub signIn()
    if m.serverText = "" then
        setStatus("Enter the server address.")
        return
    end if
    if m.userText = "" then
        setStatus("Enter your username.")
        return
    end if
    if m.password = "" then
        setStatus("Enter your password.")
        return
    end if
    g = m.global
    g.serverUrl = m.serverText
    g.username = m.userText
    g.authMode = "password"
    regSet("serverUrl", g.serverUrl)
    regSet("username", g.username)
    regSet("authMode", "password")
    m.busy = true
    setStatus("Signing in...")
    task = CreateObject("roSGNode", "ApiTask")
    task.request = { tag: "login", kind: "login", username: m.userText, password: m.password }
    task.observeField("response", "onLoginDone")
    m.tasks.Push(task)
    task.control = "run"
end sub

sub onLoginDone(event as object)
    m.busy = false
    m.tasks = []
    res = event.getData()
    if res.ok and m.global.accessToken <> "" and m.global.refreshToken <> "" then
        m.password = ""
        setStatus("Signed in. Opening your library...")
        m.top.request = { action: "connected" }
    else
        err = res.error
        if res.ok then err = "Signed in, but the server did not return a session for this Roku."
        if err = "" then err = "Sign-in failed."
        setStatus(err + "  Fix the details above and choose Sign In again.")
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
