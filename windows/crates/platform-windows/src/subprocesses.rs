use crate::raii::OwnedHandle;
use std::collections::{HashMap, HashSet, VecDeque};
use std::ffi::c_void;
use std::mem::size_of;
use terminal_core::SubprocessInfo;
use windows::core::{s, w};
use windows::Win32::Foundation::{
    DuplicateHandle, DUPLICATE_SAME_ACCESS, FILETIME, HANDLE, NTSTATUS,
};
use windows::Win32::Storage::FileSystem::{
    GetFileType, GetFinalPathNameByHandleW, FILE_NAME_NORMALIZED, FILE_TYPE_DISK, FILE_TYPE_PIPE,
    GETFINALPATHNAMEBYHANDLE_FLAGS, VOLUME_NAME_DOS,
};
use windows::Win32::System::Diagnostics::Debug::ReadProcessMemory;
use windows::Win32::System::Diagnostics::ToolHelp::{
    CreateToolhelp32Snapshot, Process32FirstW, Process32NextW, PROCESSENTRY32W, TH32CS_SNAPPROCESS,
};
use windows::Win32::System::LibraryLoader::{GetModuleHandleW, GetProcAddress};
use windows::Win32::System::ProcessStatus::{GetProcessMemoryInfo, PROCESS_MEMORY_COUNTERS};
use windows::Win32::System::Threading::{
    GetCurrentProcess, GetProcessTimes, OpenProcess, TerminateProcess, PROCESS_DUP_HANDLE,
    PROCESS_QUERY_LIMITED_INFORMATION, PROCESS_TERMINATE, PROCESS_VM_READ,
};

const PROCESS_BASIC_INFORMATION_CLASS: u32 = 0;
const MAX_UNICODE_STRING_UTF16_UNITS: usize = 8192;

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

struct SnapshotEntry {
    pid: u32,
    ppid: u32,
    name: String,
}

struct TreeNode {
    pid: u32,
    ppid: u32,
    depth: u32,
    name: String,
}

fn collect_descendants(root_pid: u32) -> Vec<TreeNode> {
    if root_pid == 0 {
        return Vec::new();
    }

    let snap_raw = match unsafe { CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0) } {
        Ok(h) => h,
        Err(_) => return Vec::new(),
    };
    let Some(snap) = OwnedHandle::new(snap_raw) else {
        return Vec::new();
    };

    let mut entries: Vec<SnapshotEntry> = Vec::new();
    let mut entry = PROCESSENTRY32W {
        dwSize: size_of::<PROCESSENTRY32W>() as u32,
        ..Default::default()
    };

    if unsafe { Process32FirstW(snap.raw(), &mut entry) }.is_ok() {
        loop {
            let end = entry
                .szExeFile
                .iter()
                .position(|&c| c == 0)
                .unwrap_or(entry.szExeFile.len());
            let exe = String::from_utf16_lossy(&entry.szExeFile[..end]);
            entries.push(SnapshotEntry {
                pid: entry.th32ProcessID,
                ppid: entry.th32ParentProcessID,
                name: exe,
            });
            if unsafe { Process32NextW(snap.raw(), &mut entry) }.is_err() {
                break;
            }
        }
    }

    let mut children_map: HashMap<u32, Vec<&SnapshotEntry>> = HashMap::new();
    for item in &entries {
        if item.pid != 0 && item.pid != item.ppid {
            children_map.entry(item.ppid).or_default().push(item);
        }
    }

    let mut visited: HashSet<u32> = HashSet::new();
    visited.insert(root_pid);
    let mut queue: VecDeque<(u32, u32)> = VecDeque::new();
    queue.push_back((root_pid, 0));

    let mut out: Vec<TreeNode> = Vec::new();
    while let Some((parent_pid, parent_depth)) = queue.pop_front() {
        if let Some(children) = children_map.get(&parent_pid) {
            for child in children {
                if !visited.insert(child.pid) {
                    continue;
                }
                let depth = parent_depth + 1;
                out.push(TreeNode {
                    pid: child.pid,
                    ppid: parent_pid,
                    depth,
                    name: child.name.clone(),
                });
                queue.push_back((child.pid, depth));
                if out.len() >= 48 {
                    return out;
                }
            }
        }
    }

    out
}

unsafe fn read_remote_unicode_string(
    process_handle: HANDLE,
    struct_addr: usize,
) -> Option<String> {
    let mut ustr: UnicodeString = std::mem::zeroed();
    let mut bytes_read: usize = 0;
    ReadProcessMemory(
        process_handle,
        struct_addr as *const c_void,
        &mut ustr as *mut _ as *mut c_void,
        size_of::<UnicodeString>(),
        Some(&mut bytes_read),
    )
    .ok()?;

    if ustr.buffer.is_null() || ustr.length == 0 || bytes_read != size_of::<UnicodeString>() {
        return None;
    }

    let utf16_len = (ustr.length as usize) / 2;
    if utf16_len == 0 || utf16_len > MAX_UNICODE_STRING_UTF16_UNITS {
        return None;
    }

    let mut buf = vec![0u16; utf16_len];
    bytes_read = 0;
    ReadProcessMemory(
        process_handle,
        ustr.buffer as *const c_void,
        buf.as_mut_ptr() as *mut c_void,
        utf16_len * 2,
        Some(&mut bytes_read),
    )
    .ok()?;
    if bytes_read < 2 {
        return None;
    }
    buf.truncate(bytes_read / 2);
    let text = String::from_utf16_lossy(&buf);
    let trimmed = text.trim_end_matches('\0').trim();
    if trimmed.is_empty() {
        None
    } else {
        Some(trimmed.to_string())
    }
}

struct PebDetails {
    cwd: String,
    cmdline: String,
    stdout_path: Option<String>,
    stdout_is_pipe: bool,
}

fn inspect_peb_details(
    process_handle: HANDLE,
    can_dup_handle: bool,
    nt_query: NtQueryInformationProcessFn,
) -> Option<PebDetails> {
    unsafe {
        let mut pbi: ProcessBasicInformation = std::mem::zeroed();
        let mut ret_len: u32 = 0;
        let status = nt_query(
            process_handle,
            PROCESS_BASIC_INFORMATION_CLASS,
            &mut pbi as *mut _ as *mut c_void,
            size_of::<ProcessBasicInformation>() as u32,
            &mut ret_len,
        );
        if status.0 < 0 || pbi.peb_base_address.is_null() {
            return None;
        }

        #[cfg(target_pointer_width = "64")]
        const PEB_PROCESS_PARAMETERS_OFFSET: usize = 0x20;
        #[cfg(target_pointer_width = "32")]
        const PEB_PROCESS_PARAMETERS_OFFSET: usize = 0x10;

        #[cfg(target_pointer_width = "64")]
        const STDOUT_HANDLE_OFFSET: usize = 0x28;
        #[cfg(target_pointer_width = "32")]
        const STDOUT_HANDLE_OFFSET: usize = 0x18;

        #[cfg(target_pointer_width = "64")]
        const CURDIR_DOSPATH_OFFSET: usize = 0x38;
        #[cfg(target_pointer_width = "32")]
        const CURDIR_DOSPATH_OFFSET: usize = 0x24;

        #[cfg(target_pointer_width = "64")]
        const COMMAND_LINE_OFFSET: usize = 0x70;
        #[cfg(target_pointer_width = "32")]
        const COMMAND_LINE_OFFSET: usize = 0x40;

        let mut process_params_ptr: *const c_void = std::ptr::null();
        let mut bytes_read: usize = 0;
        ReadProcessMemory(
            process_handle,
            (pbi.peb_base_address as usize + PEB_PROCESS_PARAMETERS_OFFSET) as *const c_void,
            &mut process_params_ptr as *mut _ as *mut c_void,
            size_of::<*const c_void>(),
            Some(&mut bytes_read),
        )
        .ok()?;
        if process_params_ptr.is_null() || bytes_read != size_of::<*const c_void>() {
            return None;
        }

        let params_addr = process_params_ptr as usize;
        let cwd = read_remote_unicode_string(process_handle, params_addr + CURDIR_DOSPATH_OFFSET)
            .map(|p| {
                if p.len() > 3 && p.ends_with('\\') {
                    p.trim_end_matches('\\').to_string()
                } else {
                    p
                }
            })
            .unwrap_or_default();

        let cmdline = read_remote_unicode_string(process_handle, params_addr + COMMAND_LINE_OFFSET)
            .unwrap_or_default();

        let mut stdout_path: Option<String> = None;
        let mut stdout_is_pipe = false;

        if can_dup_handle {
            let mut remote_stdout: usize = 0;
            let mut h_bytes: usize = 0;
            if ReadProcessMemory(
                process_handle,
                (params_addr + STDOUT_HANDLE_OFFSET) as *const c_void,
                &mut remote_stdout as *mut _ as *mut c_void,
                size_of::<usize>(),
                Some(&mut h_bytes),
            )
            .is_ok()
                && h_bytes == size_of::<usize>()
                && remote_stdout != 0
            {
                let mut dup_raw = HANDLE::default();
                let src_handle = HANDLE(remote_stdout as *mut c_void);
                if DuplicateHandle(
                    process_handle,
                    src_handle,
                    GetCurrentProcess(),
                    &mut dup_raw,
                    0,
                    false,
                    DUPLICATE_SAME_ACCESS,
                )
                .is_ok()
                {
                    if let Some(dup) = OwnedHandle::new(dup_raw) {
                        let ftype = GetFileType(dup.raw());
                        if ftype == FILE_TYPE_DISK {
                            let mut path_buf = vec![0u16; 4096];
                            let len = GetFinalPathNameByHandleW(
                                dup.raw(),
                                &mut path_buf,
                                GETFINALPATHNAMEBYHANDLE_FLAGS(
                                    VOLUME_NAME_DOS.0 | FILE_NAME_NORMALIZED.0,
                                ),
                            ) as usize;
                            if len > 0 && len < path_buf.len() {
                                let raw_path = String::from_utf16_lossy(&path_buf[..len]);
                                let clean = raw_path.strip_prefix(r"\\?\").unwrap_or(&raw_path);
                                if !clean.is_empty() && !clean.eq_ignore_ascii_case("NUL") {
                                    stdout_path = Some(clean.to_string());
                                }
                            }
                        } else if ftype == FILE_TYPE_PIPE {
                            stdout_is_pipe = true;
                        }
                    }
                }
            }
        }

        Some(PebDetails {
            cwd,
            cmdline,
            stdout_path,
            stdout_is_pipe,
        })
    }
}

fn filetime_to_u64(ft: FILETIME) -> u64 {
    ((ft.dwHighDateTime as u64) << 32) | (ft.dwLowDateTime as u64)
}

fn filetime_to_unix_sec(ft: FILETIME) -> u64 {
    // Windows FILETIME epoch is 1601-01-01; Unix epoch is 1970-01-01 (11644473600s difference).
    let ticks_100ns = filetime_to_u64(ft);
    let secs = ticks_100ns / 10_000_000;
    secs.saturating_sub(11_644_473_600)
}

/// Inspects nested descendant subprocesses (`depth >= 2`) spawned by the session's main command,
/// ignoring the shell (`depth 0`) and the main command (`depth 1`).
pub fn query_process_subprocesses(shell_pid: u32) -> Vec<SubprocessInfo> {
    let all_descendants = collect_descendants(shell_pid);
    if all_descendants.is_empty() {
        return Vec::new();
    }

    let names_by_pid: HashMap<u32, String> = all_descendants
        .iter()
        .map(|n| (n.pid, n.name.clone()))
        .collect();

    let nt_query = resolve_nt_query_information_process();
    let mut results: Vec<SubprocessInfo> = Vec::new();

    for node in all_descendants.into_iter().filter(|n| n.depth >= 2) {
        let mut can_dup = true;
        let handle_opt = unsafe {
            OpenProcess(
                PROCESS_QUERY_LIMITED_INFORMATION | PROCESS_VM_READ | PROCESS_DUP_HANDLE,
                false,
                node.pid,
            )
        }
        .ok()
        .and_then(OwnedHandle::new)
        .or_else(|| {
            can_dup = false;
            unsafe {
                OpenProcess(
                    PROCESS_QUERY_LIMITED_INFORMATION | PROCESS_VM_READ,
                    false,
                    node.pid,
                )
            }
            .ok()
            .and_then(OwnedHandle::new)
        })
        .or_else(|| {
            unsafe { OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, false, node.pid) }
                .ok()
                .and_then(OwnedHandle::new)
        });

        let mut start_time_unix_sec: u64 = 0;
        let mut cpu_time_ms: u64 = 0;
        let mut resident_bytes: u64 = 0;
        let mut cwd = String::new();
        let mut cmdline = String::new();
        let mut stdout_path: Option<String> = None;
        let mut stdout_is_pipe = false;

        if let Some(ref handle) = handle_opt {
            unsafe {
                let mut creation = FILETIME::default();
                let mut exit = FILETIME::default();
                let mut kernel = FILETIME::default();
                let mut user = FILETIME::default();
                if GetProcessTimes(handle.raw(), &mut creation, &mut exit, &mut kernel, &mut user)
                    .is_ok()
                {
                    start_time_unix_sec = filetime_to_unix_sec(creation);
                    let total_100ns = filetime_to_u64(kernel).saturating_add(filetime_to_u64(user));
                    cpu_time_ms = total_100ns / 10_000;
                }

                let mut pmc = PROCESS_MEMORY_COUNTERS {
                    cb: size_of::<PROCESS_MEMORY_COUNTERS>() as u32,
                    ..Default::default()
                };
                if GetProcessMemoryInfo(handle.raw(), &mut pmc, pmc.cb).is_ok() {
                    resident_bytes = pmc.WorkingSetSize as u64;
                }
            }

            if let Some(ntq) = nt_query {
                if let Some(peb) = inspect_peb_details(handle.raw(), can_dup, ntq) {
                    cwd = peb.cwd;
                    cmdline = peb.cmdline;
                    stdout_path = peb.stdout_path;
                    stdout_is_pipe = peb.stdout_is_pipe;
                }
            }
        }

        let parent_name = names_by_pid.get(&node.ppid).cloned();
        results.push(SubprocessInfo {
            pid: node.pid,
            ppid: node.ppid,
            parent_name,
            depth: node.depth,
            name: node.name,
            cmdline,
            cwd,
            stdout_path,
            stdout_is_pipe,
            start_time_unix_sec,
            resident_bytes,
            cpu_time_ms,
        });
    }

    results.sort_by_key(|p| (p.depth, p.start_time_unix_sec, p.pid));
    results
}

/// Terminates a specific descendant subprocess PID (`TerminateProcess`).
pub fn terminate_subprocess_pid(shell_pid: u32, target_pid: u32) -> Result<(), String> {
    if shell_pid == 0 || target_pid == 0 || target_pid == shell_pid {
        return Err("Invalid subprocess PID".to_string());
    }
    let descendants = collect_descendants(shell_pid);
    if !descendants.iter().any(|n| n.pid == target_pid && n.depth >= 2) {
        return Err(format!("PID {target_pid} is not an active subprocess of this session"));
    }

    let raw = unsafe { OpenProcess(PROCESS_TERMINATE, false, target_pid) }
        .map_err(|e| format!("OpenProcess({target_pid}) failed: {}", e.message()))?;
    let handle = OwnedHandle::new(raw)
        .ok_or_else(|| format!("Invalid process handle for PID {target_pid}"))?;
    unsafe {
        TerminateProcess(handle.raw(), 1)
            .map_err(|e| format!("TerminateProcess({target_pid}) failed: {}", e.message()))
    }
}
