' Shared helpers. Included by every component that needs them.

' ---------- registry (the only place settings and tokens live) ----------
function regGet(key as string, defaultValue = "" as string) as string
    section = CreateObject("roRegistrySection", "BookOrbit")
    if section.Exists(key) then return section.Read(key)
    return defaultValue
end function

sub regSet(key as string, value as string)
    section = CreateObject("roRegistrySection", "BookOrbit")
    section.Write(key, value)
    section.Flush()
end sub

sub regDel(key as string)
    section = CreateObject("roRegistrySection", "BookOrbit")
    section.Delete(key)
    section.Flush()
end sub

' Forgets the saved sign-in (tokens only; server address and username stay).
sub clearSession()
    g = m.global
    g.accessToken = ""
    g.refreshToken = ""
    g.accessExp = 0
    regDel("accessToken")
    regDel("refreshToken")
    regDel("accessExp")
end sub

' ---------- type helpers ----------
function isNum(v as dynamic) as boolean
    if v = invalid then return false
    if GetInterface(v, "ifInt") <> invalid then return true
    if GetInterface(v, "ifFloat") <> invalid then return true
    if GetInterface(v, "ifDouble") <> invalid then return true
    if GetInterface(v, "ifLongInt") <> invalid then return true
    return false
end function

function isStr(v as dynamic) as boolean
    if v = invalid then return false
    return GetInterface(v, "ifString") <> invalid
end function

function numOr(v as dynamic, fallback as float) as float
    if isNum(v) then return v
    return fallback
end function

function strOr(v as dynamic, fallback as string) as string
    if isStr(v) then return v
    return fallback
end function

function idStr(v as dynamic) as string
    if isNum(v) then return v.ToStr()
    if isStr(v) then return v
    return ""
end function

function joinStrings(list as dynamic, sep as string) as string
    result = ""
    if list = invalid then return result
    for each item in list
        if isStr(item) then
            if result <> "" then result = result + sep
            result = result + item
        end if
    end for
    return result
end function

' ---------- urls ----------
' Built-in server address for the river TV (socat relay to the Book Orbit server).
function defaultServerUrl() as string
    return "http://192.168.4.10:3000"
end function

function normalizeServerUrl(raw as string) as string
    s = raw.Trim()
    if s = "" then return ""
    lower = LCase(s)
    if Left(lower, 7) <> "http://" and Left(lower, 8) <> "https://" then s = "http://" + s
    while Right(s, 1) = "/"
        s = Left(s, Len(s) - 1)
    end while
    if Right(LCase(s), 7) = "/api/v1" then s = Left(s, Len(s) - 7)
    return s
end function

function urlEnc(s as string) as string
    ' Pure BrightScript (RFC 3986): roUrlTransfer cannot be created on the
    ' render thread, where screens build request paths.
    bytes = CreateObject("roByteArray")
    bytes.FromAsciiString(s)
    hex = "0123456789ABCDEF"
    out = ""
    for each b in bytes
        if (b >= 48 and b <= 57) or (b >= 65 and b <= 90) or (b >= 97 and b <= 122) or b = 45 or b = 46 or b = 95 or b = 126 then
            out = out + Chr(b)
        else
            out = out + "%" + Mid(hex, (b >> 4) + 1, 1) + Mid(hex, (b and 15) + 1, 1)
        end if
    end for
    return out
end function

' Encodes each segment of a zip path ("OEBPS/ch 1.xhtml") but keeps the slashes.
function urlEncPath(path as string) as string
    parts = path.Split("/")
    out = ""
    for i = 0 to parts.Count() - 1
        if i > 0 then out = out + "/"
        out = out + urlEnc(parts[i])
    end for
    return out
end function

' ---------- time ----------
function nowSeconds() as integer
    dt = CreateObject("roDateTime")
    return dt.AsSeconds()
end function

function isoToSeconds(iso as dynamic) as integer
    if not isStr(iso) then return 0
    s = iso
    dot = Instr(1, s, ".")
    if dot > 0 then
        zPos = Instr(dot, s, "Z")
        if zPos > 0 then
            s = Left(s, dot - 1) + "Z"
        else
            s = Left(s, dot - 1)
        end if
    end if
    dt = CreateObject("roDateTime")
    dt.FromISO8601String(s)
    return dt.AsSeconds()
end function

function fmtTime(totalSec as dynamic) as string
    t = 0
    if isNum(totalSec) then t = Int(totalSec)
    if t < 0 then t = 0
    hours = t \ 3600
    mins = (t mod 3600) \ 60
    secs = t mod 60
    secText = Right("0" + secs.ToStr(), 2)
    if hours > 0 then
        return hours.ToStr() + ":" + Right("0" + mins.ToStr(), 2) + ":" + secText
    end if
    return mins.ToStr() + ":" + secText
end function

' ---------- books ----------
function audioFormats() as object
    return ["m4b", "m4a", "mp3", "ogg", "opus", "flac"]
end function

function comicFormats() as object
    return ["cbz", "cbr", "cb7", "cbx"]
end function

function ebookFormats() as object
    return ["epub", "pdf", "mobi", "azw3", "azw", "fb2", "kepub", "djvu"]
end function

function arrayHas(list as object, value as string) as boolean
    for each item in list
        if LCase(item) = LCase(value) then return true
    end for
    return false
end function

' Returns "audio", "epub", "comic", "pdf" or "other" for a list of file refs.
function bookKind(files as dynamic) as string
    if files = invalid then return "other"
    hasEpub = false
    hasComic = false
    hasPdf = false
    for each f in files
        fmt = LCase(strOr(f.format, ""))
        if arrayHas(audioFormats(), fmt) then return "audio"
        if fmt = "epub" then hasEpub = true
        if arrayHas(comicFormats(), fmt) then hasComic = true
        if fmt = "pdf" then hasPdf = true
    end for
    if hasEpub then return "epub"
    if hasComic then return "comic"
    if hasPdf then return "pdf"
    return "other"
end function

function firstFileOf(files as dynamic, wanted as object) as dynamic
    if files = invalid then return invalid
    for each f in files
        if arrayHas(wanted, LCase(strOr(f.format, ""))) then return f
    end for
    return invalid
end function

' Turns one server book card into the small record the UI keeps.
function bookFromCard(card as object) as object
    title = strOr(card.title, "Untitled")
    authors = joinStrings(card.authors, ", ")
    narrators = joinStrings(card.narrators, ", ")
    progress = 0
    if isNum(card.readingProgress) then progress = card.readingProgress
    series = strOr(card.seriesName, "")
    if series <> "" and card.seriesIndex <> invalid then
        series = series + " #" + idStr(card.seriesIndex)
    end if
    hasCover = false
    if card.hasCover <> invalid then hasCover = card.hasCover
    return {
        id: card.id,
        title: title,
        authors: authors,
        narrators: narrators,
        series: series,
        progress: progress,
        hasCover: hasCover,
        files: card.files,
        kind: bookKind(card.files)
    }
end function

function kindLabel(kind as string) as string
    if kind = "audio" then return "Audiobook"
    if kind = "epub" then return "Ebook"
    if kind = "comic" then return "Comic"
    if kind = "pdf" then return "PDF"
    return "Book"
end function
