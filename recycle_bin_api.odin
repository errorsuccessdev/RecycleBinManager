package RecycleBinManager

foreign import shell32 "system:Shell32.lib"
import win "core:sys/windows"

SHITEMID :: struct #max_field_align(1) {
	cb:   win.USHORT,
	abID: [0]win.BYTE,
}

ITEMIDLIST :: struct #max_field_align(1) {
	mkid: SHITEMID,
} 	

SHChangeNotifyEntry :: struct {
	pidl:       ^ITEMIDLIST,
	fRecursive:  win.BOOL,
}

SHQUERYRBINFO :: struct {
	cbSize:               win.DWORD,
	i64Size, i64NumItems: i64,
}

EmptyRecycleBinFlag :: enum {
	NoConfirmation = 0,
	NoProgressUI   = 1,
	NoSound        = 2,
}
EmptyRecycleBinFlags :: bit_set[EmptyRecycleBinFlag; win.DWORD]

@(default_calling_convention="system")
foreign shell32 {
    SHChangeNotifyRegister :: proc(
		hwnd:     win.HWND, 
		fSources: win.c_int, 
		fEvents:  win.LONG, 
		wMsg:     win.UINT, 
		cEntries: win.c_int, 
		pshcne:   [1]SHChangeNotifyEntry,
	) -> win.ULONG ---
    SHChangeNotifyDeregister :: proc(ulID: win.ULONG) -> win.BOOL ---
    SHQueryRecycleBinW :: proc(pszRootPath: win.LPCWSTR, pSHQueryRBInfo: ^SHQUERYRBINFO) -> win.HRESULT ---
    SHEmptyRecycleBinW :: proc(hwnd: win.HWND, pszRootPath: win.LPCWSTR, dwFlags: EmptyRecycleBinFlags) -> win.HRESULT ---
}