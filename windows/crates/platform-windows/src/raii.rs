use std::alloc::{alloc_zeroed, dealloc, Layout};
use std::ffi::c_void;
use terminal_core::NativeErrorInfo;
use windows::core::{Error as WinError, PWSTR};
use windows::Win32::Foundation::{CloseHandle, HANDLE, INVALID_HANDLE_VALUE};
use windows::Win32::System::Console::{ClosePseudoConsole, HPCON};
use windows::Win32::System::Environment::{DestroyEnvironmentBlock, FreeEnvironmentStringsW};
use windows::Win32::System::Threading::{
    DeleteProcThreadAttributeList, InitializeProcThreadAttributeList, UpdateProcThreadAttribute,
    LPPROC_THREAD_ATTRIBUTE_LIST,
};

/// Convert a `windows::core::Error` into our structured, redacted `NativeErrorInfo`.
pub fn win32_error_info(operation: &str, err: &WinError) -> NativeErrorInfo {
    let hr = err.code().0;
    // Extract Win32 code if HRESULT_FROM_WIN32 facility (0x8007xxxx)
    let os_code = if (hr as u32 & 0xFFFF_0000) == 0x8007_0000 {
        Some((hr as u32) & 0x0000_FFFF)
    } else {
        None
    };
    let mut info = NativeErrorInfo::new(operation, err.message()).with_hresult(hr);
    if let Some(code) = os_code {
        info = info.with_os_code(code);
    }
    info
}

/// Explicit RAII wrapper for Win32 HANDLEs (process, thread, pipe, token, job object).
/// Guarantees `CloseHandle` is called at most once, even across partial failures.
#[derive(Debug)]
pub struct OwnedHandle(HANDLE);

unsafe impl Send for OwnedHandle {}
unsafe impl Sync for OwnedHandle {}

impl OwnedHandle {
    pub fn new(handle: HANDLE) -> Option<Self> {
        if handle.is_invalid() || handle == HANDLE::default() {
            None
        } else {
            Some(Self(handle))
        }
    }

    pub fn raw(&self) -> HANDLE {
        self.0
    }

    pub fn is_valid(&self) -> bool {
        !self.0.is_invalid() && self.0 != HANDLE::default()
    }

    /// Release ownership without closing (e.g. transferring handle responsibility).
    pub fn into_raw(mut self) -> HANDLE {
        let h = self.0;
        self.0 = INVALID_HANDLE_VALUE;
        h
    }
}

impl Drop for OwnedHandle {
    fn drop(&mut self) {
        if self.is_valid() {
            unsafe {
                let _ = CloseHandle(self.0);
            }
            self.0 = INVALID_HANDLE_VALUE;
        }
    }
}

/// Distinct RAII wrapper for Win32 ConPTY `HPCON` (never conflated with generic `HANDLE`; Section 6.1).
pub struct OwnedPseudoConsole(Option<HPCON>);

unsafe impl Send for OwnedPseudoConsole {}
unsafe impl Sync for OwnedPseudoConsole {}

impl OwnedPseudoConsole {
    pub fn new(hpcon: HPCON) -> Self {
        Self(Some(hpcon))
    }

    pub fn raw(&self) -> Option<HPCON> {
        self.0
    }

    pub fn close_now(&mut self) {
        if let Some(hpcon) = self.0.take() {
            unsafe {
                ClosePseudoConsole(hpcon);
            }
        }
    }
}

impl Drop for OwnedPseudoConsole {
    fn drop(&mut self) {
        self.close_now();
    }
}

/// RAII wrapper for `PROC_THREAD_ATTRIBUTE_LIST` required by `STARTUPINFOEXW`.
pub struct ProcThreadAttributeList {
    buffer: *mut u8,
    layout: Layout,
    initialized: bool,
}

unsafe impl Send for ProcThreadAttributeList {}

impl ProcThreadAttributeList {
    pub fn new(attribute_count: u32) -> Result<Self, NativeErrorInfo> {
        let mut size: usize = 0;
        // First call intentionally returns ERROR_INSUFFICIENT_BUFFER to query required byte size.
        let _ = unsafe {
            InitializeProcThreadAttributeList(
                LPPROC_THREAD_ATTRIBUTE_LIST::default(),
                attribute_count,
                0,
                &mut size,
            )
        };
        if size == 0 {
            return Err(NativeErrorInfo::new(
                "InitializeProcThreadAttributeList",
                "Failed to query attribute list size",
            ));
        }

        let layout = Layout::from_size_align(size, std::mem::align_of::<usize>()).map_err(|e| {
            NativeErrorInfo::new("ProcThreadAttributeList::layout", e.to_string())
        })?;
        let buffer = unsafe { alloc_zeroed(layout) };
        if buffer.is_null() {
            return Err(NativeErrorInfo::new(
                "ProcThreadAttributeList::alloc",
                "Out of memory allocating attribute list",
            ));
        }

        let mut list = Self {
            buffer,
            layout,
            initialized: false,
        };

        unsafe {
            InitializeProcThreadAttributeList(list.as_ptr(), attribute_count, 0, &mut size)
                .map_err(|e| win32_error_info("InitializeProcThreadAttributeList", &e))?;
        }
        list.initialized = true;
        Ok(list)
    }

    pub fn as_ptr(&self) -> LPPROC_THREAD_ATTRIBUTE_LIST {
        LPPROC_THREAD_ATTRIBUTE_LIST(self.buffer as *mut c_void)
    }

    /// Associate an attribute (e.g. `PROC_THREAD_ATTRIBUTE_PSEUDOCONSOLE`).
    ///
    /// # Safety
    /// Caller must ensure `value` pointer/value remains valid until `CreateProcessW` returns.
    pub unsafe fn update_attribute(
        &mut self,
        attribute: usize,
        value: *const c_void,
        size: usize,
    ) -> Result<(), NativeErrorInfo> {
        UpdateProcThreadAttribute(self.as_ptr(), 0, attribute, Some(value), size, None, None)
            .map_err(|e| win32_error_info("UpdateProcThreadAttribute", &e))
    }
}

impl Drop for ProcThreadAttributeList {
    fn drop(&mut self) {
        if self.initialized {
            unsafe {
                DeleteProcThreadAttributeList(self.as_ptr());
            }
            self.initialized = false;
        }
        if !self.buffer.is_null() {
            unsafe {
                dealloc(self.buffer, self.layout);
            }
            self.buffer = std::ptr::null_mut();
        }
    }
}

/// RAII wrapper for `GetEnvironmentStringsW` / `FreeEnvironmentStringsW`.
pub struct OwnedEnvStrings(PWSTR);

impl OwnedEnvStrings {
    pub fn new(ptr: PWSTR) -> Option<Self> {
        if ptr.is_null() {
            None
        } else {
            Some(Self(ptr))
        }
    }

    /// Read the double-NUL-terminated wide string block into a Vec<u16>.
    pub fn read_wide_block(&self) -> Vec<u16> {
        let mut out = Vec::new();
        let mut ptr = self.0 .0;
        unsafe {
            loop {
                let ch = *ptr;
                out.push(ch);
                if ch == 0 {
                    let next = *ptr.add(1);
                    if next == 0 {
                        out.push(0);
                        break;
                    }
                }
                ptr = ptr.add(1);
            }
        }
        out
    }
}

impl Drop for OwnedEnvStrings {
    fn drop(&mut self) {
        if !self.0.is_null() {
            unsafe {
                let _ = FreeEnvironmentStringsW(self.0);
            }
            self.0 = PWSTR::null();
        }
    }
}

/// RAII wrapper for `CreateEnvironmentBlock` / `DestroyEnvironmentBlock`.
pub struct OwnedEnvBlock(*mut c_void);

impl OwnedEnvBlock {
    pub fn new(ptr: *mut c_void) -> Option<Self> {
        if ptr.is_null() {
            None
        } else {
            Some(Self(ptr))
        }
    }

    pub fn read_wide_block(&self) -> Vec<u16> {
        let mut out = Vec::new();
        let mut ptr = self.0 as *const u16;
        unsafe {
            loop {
                let ch = *ptr;
                out.push(ch);
                if ch == 0 {
                    let next = *ptr.add(1);
                    if next == 0 {
                        out.push(0);
                        break;
                    }
                }
                ptr = ptr.add(1);
            }
        }
        out
    }
}

impl Drop for OwnedEnvBlock {
    fn drop(&mut self) {
        if !self.0.is_null() {
            unsafe {
                let _ = DestroyEnvironmentBlock(self.0);
            }
            self.0 = std::ptr::null_mut();
        }
    }
}
