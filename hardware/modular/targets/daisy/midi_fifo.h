#pragma once
#include <atomic>
#include <cstddef>
#include <cstdint>

// USART idle and DMA notifications share a single IRQ priority in libDaisy.
// They are the sole producer. The audio callback owns the consumer and parser.
class MidiFifo {
    static_assert(std::atomic<uint32_t>::is_always_lock_free);
    static constexpr uint32_t capacity = 256;
    uint8_t bytes[capacity]{};
    std::atomic<uint32_t> written{0}, read{0}, lost{0};

  public:
    void fault() { lost.store(1, std::memory_order_release); }

    void receive(const uint8_t *data, size_t count) {
        if(lost.load(std::memory_order_acquire)) return;
        const uint32_t head = written.load(std::memory_order_relaxed);
        const uint32_t used = head - read.load(std::memory_order_acquire);
        if(count > capacity - used) return fault();
        for(size_t i = 0; i < count; ++i)
            bytes[(head + i) % capacity] = data[i];
        written.store(head + uint32_t(count), std::memory_order_release);
    }

    // A 31,250 baud wire carries about 3 bytes per 1 ms audio block.
    // Allow for bursts while bounding work even if the producer remains busy.
    template<typename Feed, typename Panic>
    void drain(Feed feed, Panic panic) {
        if(lost.load(std::memory_order_acquire)) {
            // A dropped byte may be the status or the end of a note.
            read.store(written.load(std::memory_order_acquire), std::memory_order_release);
            panic();
            lost.store(0, std::memory_order_release);
            return;
        }
        uint32_t tail = read.load(std::memory_order_relaxed);
        const uint32_t end = written.load(std::memory_order_acquire);
        for(unsigned i = 0; i < 16 && tail != end; ++i, ++tail)
            feed(bytes[tail % capacity]);
        read.store(tail, std::memory_order_release);
    }
};
