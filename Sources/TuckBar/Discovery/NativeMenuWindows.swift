import AppKit
import Darwin

/// Read-only WindowServer adapter. These optional system entry points are
/// resolved at runtime so an unavailable symbol cannot prevent app launch.
enum NativeMenuWindows {
    /// Unlike the window-list snapshot, this reads the live server frame during
    /// a drag, including the picked-up window outside the visible menu bar.
    static func frame(of id: CGWindowID) -> CGRect? {
        typealias Connection = @convention(c) () -> Int32
        typealias ReadFrame = @convention(c) (Int32, UInt32, UnsafeMutablePointer<CGRect>) -> Int32
        guard let library = dlopen(nil, RTLD_LAZY) else { return nil }
        defer { dlclose(library) }
        guard let connection = dlsym(library, "CGSMainConnectionID"),
              let read = dlsym(library, "CGSGetScreenRectForWindow") else { return nil }
        var rect = CGRect.zero
        guard unsafeBitCast(read, to: ReadFrame.self)(unsafeBitCast(connection, to: Connection.self)(), id, &rect) == 0,
              rect.minX.isFinite, rect.minY.isFinite, rect.width > 0, rect.height > 0 else { return nil }
        return rect
    }

    static func activeIDs() -> Set<CGWindowID>? {
        typealias Connection = @convention(c) () -> Int32
        typealias WindowList = @convention(c) (Int32, Int32, Int32, UnsafeMutablePointer<UInt32>?, UnsafeMutablePointer<Int32>?) -> Int32
        typealias ActiveSpace = @convention(c) (Int32) -> UInt
        typealias WindowSpaces = @convention(c) (Int32, UInt32, CFArray) -> Unmanaged<CFArray>?
        guard let library = dlopen(nil, RTLD_LAZY) else { return nil }
        defer { dlclose(library) }
        guard let connectionSymbol = dlsym(library, "CGSMainConnectionID"),
              let windowsSymbol = dlsym(library, "CGSGetProcessMenuBarWindowList"),
              let activeSymbol = dlsym(library, "CGSGetActiveSpace"),
              let spacesSymbol = dlsym(library, "CGSCopySpacesForWindows") else { return nil }
        let connection = unsafeBitCast(connectionSymbol, to: Connection.self)()
        let list = unsafeBitCast(windowsSymbol, to: WindowList.self)
        let active = unsafeBitCast(activeSymbol, to: ActiveSpace.self)(connection)
        let spaces = unsafeBitCast(spacesSymbol, to: WindowSpaces.self)
        var buffer = [UInt32](repeating: 0, count: 4096)
        var count: Int32 = 0
        guard list(connection, 0, Int32(buffer.count), &buffer, &count) == 0,
              count >= 0, count < buffer.count, active != 0 else { return nil }
        var result = Set<CGWindowID>()
        for id in buffer.prefix(Int(count)) where id != 0 {
            guard let copied = spaces(connection, 7, [id] as CFArray) else { return nil }
            guard let memberships = copied.takeRetainedValue() as? [UInt] else { return nil }
            if memberships.contains(active) { result.insert(id) }
        }
        return result
    }
}
