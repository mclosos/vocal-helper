import Testing
@testable import VocalCore

struct SampleRingBufferTests {
    private func write(_ values: [Float], to ring: SampleRingBuffer) {
        values.withUnsafeBufferPointer { buffer in
            if let base = buffer.baseAddress { ring.write(base, count: buffer.count) }
        }
    }

    private func read(_ count: Int, from ring: SampleRingBuffer) -> [Float] {
        var values = [Float](repeating: 0, count: count)
        let copied = values.withUnsafeMutableBufferPointer { buffer in
            buffer.baseAddress.map { ring.read(into: $0, count: count) } ?? 0
        }
        return Array(values.prefix(copied))
    }

    @Test func readsWhatWasWritten() {
        let ring = SampleRingBuffer(capacity: 128)
        let values = (0..<100).map(Float.init)
        write(values, to: ring)
        #expect(ring.availableToRead == 100)
        #expect(read(100, from: ring) == values)
        #expect(ring.availableToRead == 0)
    }

    @Test func wrapsAround() {
        let ring = SampleRingBuffer(capacity: 8)
        for values in [[1, 2, 3, 4, 5, 6], [7, 8, 9, 10, 11, 12]] as [[Float]] {
            write(values, to: ring)
            #expect(read(6, from: ring) == values)
        }
    }

    @Test func overflowDropsTheNewestSamples() {
        let ring = SampleRingBuffer(capacity: 8)
        let values = (0..<10).map(Float.init)
        write(values, to: ring)
        #expect(ring.droppedSampleCount == 2)
        #expect(read(10, from: ring) == Array(values.prefix(8)))
    }

    @Test func resetDiscardsUnreadSamples() {
        let ring = SampleRingBuffer(capacity: 8)
        write([1, 2, 3, 4, 5, 6, 7, 8, 9], to: ring)
        ring.reset()
        #expect(ring.availableToRead == 0)
        #expect(ring.droppedSampleCount == 0)
        write([10, 11], to: ring)
        #expect(read(8, from: ring) == [10, 11])
    }

    @Test func concurrentProducerAndConsumer() async {
        let total = 1_000_000
        let chunk = 512
        let capacity = 4096
        let ring = SampleRingBuffer(capacity: capacity)
        let producer = Task.detached {
            var next = 0
            while next < total {
                // Wait for room so that nothing is dropped while the buffer keeps wrapping.
                guard capacity - ring.availableToRead >= chunk else {
                    await Task.yield()
                    continue
                }
                let values = (next..<min(next + chunk, total)).map(Float.init)
                values.withUnsafeBufferPointer { buffer in
                    if let base = buffer.baseAddress { ring.write(base, count: buffer.count) }
                }
                next += values.count
            }
        }

        var expected = 0
        var mismatches = 0
        while expected < total {
            let values = read(chunk, from: ring)
            if values.isEmpty { await Task.yield() }
            for value in values {
                if value != Float(expected) { mismatches += 1 }
                expected += 1
            }
        }
        await producer.value
        #expect(mismatches == 0)
        #expect(ring.droppedSampleCount == 0)
    }
}
