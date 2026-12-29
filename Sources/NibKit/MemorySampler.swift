// The memory breakdown behind the Memory panel, from vm_statistics64.

import Darwin.Mach
import Foundation

public enum MemorySampler {

    public static func read() -> SystemSnapshot.Memory {
        var memory = SystemSnapshot.Memory()
        memory.totalBytes = ProcessInfo.processInfo.physicalMemory

        var size = mach_msg_type_number_t(
            MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride
        )
        var stats = vm_statistics64_data_t()
        let result = withUnsafeMutablePointer(to: &stats) { ptr -> kern_return_t in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(size)) { rebound in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, rebound, &size)
            }
        }
        var pageSize: vm_size_t = 0
        guard result == KERN_SUCCESS,
              host_page_size(mach_host_self(), &pageSize) == KERN_SUCCESS
        else {
            return memory
        }

        let page = UInt64(pageSize)
        memory.wiredBytes = UInt64(stats.wire_count) * page
        memory.activeBytes = UInt64(stats.active_count) * page
        memory.compressedBytes = UInt64(stats.compressor_page_count) * page
        memory.freeBytes = memory.totalBytes > memory.usedBytes
            ? memory.totalBytes - memory.usedBytes
            : 0
        return memory
    }
}
