package RecycleBinManager

import win "core:sys/windows"
import "core:slice"
import "base:runtime"
import "core:fmt"

WM_APP_SHUPDATEIMAGE    :: (win.WM_APP + 100)

ID_BUTTON_OPEN_BIN      :: 100
ID_BUTTON_EMPTY_BIN     :: 200
ID_CHECKBOX_SHOW_DIALOG :: 300

// Shell32 constants, do not change
ICON_SMALL        :: 0
ICON_BIG          :: 1
ICON_SMALL2       :: 2
ID_ICON_FULL_BIN  :: 32 
ID_ICON_EMPTY_BIN :: 31 
// End shell32 constants

registerForShellNotifs :: proc(hwnd: win.HWND) -> (registrationId: u32)
{
    // Even though we can retrieve a PIDL for the recycle bin, it does not generate 
    // filesystem  events (create, delete, update, etc.) when files are "moved" there 
    // or deleted. There does appear to be a reliable way to track state changes of 
    // the recycle bin, and that is via the UPDATEIMAGE notification, which fires 
    // because the shell needs to update the recycle bin icon when it is 
    // emptied or becomes full. We do not need to track a specific PIDL since this 
    // is a global notification.
    entries: [1]SHChangeNotifyEntry = {{ nil, win.FALSE }}
    sources: i32 = 
        win.SHCNRF_ShellLevel | win.SHCNRF_InterruptLevel | win.SHCNRF_NewDelivery
    events: i32 = win.SHCNE_UPDATEIMAGE
    registrationId = SHChangeNotifyRegister(hwnd, sources, events,
        WM_APP_SHUPDATEIMAGE, 1, entries)
    if (registrationId == 0)
    {
        fmt.println("Registration for shell event notifications failed!")
    }
    return
}

isBinFull :: proc() -> bool
{
    info: SHQUERYRBINFO = { 
        cbSize = size_of(SHQUERYRBINFO)
    }
    result := SHQueryRecycleBinW("", &info)
    if (result != win.S_OK)
    {
        fmt.printfln("Querying the recycle bin failed with HRESULT %d",
            win.GetLastError())
        return false
    }
    return info.i64NumItems != 0
}

updateGui :: proc(hwnd: win.HWND)
{
    binFull := isBinFull()

    // Set the icon. We need to add one to the icon ID to get the correct 
    // icon from Shell32. I am unsure why this is the case.
    icon := ((binFull) ? ID_ICON_FULL_BIN : ID_ICON_EMPTY_BIN) + 1
    hicon := win.LoadIconW(
        win.HINSTANCE(win.LoadLibraryW("shell32.dll")), 
        cstring16(win.MAKEINTRESOURCEW(icon)))
    win.SendMessageW(hwnd, win.WM_SETICON, ICON_SMALL, 
        win.LPARAM(uintptr(hicon)))
    win.SendMessageW(hwnd, win.WM_SETICON, ICON_BIG, 
        win.LPARAM(uintptr(hicon)))

    // Enable or disable the empty button
    win.EnableWindow(win.GetDlgItem(hwnd, ID_BUTTON_EMPTY_BIN),
        binFull ? win.TRUE : win.FALSE)
    win.SetFocus(win.GetDlgItem(hwnd, ID_BUTTON_OPEN_BIN))
}

getCheckboxState :: proc(hwnd: win.HWND, id: i32) -> bool
{
    isChecked := win.IsDlgButtonChecked(hwnd, id)
    return isChecked == win.BST_CHECKED
}

dlgproc :: proc "system" (hwnd: win.HWND, msg: win.UINT, wparam: 
    win.WPARAM, lparam: win.LPARAM) -> win.INT_PTR
{
    context = runtime.default_context()
    result: win.BOOL
    switch (msg)
    {
        case win.WM_COMMAND:
        {
            switch (win.LOWORD(wparam))
            {
                case ID_BUTTON_OPEN_BIN:
                {
                    // Open the recycle bin
                    win.ShellExecuteW(hwnd,
                        "explore", "shell:RecycleBinFolder",
                        nil, nil, win.SW_SHOWNORMAL)
                    result = win.TRUE
                }
                case ID_BUTTON_EMPTY_BIN:
                {
                    flags: EmptyRecycleBinFlags
                    if getCheckboxState(hwnd, ID_CHECKBOX_SHOW_DIALOG)
                    {
                        flags = { .NoConfirmation, .NoProgressUI }
                    }
                    SHEmptyRecycleBinW(hwnd, nil, flags)
                    result = win.TRUE
                }
                case ID_CHECKBOX_SHOW_DIALOG:
                {
                    checked := getCheckboxState(hwnd, ID_CHECKBOX_SHOW_DIALOG)
                    check: u32 = checked ? win.BST_UNCHECKED : win.BST_CHECKED
                    win.CheckDlgButton(hwnd, ID_CHECKBOX_SHOW_DIALOG, check)
                    result = win.TRUE
                }
            }
        }
        case win.WM_CLOSE:
        {
            regId := u32(win.GetWindowLongPtrW(hwnd, win.GWLP_USERDATA))
            if (regId > 0)
            {
                SHChangeNotifyDeregister(regId)
            }
            win.DestroyWindow(hwnd)
            result = win.TRUE
        }
        case win.WM_INITDIALOG:
        {
            updateGui(hwnd)
            regId := registerForShellNotifs(hwnd)
            win.SetWindowLongPtrW(hwnd, win.GWLP_USERDATA, int(regId))
            result = win.TRUE
        }
        case WM_APP_SHUPDATEIMAGE:
        {
            updateGui(hwnd)
            result = win.TRUE
        }
    }
    return int(result)
}

alignptr :: proc(buffer: []u8, pos: ^int, alignment: uintptr)
{
    ptrpos: int = int(uintptr(&buffer[pos^]) % alignment)
    if ptrpos != 0 
    {
        pos^ += ptrpos
    }
    assert(uintptr(&buffer[pos^]) % alignment == 0)
}

push_u16 :: proc(buffer: []u8, pos: ^int, value: u16)
{
    alignptr(buffer, pos, 2)
    wordPtr := cast(^u16)&buffer[pos^]
    wordPtr^ = value
    pos^ += size_of(u16)
}


create_dlgtemplate :: proc(buffer: []u8, pos: ^int,
    w, h: i16,
    windowTitle: string16, numControls: u16,
    fontName: string16, fontSize: u16) -> ^win.DLGTEMPLATE
{
    alignptr(buffer, pos, 4)
    dlgTemplate: ^win.DLGTEMPLATE = cast(^win.DLGTEMPLATE)&buffer[pos^]
    dlgTemplate.style = 
        win.WS_POPUP | win.WS_BORDER | win.WS_SYSMENU | win.WS_CAPTION |
        win.DS_MODALFRAME | win.DS_SETFONT | win.DS_CENTER
    dlgTemplate.cdit = numControls // Number of controls
    dlgTemplate.x = 0
    dlgTemplate.y = 0
    dlgTemplate.cx = w
    dlgTemplate.cy = h
    pos^ += size_of(win.DLGTEMPLATE)
    push_u16(buffer[:], pos, 0) // Menu
    push_u16(buffer[:], pos, 0) // Class
    push_wstring(buffer[:], pos, windowTitle) // Title
    push_u16(buffer[:], pos, fontSize) // Font size
    push_wstring(buffer[:], pos, fontName) // Font name
    return dlgTemplate
}

push_wstring :: proc(buffer: []u8, pos: ^int, wstr: string16)
{
    alignptr(buffer, pos, 2)
    bufferSlice := slice.reinterpret([]u16,buffer[pos^:])
    numElements := copy(bufferSlice, wstr)
    pos^ += numElements * size_of(u16)
    bufferSlice[pos^] = 0 // Null terminator
    pos^ += size_of(u16)
}

ButtonType :: enum { Normal, Default, Checkbox }
create_button :: proc(buffer: []u8, pos: ^int,
    type: ButtonType, 
    x, y, width, height: i16,
    ID: u16, text: string16)
{
    alignptr(buffer, pos, 4) // Needs to be DWORD aligned
    dlgItemTemplate := cast(^win.DLGITEMTEMPLATE)&buffer[pos^]
    dlgItemTemplate.style =
        win.WS_CHILD | win.WS_VISIBLE | win.WS_TABSTOP
    switch type
    {
        case .Normal:
        {
            dlgItemTemplate.style |= win.BS_PUSHBUTTON
        }
        case .Default:
        {
            dlgItemTemplate.style |= win.BS_DEFPUSHBUTTON
        }
        case .Checkbox:
        {
            dlgItemTemplate.style |= win.BS_CHECKBOX
        }
    }
    dlgItemTemplate.x = x
    dlgItemTemplate.y = y
    dlgItemTemplate.cx = width
    dlgItemTemplate.cy = height
    dlgItemTemplate.id = ID
    pos^ += size_of(win.DLGITEMTEMPLATE)

    push_u16(buffer, pos, 0xFFFF) // Use a system class
    push_u16(buffer, pos, 0x0080) // Button class
    push_wstring(buffer, pos, text) // Button text
    push_u16(buffer, pos, 0) // There is no additional data
}

main :: proc()
{
    hinst := win.HINSTANCE(win.GetModuleHandleW(nil))
    win.SetThreadDpiAwarenessContext(
        win.DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2)
    icex: win.INITCOMMONCONTROLSEX = {
        dwSize = size_of(win.INITCOMMONCONTROLSEX),
        dwICC = win.ICC_STANDARD_CLASSES,
    }
    win.InitCommonControlsEx(&icex)

    numControls: u16 = 3
    borderPadding: i16 = 3 // The amount of padding around the window border
    buttonPadding: i16 = 2 // The amount of padding between buttons
    buttonWidth: i16 = 80
    buttonHeight: i16 = 13
    checkboxPadding: i16 = 9 // The amount of padding to the left of the checkbox
    checkboxHeight: i16 = 10
    checkboxWidth := buttonWidth
    openButtonTitle: string16 = "Open Recycle Bin"
    emptyButtonTitle: string16 = "Empty Recycle Bin"
    showDialogCheckboxTitle: string16 = "Empty Bin Silently"
    windowTitle: string16 = "Recycle Bin Manager"
    fontSize: u16 = 11 
    fontName: string16 = "Segoe UI"
    dialogWidth: i16 = buttonWidth + (2 * borderPadding)
    dialogHeight: i16 = (buttonHeight * 2) +
        checkboxHeight +
        (borderPadding * 2) +
        (buttonPadding * (i16(numControls) - 1))

    buffer: [1024]u8
    pos := 0

    dlgTemplate := create_dlgtemplate(buffer[:], &pos,
        dialogWidth, dialogHeight, 
        windowTitle, numControls, 
        fontName, fontSize)
    create_button(buffer[:], &pos, .Default,
        borderPadding, borderPadding, 
        buttonWidth, buttonHeight, 
        ID_BUTTON_OPEN_BIN, openButtonTitle)
    create_button(buffer[:], &pos, .Normal,
        borderPadding, 
        borderPadding + buttonPadding + buttonHeight, 
        buttonWidth, buttonHeight, 
        ID_BUTTON_EMPTY_BIN, emptyButtonTitle)
    create_button(buffer[:], &pos, .Checkbox,
        checkboxPadding,
        borderPadding + (2 * buttonPadding) + (2 * buttonHeight),
        checkboxWidth, checkboxHeight,
        ID_CHECKBOX_SHOW_DIALOG, showDialogCheckboxTitle)

    win.DialogBoxIndirectParamW(
        hinst, dlgTemplate, nil, dlgproc, 0)
}