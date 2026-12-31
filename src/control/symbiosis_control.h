#ifndef SYMBIOSIS_CONTROL_H
#define SYMBIOSIS_CONTROL_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* A controller for Symbiosis. The board owns the radio or the network. This
   owns the messages. One controller per board, one task, no allocation.
   Docs/NEARBY.md describes the whole connection. */

/* Bluetooth LE. Advertise both services if you also send notes. */
#define SYMBIOSIS_CONTROL_SERVICE "4AD2E086-AA07-437C-BBBF-E5861ABF1A50"
/* Notify. Frames from the board. */
#define SYMBIOSIS_CONTROL_EVENTS "159D36C7-37F5-4245-B223-59A4E4C67E41"
/* Write without response. Frames to the board. */
#define SYMBIOSIS_CONTROL_MIRROR "D56149CC-B5DD-4612-AB21-B77FD8439518"
#define SYMBIOSIS_BLE_MIDI_SERVICE "03B80E5A-EDE8-4B33-A751-6CE34EC4C700"
#define SYMBIOSIS_BLE_MIDI_IO "7772E5DB-3868-4112-A1A9-F2669D106BF3"

/* Ethernet and Wi-Fi. Broadcast an announcement to this UDP port every second
   and listen for one TCP connection. Everything on it has its length in front,
   in one byte. Use the symbiosis_lan_ functions there, not
   symbiosis_control_begin, _receive and _next: the computer has to know the
   code of the board, and every frame carries a mark. */
#define SYMBIOSIS_LAN_PORT 47813
#define SYMBIOSIS_LAN_ANNOUNCE_ROOM 248

/* Room for one frame: at least 20 bytes, more than 244 are not used. */
#define SYMBIOSIS_CONTROL_LEAST 20
#define SYMBIOSIS_CONTROL_MOST 244
/* Room that symbiosis_lan_next needs: a frame and its mark. */
#define SYMBIOSIS_LAN_ROOM 254

/* What the board can show. Fewer parts take less of the radio. */
enum {
    SYMBIOSIS_WANTS_KNOBS = 1,
    SYMBIOSIS_WANTS_MIXER = 2,
    SYMBIOSIS_WANTS_STEPS = 4,
    SYMBIOSIS_WANTS_NAMES = 8,
    SYMBIOSIS_WANTS_METERS = 16
};
enum {
    SYMBIOSIS_PLAY, SYMBIOSIS_STOP, SYMBIOSIS_TOGGLE, SYMBIOSIS_PANIC,
    SYMBIOSIS_PREVIOUS, SYMBIOSIS_NEXT, SYMBIOSIS_LAUNCH, SYMBIOSIS_SEQUENCE
};
enum { SYMBIOSIS_EMPTY, SYMBIOSIS_KNOB, SYMBIOSIS_FADER, SYMBIOSIS_BUTTON };
/* Texts. Add 0 to 7 to the last three. */
enum {
    SYMBIOSIS_TEXT_TRACK = 0, SYMBIOSIS_TEXT_BANK = 1, SYMBIOSIS_TEXT_LANE = 2,
    SYMBIOSIS_TEXT_SLOT = 3, SYMBIOSIS_TEXT_VALUE = 11, SYMBIOSIS_TEXT_STRIP = 19
};
/* What symbiosis_control_changed returns. Slots, strips and texts are followed
   by the others of their kind. */
enum {
    SYMBIOSIS_CHANGED_SONG = 0, SYMBIOSIS_CHANGED_LEVELS = 1, SYMBIOSIS_CHANGED_SCENES = 2,
    SYMBIOSIS_CHANGED_BANKS = 3, SYMBIOSIS_CHANGED_SLOT = 4, SYMBIOSIS_CHANGED_STRIP = 12,
    SYMBIOSIS_CHANGED_STEPS = 20, SYMBIOSIS_CHANGED_CURSOR = 21, SYMBIOSIS_CHANGED_METERS = 22,
    SYMBIOSIS_CHANGED_TEXT = 23
};
#define SYMBIOSIS_NONE 255

typedef struct {
    uint32_t channel, master;      /* numbers for symbiosis_control_level */
    uint16_t track, track_level, main_level;
    uint16_t scenes;               /* one bit for each scene with a clip */
    uint8_t scene;                 /* the one that plays, or SYMBIOSIS_NONE */
    uint8_t playing, muted, knob_bank, mix_bank, mix_banks, peak, input;
} SymbiosisSong;
typedef struct { uint16_t value; uint8_t kind; } SymbiosisSlot;
typedef struct { uint32_t id; uint16_t level; uint8_t muted; } SymbiosisStrip;
typedef struct {
    uint16_t valid, on;
    uint8_t page, pages, enabled;
    uint8_t cursor;                /* the step that plays, or SYMBIOSIS_NONE */
} SymbiosisSteps;

/* Call when Symbiosis has subscribed to the events, or has connected by TCP.
   Then send what symbiosis_control_next returns until it is 0, and again after
   every input. End when the connection is gone. */
/* What people see in the list, over a wire too. Call it before the first begin. */
void symbiosis_control_name(const char *utf8);
void symbiosis_control_begin(uint8_t wants);
void symbiosis_control_end(void);
bool symbiosis_control_ready(void);
void symbiosis_control_receive(const uint8_t *frame, size_t length);
/* Ask only when the radio has room. A frame that was asked for has to go out. */
size_t symbiosis_control_next(uint8_t *frame, size_t room);
/* One part that has to be drawn again, or -1. */
int symbiosis_control_changed(void);

/* All of these return false if nobody listens, if the target is empty, or if
   too much is waiting. Try again then. Values go from 0 to 65535. */
bool symbiosis_control_press(uint8_t what);
bool symbiosis_control_scene(uint8_t index);
bool symbiosis_control_set(uint8_t slot, uint16_t value);
/* For endless knobs. 128 steps are the whole way. */
bool symbiosis_control_turn(uint8_t slot, int16_t steps);
bool symbiosis_control_fade(uint8_t strip, uint16_t value);
bool symbiosis_control_level(uint32_t id, uint16_t value);
bool symbiosis_control_mute(uint8_t strip);
bool symbiosis_control_select(uint8_t strip);
bool symbiosis_control_step(uint8_t index);
bool symbiosis_control_step_page(int8_t by);
bool symbiosis_control_lane(int8_t by);
bool symbiosis_control_bank(uint8_t index);
bool symbiosis_control_mix_bank(int8_t by);
/* Notes over the network. Over Bluetooth use the MIDI service. */
bool symbiosis_control_midi(uint8_t status, uint8_t a, uint8_t b);

void symbiosis_control_song(SymbiosisSong *to);
bool symbiosis_control_slot(uint8_t index, SymbiosisSlot *to);
bool symbiosis_control_strip(uint8_t index, SymbiosisStrip *to);
void symbiosis_control_steps(SymbiosisSteps *to);
size_t symbiosis_control_text(uint8_t what, char *to, size_t room);

/* One short message as a packet of Bluetooth LE MIDI, and the way back. Long
   data comes in pieces. The clock counts milliseconds in 13 bits. */
size_t symbiosis_ble_midi_pack(uint8_t *packet, size_t room, uint32_t ms,
                               const uint8_t *message, size_t length);
void symbiosis_ble_midi_unpack(const uint8_t *packet, size_t length,
                               void (*each)(void *context, uint16_t ms, const uint8_t *bytes, size_t length),
                               void *context);
/* A code from 12 bytes that nobody can guess. Make it once, keep it, and show
   it to the person at the computer. The result is 14 letters and a zero. */
void symbiosis_lan_code(const uint8_t random[12], char code[15]);
/* A computer has connected. The 16 bytes are new for every connection. Then,
   and after every input, send what symbiosis_lan_next returns until it is 0.
   symbiosis_control_end when the connection is gone. */
bool symbiosis_lan_begin(const char *code, const uint8_t random[16], uint8_t wants);
/* The bytes behind one length byte. False: close the connection. */
bool symbiosis_lan_receive(const uint8_t *body, size_t length);
/* What to send, without its length byte. */
size_t symbiosis_lan_next(uint8_t *body, size_t room);
/* The id stays the same for the life of the board, for example from its MAC. */
size_t symbiosis_lan_announce(uint8_t *packet, size_t room, uint64_t id,
                              uint16_t udp_port, uint16_t tcp_port, const char *name);

#ifdef __cplusplus
}
#endif
#endif
