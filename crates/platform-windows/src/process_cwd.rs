use crate::raii::OwnedHandle;
use std::ffi::c_void;
use std::mem::size_of;
use windows::core::{s, w};
use windows::Win32::Foundation::{HANDLE, NTSTATUS};
use windows::Win32::System::Diagnostics::Debug::ReadProcessMemory;
use windows::Win32::System::LibraryLoader::{GetModuleHandleW, GetProcAddress};
use windows::Win32::System::Threading::{
    OpenProcess, PROCESS_QUERY_LIMITED_INFORMATION, PROCESS_VM_READ,
};

const PROCESS_BASIC_INFORMATION_CLASS: u32 = 0;
const MAX_CWD_UTF16_UNITS: usize = 4096;

#[repr(C)]
struct ProcessBasicInformation {
    exit_status: NTSTATUS,
    peb_base_address: *const c_void,
    affinity_mask: usize,
    base_priority: i32,
    unique_process_id: usize,
    inherited_from_unique_process_id: usize,
}

#[repr(C)]
struct UnicodeString {
    length: u16,
    maximum_length: u16,
    buffer: *const u16,
}

type NtQueryInformationProcessFn = unsafe extern "system" fn(
    process_handle: HANDLE,
    process_information_class: u32,
    process_information: *mut c_void,
    process_information_length: u32,
    return_length: *mut u32,
) -> NTSTATUS;

fn resolve_nt_query_information_process() -> Option<NtQueryInformationProcessFn> {
    unsafe {
        let ntdll = GetModuleHandleW(w!("ntdll.dll")).ok()?;
        let proc = GetProcAddress(ntdll, s!("NtQueryInformationProcess"))?;
        Some(std::mem::transmute::<_, NtQueryInformationProcessFn>(proc))
    }
}

/// Best-effort read of a Windows child process's live Current Working Directory
/// from its PEB (`RTL_USER_PROCESS_PARAMETERS.CurrentDirectory.DosPath`).
///
/// Serves as a zero-injection fallback when a shell doesn't emit OSC 7 or OSC 9;9
/// (e.g. `-NoProfile`, custom executables, or before the first prompt hook fires).
pub fn query_process_cwd(pid: u32) -> Option<String> {
    if pid == 0 {
        return None;
    }

    let nt_query = resolve_nt_query_information_process()?;

    unsafe {
        let raw_handle = OpenProcess(
            PROCESS_QUERY_LIMITED_INFORMATION | PROCESS_VM_READ,
            false,
            pid,
        )
        .ok()?;
        let handle = OwnedHandle::new(raw_handle)?;

        let mut pbi: ProcessBasicInformation = std::mem::zeroed();
        let mut ret_len: u32 = 0;
        let status = nt_query(
            handle.raw(),
            PROCESS_BASIC_INFORMATION_CLASS,
            &mut pbi as *mut _ as *mut c_void,
            size_of::<ProcessBasicInformation>() as u32,
            &mut ret_len,
        );
        if status.0 < 0 || pbi.peb_base_address.is_null() {
            return None;
        }

        // PEB.ProcessParameters offset: 0x20 on 64-bit Windows, 0x10 on 32-bit Windows.
        #[cfg(target_pointer_width = "64")]
        const PEB_PROCESS_PARAMETERS_OFFSET: usize = 0x20;
        #[cfg(target_pointer_width = "32")]
        const PEB_PROCESS_PARAMETERS_OFFSET: usize = 0x10;

        // RTL_USER_PROCESS_PARAMETERS.CurrentDirectory.DosPath (UNICODE_STRING) offset:
        // 0x38 on 64-bit Windows, 0x24 on 32-bit Windows.
        #[cfg(target_pointer_width = "64")]
        const CURDIR_DOSPATH_OFFSET: usize = 0x38;
        #[cfg(target_pointer_width = "32")]
        const CURDIR_DOSPATH_OFFSET: usize = 0x24;

        let mut process_params_ptr: *const c_void = std::ptr::null();
        let mut bytes_read: usize = 0;
        ReadProcessMemory(
            handle.raw(),
            (pbi.peb_base_address as usize + PEB_PROCESS_PARAMETERS_OFFSET) as *const c_void,
            &mut process_params_ptr as *mut _ as *mut c_void,
            size_of::<*const c_void>(),
            Some(&mut bytes_read),
        )
        .ok()?;
        if process_params_ptr.is_null() || bytes_read != size_of::<*const c_void>() {
            return None;
        }

        let mut dos_path: UnicodeString = std::mem::zeroed();
        bytes_read = 0;
        ReadProcessMemory(
            handle.raw(),
            (process_params_ptr as usize + CURDIR_DOSPATH_OFFSET) as *const c_void,
            &mut dos_path as *mut _ as *mut c_void,
            size_of::<UnicodeString>(),
            Some(&mut bytes_read),
        )
        .ok()?;
        if dos_path.buffer.is_null() || dos_path.length == 0 || bytes_read != size_of::<UnicodeString>() {
            return None;
        }

        let utf16_len = (dos_path.length as usize) / 2;
        if utf16_len == 0 || utf16_len > MAX_CWD_UTF16_UNITS {
            return None;
        }

        let mut buf = vec![0u16; utf16_len];
        bytes_read = 0;
        ReadProcessMemory(
            handle.raw(),
            dos_path.buffer as *const c_void,
            buf.as_mut_ptr() as *mut c_void,
            utf16_len * 2,
            Some(&mut bytes_read),
        )
        .ok()?;
        if bytes_read < 2 {
            return None;
        }
        buf.truncate(bytes_read / 2);

        let path = String::from_utf16_lossy(&buf);
        let trimmed = path.trim_end_matches('\0').trim();
        if trimmed.is_empty() {
            return None;
        }
        if trimmed.len() > 3 && trimmed.ends_with('\\') {
            Some(trimmed.trim_end_matches('\\').to_string())
        } else {
            Some(trimmed.to_string())
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn query_current_process_cwd_matches_std_env() {
        let expected = std::env::current_dir().expect("current_dir");
        let actual = query_process_cwd(std::process::id()).expect("query_process_cwd");
        assert_eq!(
            actual.to_ascii_lowercase(),
            expected.to_string_lossy().trim_end_matches('\\').to_ascii_lowercase()
        );
    }
}
