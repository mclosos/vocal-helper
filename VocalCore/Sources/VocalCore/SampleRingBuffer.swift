import Atomics

/// Single-producer, single-consumer sample FIFO between the audio callback and the analysis worker.
///
/// `@unchecked Sendable`: only the producer advances `writeIndex` and only the consumer advances `readIndex`.
/// A region of storage is handed to the other side by a releasing store of the index and an acquiring load,
/// so both sides never touch the same samples at the same time.
public final class SampleRingBuffer: @unchecked Sendable {
    private let capacity: Int
    private let storage: UnsafeMutablePointer<Float>
    // Monotonic sample counts; the storage position is `index & (capacity - 1)`.
    private let writeIndex = ManagedAtomic<Int>(0)
    private let readIndex = ManagedAtomic<Int>(0)
    private let dropped = ManagedAtomic<Int>(0)

    /// `capacity` is rounded up to a power of two.
    public init(capacity: Int) {
        precondition(capacity > 0, "Capacity must be positive")
        var rounded = 1
        while rounded < capacity { rounded <<= 1 }
        self.capacity = rounded
        storage = .allocate(capacity: rounded)
        storage.initialize(repeating: 0, count: rounded)
    }

    deinit {
        storage.deallocate()
    }

    /// Producer only; never allocates or blocks. Samples that do not fit are dropped and counted.
    public func write(_ samples: UnsafePointer<Float>, count: Int) {
        let write = writeIndex.load(ordering: .relaxed)
        let free = capacity - (write - readIndex.load(ordering: .acquiring))
        let accepted = min(count, free)
        let start = write & (capacity - 1)
        let head = min(accepted, capacity - start)
        (storage + start).update(from: samples, count: head)
        storage.update(from: samples + head, count: accepted - head)
        writeIndex.store(write + accepted, ordering: .releasing)
        if accepted < count {
            dropped.wrappingIncrement(by: count - accepted, ordering: .relaxed)
        }
    }

    /// Consumer only. Returns the number of samples copied into `destination`.
    public func read(into destination: UnsafeMutablePointer<Float>, count: Int) -> Int {
        let read = readIndex.load(ordering: .relaxed)
        let copied = min(count, writeIndex.load(ordering: .acquiring) - read)
        let start = read & (capacity - 1)
        let head = min(copied, capacity - start)
        destination.update(from: storage + start, count: head)
        (destination + head).update(from: storage, count: copied - head)
        readIndex.store(read + copied, ordering: .releasing)
        return copied
    }

    public var availableToRead: Int {
        // Read index first: it can only trail the write index, so the difference is never negative.
        let read = readIndex.load(ordering: .acquiring)
        return writeIndex.load(ordering: .acquiring) - read
    }

    public var droppedSampleCount: Int {
        dropped.load(ordering: .relaxed)
    }

    /// Discards unread samples. Only while no producer is running; a consumer may still be reading,
    /// which is why the indices are never moved backwards.
    public func reset() {
        readIndex.store(writeIndex.load(ordering: .acquiring), ordering: .releasing)
        dropped.store(0, ordering: .relaxed)
    }
}
