' Screen stack + global sign-in state.

sub init()
    m.screens = m.top.findNode("screens")
    m.stack = []
    m.pending = []

    m.global.addFields({
        serverUrl: "",
        authMode: "password",
        apiKey: "",
        accessToken: "",
        refreshToken: "",
        accessExp: 0,
        refreshing: false,
        username: ""
    })
    loadSettings()
    cleanCoverCache()

    if isConfigured() then
        showScreen("LibraryScreen", {})
    else
        showScreen("SettingsScreen", { firstRun: true })
    end if
end sub

sub loadSettings()
    g = m.global
    g.serverUrl = regGet("serverUrl", "")
    g.authMode = regGet("authMode", "password")
    g.apiKey = regGet("apiKey", "")
    g.refreshToken = regGet("refreshToken", "")
    g.accessToken = regGet("accessToken", "")
    g.accessExp = Int(Val(regGet("accessExp", "0")))
    g.username = regGet("username", "")
end sub

function isConfigured() as boolean
    g = m.global
    if g.serverUrl = "" then return false
    if g.authMode = "apikey" then return g.apiKey <> ""
    return g.refreshToken <> ""
end function

' Old cover files from a previous run are not needed any more.
sub cleanCoverCache()
    fs = CreateObject("roFileSystem")
    if fs = invalid then return
    files = fs.GetDirectoryListing("tmp:/")
    if files = invalid then return
    for each f in files
        if Left(f, 8) = "bocover_" then fs.Delete("tmp:/" + f)
    end for
end sub

sub showScreen(name as string, args as object)
    if m.stack.Count() > 0 then
        m.stack.Peek().visible = false
    end if
    screen = CreateObject("roSGNode", name)
    screen.args = args
    screen.observeField("request", "onScreenRequest")
    m.screens.appendChild(screen)
    m.stack.Push(screen)
    screen.callFunc("activate")
end sub

sub popScreen()
    if m.stack.Count() = 0 then return
    top = m.stack.Pop()
    top.callFunc("deactivate")
    m.screens.removeChild(top)
    if m.stack.Count() > 0 then
        prev = m.stack.Peek()
        prev.visible = true
        prev.callFunc("activate")
    end if
end sub

sub onScreenRequest(event as object)
    req = event.getData()
    if req = invalid then return
    action = req.action

    if action = "back" then
        if m.stack.Count() > 1 then popScreen()
    else if action = "settings" then
        showScreen("SettingsScreen", { firstRun: false })
    else if action = "connected" then
        ' Settings finished with a working sign-in: start over at the library.
        while m.stack.Count() > 0
            popScreen()
        end while
        showScreen("LibraryScreen", {})
    else if action = "openBook" then
        showScreen("BookScreen", { book: req.book })
    else if action = "play" then
        showScreen("PlayerScreen", req.args)
    else if action = "readEpub" then
        showScreen("ReaderScreen", req.args)
    else if action = "readComic" then
        showScreen("ComicScreen", req.args)
    end if
end sub

' Lets a screen fire a request that must finish even if the screen closes
' (saving audiobook progress when leaving the player).
sub queueRequest(req as object)
    task = CreateObject("roSGNode", "ApiTask")
    task.request = req
    task.observeField("response", "onQueuedDone")
    m.pending.Push(task)
    task.control = "run"
end sub

sub onQueuedDone(event as object)
    node = event.getRoSGNode()
    for i = m.pending.Count() - 1 to 0 step -1
        if m.pending[i].isSameNode(node) then m.pending.Delete(i)
    end for
end sub
