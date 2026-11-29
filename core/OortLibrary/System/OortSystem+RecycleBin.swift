#if os(Windows)
import Foundation
import WinSDK

extension OortSystem {
    /// The Shell accepts a recycle request, not a permanent delete. Never use filesystem deletion as a fallback.
    static func recycleWindowsFile(_ url: URL) throws {
        guard url.isFileURL, let entry = try observeFile(at: url), entry.kind == .regular || entry.kind == .directory else {
            throw POSIXError(.EINVAL)
        }
        let path = windowsPath(url)
        let drive = Array(path.utf16.prefix(3))
        guard path.utf16.count > 3, drive.count == 3, drive[1] == 58, drive[2] == 92 else {
            throw Unsupported(operation: "trash")
        }
        let root = String(decoding: drive, as: UTF16.self)
        guard root.withCString(encodedAs: UTF16.self, { GetDriveTypeW($0) }) == UINT(DRIVE_FIXED) else {
            throw Unsupported(operation: "trash")
        }

        try withWindowsParents(of: url) { checkedPath in
            let initialized = CoInitializeEx(nil, DWORD(COINIT_APARTMENTTHREADED.rawValue))
            try requireShellSuccess(initialized)
            defer { CoUninitialize() }

            // CLSID_FileOperation, IID_IFileOperation, IID_IShellItem without depending on uuid.lib.
            var clsid = GUID(Data1: 0x3ad05575, Data2: 0x8857, Data3: 0x4850, Data4: (0x92, 0x77, 0x11, 0xb8, 0x5b, 0xdb, 0x8e, 0x09))
            var operationID = GUID(Data1: 0x947aab5f, Data2: 0x0a5c, Data3: 0x4c13, Data4: (0xb4, 0xd6, 0x4b, 0xf7, 0x83, 0x6f, 0xc9, 0xf8))
            var itemID = GUID(Data1: 0x43826d1e, Data2: 0xe718, Data3: 0x42ee, Data4: (0xbc, 0x55, 0xa1, 0xe2, 0x61, 0xc3, 0x7b, 0xfe))
            var instance: UnsafeMutableRawPointer?
            try requireShellSuccess(CoCreateInstance(&clsid, nil, DWORD(CLSCTX_INPROC_SERVER.rawValue), &operationID, &instance))
            guard let operation = instance?.assumingMemoryBound(to: IFileOperation.self) else { throw POSIXError(.EIO) }
            let operations = operation.pointee.lpVtbl.pointee
            defer { _ = operations.Release(operation) }

            var shellItem: UnsafeMutableRawPointer?
            let open = checkedPath.withCString(encodedAs: UTF16.self) {
                SHCreateItemFromParsingName($0, nil, &itemID, &shellItem)
            }
            try requireShellSuccess(open)
            guard let item = shellItem?.assumingMemoryBound(to: IShellItem.self) else { throw POSIXError(.EIO) }
            defer { _ = item.pointee.lpVtbl.pointee.Release(item) }

            let flags = DWORD(FOFX_RECYCLEONDELETE | FOFX_EARLYFAILURE | FOF_NOERRORUI | FOF_SILENT)
            try requireShellSuccess(operations.SetOperationFlags(operation, flags))
            try requireShellSuccess(operations.DeleteItem(operation, item, nil))
            guard try observeFile(at: url) == entry else { throw InstallationFileReadError.sourceChanged }
            try requireShellSuccess(operations.PerformOperations(operation))
            var aborted: BOOL = false
            try requireShellSuccess(operations.GetAnyOperationsAborted(operation, &aborted))
            guard !aborted, try observeFile(at: url) == nil else { throw POSIXError(.EIO) }
        }
    }

    private static func requireShellSuccess(_ status: HRESULT) throws {
        guard status >= 0 else { throw NSError(domain: "OortWindowsShell", code: Int(status)) }
    }
}
#endif
