// The SDK owns discovery and its worker threads. Only capture, query, edit
// and commit the current buffer's session state on the audio thread.
#include <ableton/Link.hpp>
#include <chrono>
#include <cstdint>

namespace {
using Micros = std::chrono::microseconds;

struct Peer {
    ableton::Link link;
    ableton::Link::SessionState state;

    explicit Peer(double bpm) : link(bpm), state(link.captureAppSessionState()) {}
};
} // namespace

extern "C" {
Peer* sym_link_create(double bpm) noexcept {
    try {
        return new Peer(bpm);
    } catch (...) {
        return nullptr;
    }
}

void sym_link_destroy(Peer* peer) noexcept {
    delete peer;
}

bool sym_link_enable(Peer* peer, bool enabled) noexcept {
    try {
        peer->link.enable(enabled);
        return peer->link.isEnabled() == enabled;
    } catch (...) {
        return false;
    }
}

bool sym_link_start_stop(Peer* peer, bool enabled) noexcept {
    try {
        peer->link.enableStartStopSync(enabled);
        return peer->link.isStartStopSyncEnabled() == enabled;
    } catch (...) {
        return false;
    }
}

uint32_t sym_link_peers(const Peer* peer) noexcept {
    return static_cast<uint32_t>(peer->link.numPeers());
}

int64_t sym_link_clock(const Peer* peer) noexcept {
    return peer->link.clock().micros().count();
}

void sym_link_capture(Peer* peer) noexcept {
    peer->state = peer->link.captureAudioSessionState();
}

void sym_link_commit(Peer* peer) noexcept {
    peer->link.commitAudioSessionState(peer->state);
}

double sym_link_tempo(const Peer* peer) noexcept {
    return peer->state.tempo();
}

void sym_link_set_tempo(Peer* peer, double bpm, int64_t micros) noexcept {
    peer->state.setTempo(bpm, Micros{micros});
}

double sym_link_beat(const Peer* peer, int64_t micros, double quantum) noexcept {
    return peer->state.beatAtTime(Micros{micros}, quantum);
}

int64_t sym_link_time(const Peer* peer, double beat, double quantum) noexcept {
    return peer->state.timeAtBeat(beat, quantum).count();
}

bool sym_link_playing(const Peer* peer) noexcept {
    return peer->state.isPlaying();
}

int64_t sym_link_play_time(const Peer* peer) noexcept {
    return peer->state.timeForIsPlaying().count();
}

void sym_link_set_playing(Peer* peer, bool playing, int64_t micros) noexcept {
    peer->state.setIsPlaying(playing, Micros{micros});
}

void sym_link_request_beat(Peer* peer, double beat, int64_t micros, double quantum) noexcept {
    peer->state.requestBeatAtTime(beat, Micros{micros}, quantum);
}
} // extern "C"
